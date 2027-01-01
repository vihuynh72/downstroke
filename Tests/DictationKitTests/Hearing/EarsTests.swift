import Foundation
import Testing
@testable import DictationKit

/// Where the speech model comes from, with a text file in its place.
@Suite final class EarsTests {
    private let folder = URL.temporaryDirectory.appending(path: "ears-\(UUID().uuidString)")
    private var ours: URL { folder.appending(path: "ours") }
    private var theirs: URL { folder.appending(path: "theirs") }
    private var steps: [String] = []

    deinit { try? FileManager.default.removeItem(at: folder) }

    private func put(_ text: String, in home: URL) throws {
        let model = home.appending(path: Ears.name)
        try FileManager.default.createDirectory(at: model, withIntermediateDirectories: true)
        try Data(text.utf8).write(to: model.appending(path: "model"))
    }

    /// Opening works as soon as the file says "good".
    private func take(download: (() throws -> Void)? = nil) async throws {
        try await Ears.take(from: ours, neighbour: theirs) {
            steps.append("download")
            try download.map { try $0() } ?? put("good", in: ours)
        } open: {
            let text = try String(contentsOf: ours.appending(path: "\(Ears.name)/model"), encoding: .utf8)
            steps.append("open \(text)")
            guard text == "good" else { throw CocoaError(.fileReadCorruptFile) }
        }
    }

    @Test func isDownloadedOnce() async throws {
        try await take()
        try await take()
        #expect(steps == ["download", "open good", "open good"])
    }

    @Test func isCopiedFromClearDiveIfItIsCompleteThere() async throws {
        try put("good", in: theirs)
        try await take()
        #expect(steps == ["download", "open good"])
        steps = []
        try FileManager.default.removeItem(at: ours)
        try Data().write(to: theirs.appending(path: "cohere-2-nano and parakeet-ultra are complete"))
        try await take()
        #expect(steps == ["open good"])
        #expect(FileManager.default.fileExists(atPath: theirs.appending(path: "\(Ears.name)/model").path))
    }

    @Test func aBrokenOneIsFetchedAgain() async throws {
        try await take()
        try put("broken", in: ours)
        try await take()
        #expect(steps == ["download", "open good", "open broken", "download", "open good"])
    }

    @Test func saysWhatIsWrongAndTriesAgainTheNextTime() async throws {
        await #expect(throws: HearingError("No internet, so the speech model cannot be downloaded")) {
            try await take { throw URLError(.notConnectedToInternet) }
        }
        await #expect(throws: HearingError.self) { try await take { try self.put("broken", in: self.ours) } }
        try await take()
        #expect(steps.last == "open good")
    }
}
