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
    private let ears = BigEars(gpuCode: gpuCode)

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
}
#endif
