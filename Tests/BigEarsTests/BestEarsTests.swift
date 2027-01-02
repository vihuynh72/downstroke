import DictationKit
import Foundation
import Synchronization
import Testing
@testable import BigEars

/// Says its own name instead of what it hears.
private final class Pretend: LargeHearing {
    let name: String
    let isDownloaded: Mutex<Bool>, isHeld: Mutex<Bool>, isBroken = Mutex(false), loads = Mutex(0), rests = Mutex(0)
    init(_ name: String, isDownloaded: Bool = true, isHeld: Bool = false) {
        self.name = name
        self.isDownloaded = Mutex(isDownloaded)
        self.isHeld = Mutex(isHeld)
    }
    func isThere(in folder: URL) -> Bool { isDownloaded.withLock { $0 } }
    func load(from folder: URL, progress: @escaping @Sendable (Double) -> Void) async throws {
        while isHeld.withLock({ $0 }) { try await Task.sleep(for: .milliseconds(1)) }
        if isBroken.withLock({ $0 }) { throw HearingError("broken") }
        isDownloaded.withLock { $0 = true }
        loads.withLock { $0 += 1 }
    }
    func read(_ sound: [Float]) async throws -> String { if isBroken.withLock({ $0 }) { throw HearingError("broken") } else { name } }
    func rest() async { rests.withLock { $0 += 1 } }
}

@Suite struct BestEarsTests {
    private let folder = URL.temporaryDirectory

    @Test func theLargeOneHearsWhenItIsThere() async throws {
        let small = Pretend("small"), ears = BestEars(small: small, large: Pretend("large"))
        try await ears.load(from: folder) { _ in }
        #expect(try await ears.read([]) == "large" && small.loads.withLock { $0 } == 0)
    }

    /// Nobody waits for the download.
    @Test func theSmallOneHearsUntilThen() async throws {
        let small = Pretend("small"), large = Pretend("large", isDownloaded: false, isHeld: true), ears = BestEars(small: small, large: large)
        try await ears.load(from: folder) { _ in }
        #expect(try await ears.read([]) == "small")
        large.isHeld.withLock { $0 = false }
        var heard = ""
        for _ in 0..<2000 where heard != "large" { heard = try await ears.read([]); try await Task.sleep(for: .milliseconds(1)) }
        #expect(heard == "large" && small.rests.withLock { $0 } == 1)
    }

    @Test func theSmallOneHelpsOutWhenTheLargeOneFails() async throws {
        let large = Pretend("large"), ears = BestEars(small: Pretend("small"), large: large)
        try await ears.load(from: folder) { _ in }
        large.isBroken.withLock { $0 = true }
        #expect(try await ears.read([]) == "small")
    }

    /// Other apps have the small one themselves.
    @Test func othersGetOnlyTheLargeOne() async throws {
        let large = Pretend("large"), ears = BestEars(small: Pretend("small"), large: large)
        #expect(await ears.readLarge([]) == nil)
        try await ears.load(from: folder) { _ in }
        #expect(await ears.readLarge([]) == "large")
        large.isBroken.withLock { $0 = true }
        #expect(await ears.readLarge([]) == nil)
        await ears.rest()
        #expect(await ears.readLarge([]) == nil)
    }
}
