import FluidAudio
import Foundation

/// Turns sound at 16 kHz into words.
public protocol Hearing: Sendable {
    /// Loads the model into memory. The first time ever it has to be downloaded into the folder, and `progress` goes from 0 to 1 then.
    func load(from folder: URL, progress: @escaping @Sendable (Double) -> Void) async throws
    /// What somebody said, without "um". Empty when nobody spoke.
    func read(_ sound: [Float]) async throws -> String
    /// Gives the memory back until the next `load`.
    func rest() async
}

/// Why nobody can be heard or understood, in one line for the person.
public struct HearingError: LocalizedError, Equatable {
    public let errorDescription: String?

    public init(_ line: String) { errorDescription = line }
}

/// Cohere Transcribe 2 Nano, which runs on this Mac.
public actor Ears: Hearing {
    private let pipeline = CoherePipeline()
    private var models: CoherePipeline.LoadedModels?

    public init() {}

    public func load(from folder: URL, progress: @escaping @Sendable (Double) -> Void) async throws {
        guard models == nil else { return }
        let repo = Repo.cohereTranscribe2NanoCoreml, files = folder.appending(path: repo.folderName)
        try await Self.take(from: folder) {
            // The second half would be for loading it.
            try await ModelHub.download(repo, to: folder, variant: "base") { progress(min(1, $0.fractionCompleted * 2)) }
        } open: {
            models = try await CoherePipeline.loadModels(encoderDir: files, decoderDir: files, vocabDir: files,
                                                         model: .transcribe2Nano, wordTimestamps: false)
        }
        // The first time it takes a third of a second.
        Task.detached { _ = VoiceFinder.voice(in: []) }
    }

    public func read(_ sound: [Float]) async throws -> String {
        // No word is shorter, and the model refuses less.
        guard sound.count >= VoiceMeter.sampleRate / 10 else { return "" }
        var text = try await write(sound)
        // It does not make up whole sentences. But it writes "Thank you" for a cough, nothing for one word in a long silence, and
        // now and then Chinese for a mumble.
        guard text.split(separator: " ").count < 10 else { return text }
        guard let voice = VoiceFinder.voice(in: sound) else { return "" }
        if text.isEmpty { text = try await write(Array(sound[voice])) }
        return text.contains { $0.isASCII && ($0.isLetter || $0.isNumber) } ? text : ""
    }

    private func write(_ sound: [Float]) async throws -> String {
        guard let models else { throw HearingError("The speech model is not loaded") }
        return try await pipeline.transcribeLong(audio: sound, models: models, language: .english, transcriptMode: .clean).text
    }

    public func rest() { models = nil }

    static let name = "cohere-transcribe-2.0-nano"
    /// Another app by the same author, which uses the same model.
    static let clearDive = URL.applicationSupportDirectory.appending(path: "Clear Dive/models")

    /// Opens the model in the folder. If it is not there yet, it is copied from Clear Dive, or else downloaded.
    static func take(from folder: URL, neighbour: URL = clearDive, download: () async throws -> Void, open: () async throws -> Void) async throws {
        let files = FileManager.default, mark = folder.appending(path: "\(name) is complete")
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        if !files.fileExists(atPath: mark.path),
           files.fileExists(atPath: neighbour.appending(path: "cohere-2-nano and parakeet-ultra are complete").path),
           // On the same disk a copy takes no room and no time.
           (try? files.copyItem(at: neighbour.appending(path: name), to: folder.appending(path: name))) != nil {
            try Data().write(to: mark)
        }
        // Something can be missing or broken all the same. Then it is fetched again.
        if files.fileExists(atPath: mark.path), (try? await open()) != nil { return }
        do {
            try await download()
        } catch {
            var cause = error
            if case DownloadError.downloadFailed(_, let underlying) = error { cause = underlying }
            throw HearingError(cause is URLError ? "No internet, so the speech model cannot be downloaded"
                : "The speech model cannot be downloaded: \(cause.localizedDescription)")
        }
        do {
            try await open()
        } catch {
            throw HearingError("The speech model does not load: \(error.localizedDescription)")
        }
        try Data().write(to: mark)
    }
}
