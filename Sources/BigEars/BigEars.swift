#if MLX
import DictationKit
import Foundation
import MLX

/// Cohere Transcribe 2 in its full size, on the GPU of this Mac.
public actor BigEars: LargeHearing {
    /// What the GPU runs. build.sh puts it into the app.
    static var gpuCode: URL? { Bundle.main.url(forResource: "mlx", withExtension: "metallib") }

    private static let web = URL(string: "https://huggingface.co/nativ-community/cohere-transcribe-2.0-4bit/resolve/46ce3bb1af85663f7e4fdb051325b734f49a3a26")!
    private static let words = WebFile(url: web.appending(path: "tokenizer.json"), bytes: 1_816_684,
                                       sha256: "e1d0e811976d86979b8d4320d26b52c626b45588b1d9bb39846613bdb054fee5")
    private static let weights = WebFile(url: web.appending(path: "model.safetensors"), bytes: 1_623_814_260,
                                         sha256: "b7e0115308c1599174823c97ed4732fb8fcf77585a681a57b96031ff02e67991")

    private let gpuCode: URL
    /// How long it keeps its 1.8 GB of memory after the last use.
    private let stays: Duration
    private var transcriber: Transcriber?
    private var resting: Task<Void, Never>?
    /// Where it was loaded from the last time.
    private var home: URL?
    var isLoaded: Bool { transcriber != nil }

    /// Whoever waits for the GPU keeps a thread busy, and Swift has only few.
    private let queue = DispatchSerialQueue(label: "BigEars", qos: .userInitiated)
    public nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    /// `gpuCode` is the library of MLX that belongs to the version of mlx-swift in `Package.swift`.
    public init(gpuCode: URL, stays: Duration = .seconds(60)) { (self.gpuCode, self.stays) = (gpuCode, stays) }

    /// Whether nothing has to be downloaded any more.
    public nonisolated func isThere(in folder: URL) -> Bool {
        [Self.words, Self.weights].allSatisfy { $0.isThere(in: folder.appending(path: "cohere-transcribe-2.0-4bit")) }
    }

    public func load(from folder: URL, progress: @escaping @Sendable (Double) -> Void) async throws {
        guard transcriber == nil else { return restLater() }
        let home = folder.appending(path: "cohere-transcribe-2.0-4bit"), files = [Self.words, Self.weights]
        if files.allSatisfy({ $0.isThere(in: home) }) {
            if (try? open(home)) != nil { return }
            // Something is broken all the same, so it is fetched again.
            for file in files where !file.isRight(at: file.place(in: home)) { try? FileManager.default.removeItem(at: file.place(in: home)) }
        }
        do {
            try await WebFile.fetch(files, into: home, progress: progress)
        } catch {
            throw HearingError(error is URLError ? "No internet, so the speech model cannot be downloaded"
                : "The speech model cannot be downloaded: \(error.localizedDescription)")
        }
        do {
            try open(home)
        } catch {
            throw HearingError("The speech model does not load: \(error.localizedDescription)")
        }
    }

    private func open(_ home: URL) throws {
        GPU.metallib = gpuCode
        // What it has used lies ready for the next time. Without a limit that is gigabytes after a few minutes of talk.
        Memory.cacheLimit = 256 << 20
        let isFirst = self.home == nil
        transcriber = try withError {
            let transcriber = try Transcriber(weights: Self.weights.place(in: home), words: Self.words.place(in: home))
            // This brings the weights into memory. The first time the GPU code is put together too, which would otherwise happen while
            // somebody waits.
            for seconds in isFirst ? [1, 10] : [1] { _ = try transcriber.write([Float](repeating: 0, count: seconds * VoiceMeter.sampleRate)) }
            return transcriber
        }
        self.home = home
        restLater()
        // The first time it takes a third of a second.
        if isFirst { Task.detached { _ = VoiceFinder.voice(in: []) } }
    }

    /// Nothing in here waits for anybody else, so it never rests between two pieces.
    public func read(_ sound: [Float]) async throws -> String {
        defer { restLater() }
        // Whoever was silent for so long has lost nothing.
        if transcriber == nil, let home { try open(home) }
        return try Cut.pieces(of: sound).map { try said(in: Array(sound[$0])) }.filter { !$0.isEmpty }.joined(separator: " ")
    }

    private func said(in sound: [Float]) throws -> String {
        // No word is shorter.
        guard sound.count >= VoiceMeter.sampleRate / 10 else { return "" }
        let (text, silence) = try write(sound)
        // When it is not quite sure that somebody speaks, macOS has to hear a voice too. Otherwise a cough becomes "Thank you".
        guard silence > Self.doubt else { return text }
        guard let voice = VoiceFinder.voice(in: sound) else { return "" }
        guard text.isEmpty else { return text }
        // It overlooks a single word in a long silence. Without the silence it has to be sure.
        let second = try write(Array(sound[voice]))
        return second.silence > Self.doubt ? "" : second.text
    }

    /// Measured on public recordings: above this lie 20 of 926 things that people said, and 127 of the 134 noises it has a text for.
    private static let doubt: Float = 0.001

    private func write(_ sound: [Float]) throws -> (text: String, silence: Float) {
        guard let transcriber else { throw HearingError("The speech model is not loaded") }
        return try withError { try transcriber.write(sound) }
    }

    private func restLater() {
        resting?.cancel()
        resting = Task {
            try? await Task.sleep(for: stays)
            if !Task.isCancelled { rest() }
        }
    }

    public func rest() {
        // MLX must not be touched before it knows where its code is.
        guard transcriber != nil else { return }
        transcriber = nil
        Memory.clearCache()
    }
}
#endif
