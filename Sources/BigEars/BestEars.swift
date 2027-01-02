import DictationKit
import Foundation

/// A model that is better and has to be downloaded first.
public protocol LargeHearing: Hearing {
    func isThere(in folder: URL) -> Bool
}

/// The best model that this Mac can run. The large one makes three mistakes where the small one makes four, and it needs 2 GB of memory.
public func bestEars() -> any Hearing {
#if MLX
    if let code = BigEars.gpuCode, ProcessInfo.processInfo.physicalMemory >= 16 << 30 { return BestEars(large: BigEars(gpuCode: code)) }
#endif
    return Ears()
}

/// Hears with the large model as soon as it is there. Until then, and whenever that fails, with the small one, so nobody ever waits for a
/// download.
public actor BestEars: Hearing {
    private let small: any Hearing, large: any LargeHearing
    private var folder: URL?, isLarge = false
    private var fetching: Task<Void, Never>?

    public init(small: any Hearing = Ears(), large: any LargeHearing) { (self.small, self.large) = (small, large) }

    public func load(from folder: URL, progress: @escaping @Sendable (Double) -> Void) async throws {
        self.folder = folder
        if large.isThere(in: folder), (try? await large.load(from: folder) { _ in }) != nil { return isLarge = true }
        try await small.load(from: folder, progress: progress)
        // It goes on where it stopped the last time, and nobody has to know.
        if fetching == nil { fetching = Task { await fetch(into: folder) } }
    }

    private func fetch(into folder: URL) async {
        defer { fetching = nil }
        // It would take the last room on a disk that is nearly full.
        let room = (try? folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?.volumeAvailableCapacityForImportantUsage ?? 0
        guard room > 5 << 30, (try? await large.load(from: folder) { _ in }) != nil else { return }
        isLarge = true
        await small.rest()
    }

    public func read(_ sound: [Float]) async throws -> String {
        if isLarge {
            do { return try await large.read(sound) } catch is CancellationError { throw CancellationError() } catch { isLarge = false }
        }
        if let folder { try await small.load(from: folder) { _ in } }
        return try await small.read(sound)
    }

    /// What the large model hears, for other apps. Nil when it is not in memory, because they have the small one themselves.
    public func readLarge(_ sound: [Float]) async -> String? { isLarge ? try? await large.read(sound) : nil }

    public func rest() async {
        isLarge = false
        await large.rest()
        await small.rest()
    }
}
