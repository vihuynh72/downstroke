#if MLX
import AVFoundation
import DictationKit
import Testing
@testable import BigEars

private let models = ProcessInfo.processInfo.environment["MODELS"].map { URL(filePath: $0) } ?? Archive.standardFolder.appending(path: "models")
private let gpuCode = URL(filePath: #filePath).deletingLastPathComponent()
    .appending(path: "../../build/Downstroke.app/Contents/Resources/mlx.metallib").standardized
private let isThere = [gpuCode, models.appending(path: "cohere-transcribe-2.0-4bit/model.safetensors")]
    .allSatisfy { FileManager.default.fileExists(atPath: $0.path) }

/// The large model itself, on the GPU. It is run by hand, once `./build.sh` has built the app and the app has downloaded the model, or with
/// the folder of the models in MODELS: `swift test --traits MLX --build-system native --filter LargeModelTests`
@Suite(.serialized, .enabled(if: isThere)) struct LargeModelTests {
    private static let ears = BigEars(gpuCode: gpuCode)
    private var ears: BigEars { Self.ears }

    /// What the voice of the Mac says, without playing it.
    private func said(_ text: String) throws -> [Float] {
        let place = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: place) }
        try Process.run(URL(filePath: "/usr/bin/say"), arguments: ["-o", place.path, "--data-format=LEI16@16000", text]).waitUntilExit()
        let file = try AVAudioFile(forReading: place)
        let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
        try file.read(into: buffer)
        return Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
    }

    private func words(_ text: String) -> [Substring] { text.lowercased().filter { $0.isLetter || $0 == " " }.split(separator: " ") }

    @Test func hearsWhatIsSaidAndNothingInSilence() async throws {
        try await ears.load(from: models) { _ in Issue.record("It is downloaded again") }
        let text = "So this time, check every single one of them before you say that it is finished."
        #expect(try await words(ears.read(said(text))) == words(text))
        #expect(try await ears.read([Float](repeating: 0, count: 80_000)).isEmpty)
        #expect(try await ears.read([]).isEmpty)
    }

    @Test func aCancelledReadingStopsAndTheNextOneIsRight() async throws {
        try await ears.load(from: models) { _ in }
        let sentence = "The meeting is on Thursday at three, and I would like to show them something that works. "
        let sound = try said(String(repeating: sentence, count: 6)), text = try await ears.read(sound)
        for wait in [5, 50, 150] {
            let reading = Task { try await ears.read(sound) }
            try await Task.sleep(for: .milliseconds(wait))
            reading.cancel()
            await #expect(throws: CancellationError.self) { try await reading.value }
            #expect(try await ears.read(sound) == text)
        }
    }

    @Test func itGoesAfterItsLastUseAndComesBackForTheNextOne() async throws {
        let ears = BigEars(gpuCode: gpuCode, stays: .milliseconds(700)), text = "The meeting is on Thursday.", sound = try said(text)
        try await ears.load(from: models) { _ in }
        // Every use begins the time anew.
        for _ in 0..<4 {
            try await Task.sleep(for: .milliseconds(400))
            #expect(await ears.isLoaded)
            #expect(try await words(ears.read(sound)) == words(text))
        }
        for _ in 0..<500 where await ears.isLoaded { try await Task.sleep(for: .milliseconds(10)) }
        #expect(await !ears.isLoaded)
        #expect(try await words(ears.read(sound)) == words(text))
        #expect(await ears.isLoaded)
    }

    /// Its time is over as soon as it begins here.
    @Test func itDoesNotGoBetweenTwoPieces() async throws {
        let hasty = BigEars(gpuCode: gpuCode, stays: .zero)
        let sound = try said(String(repeating: "The ferry leaves from the second pier when the weather is good. ", count: 25))
        try #require(Cut.pieces(of: sound).count > 1)
        try await ears.load(from: models) { _ in }
        try await hasty.load(from: models) { _ in }
        async let first = hasty.read(sound), second = hasty.read(sound)
        let texts = try await [first, second], right = try await ears.read(sound)
        #expect(texts == [right, right])
    }

    @Test func itGivesAllOfTheMemoryBackEveryTime() async throws {
        func held() -> Int {
            var info = task_vm_info_data_t(), count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
            _ = withUnsafeMutablePointer(to: &info) {
                $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
            }
            return Int(info.phys_footprint) >> 20
        }
        let sound = try said("The meeting is on Thursday.")
        var left: [Int] = []
        for _ in 0..<10 {
            try await ears.load(from: models) { _ in }
            #expect(try await !ears.read(sound).isEmpty && held() > 1500)
            await ears.rest()
            try await Task.sleep(for: .milliseconds(300))
            left.append(held())
        }
        #expect(left.allSatisfy { $0 < 250 } && left.last! - left[1] < 30, "\(left) MB")
    }
}
#endif
