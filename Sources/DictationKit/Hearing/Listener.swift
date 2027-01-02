import AVFoundation

/// What somebody said while the key was down.
public struct Heard: Equatable, Sendable {
    /// Empty when nobody spoke.
    public var text: String
    /// Everything the microphone heard, at 16 kHz. It is there also when it could not be read.
    public var sound: [Float]
    /// Why the text is missing or not whole, in one line for the person.
    public var problem: String?

    public init(text: String = "", sound: [Float] = [], problem: String? = nil) {
        (self.text, self.sound, self.problem) = (text, sound, problem)
    }

    public var seconds: Double { Double(sound.count) / Double(VoiceMeter.sampleRate) }
}

/// Hears somebody from `begin` to `finish` and turns what they said into text, on this Mac.
public actor Listener {
    /// What it works with. Tests bring their own.
    public struct Parts: Sendable {
        public var ears: any Hearing = Ears()
        public var models = Archive.standardFolder.appending(path: "models")
        public var mayListen: @Sendable () async -> Bool = { await AVCaptureDevice.requestAccess(for: .audio) }
        public var source: @Sendable (_ onAudio: @escaping @Sendable ([Float], Double) -> Void,
                                      _ onFailure: @escaping @Sendable (String) -> Void) -> any SoundSource = {
            Microphone(onAudio: $0, onFailure: $1)
        }
        /// How long the model stays in memory after the last dictation. macOS deletes its prepared files when the disk gets full, and
        /// without them loading it again takes 5 to 20 seconds instead of a fifth of one. The large model has no such files, and goes
        /// sooner by itself.
        public var modelStays = Duration.seconds(86_400)

        public init() {}
    }

    /// How loud it is, a few hundredths of a second after it was heard.
    public nonisolated let meter = VoiceMeter()

    private let parts: Parts
    private var recording: Recording?
    private var mayListen = false
    private var loading: Task<Void, Error>?
    private var resting: Task<Void, Error>?

    /// What the microphone has heard, piece by piece, and nil at the moment when the key goes up.
    private typealias Audio = AsyncThrowingStream<[Float]?, Error>

    /// One dictation, until its sound is complete.
    private final class Recording {
        let microphone: any SoundSource
        let feed: Audio.Continuation
        /// Ends with the sound. Nil until the microphone is open.
        var listening: Task<Void, Never>?
        var sound: [Float] = []
        var problem: String?
        /// Where it was cut, the texts of the pieces, and the texts of the few seconds around each cut. All of them are read while
        /// the person goes on talking.
        var cuts: [Int] = [], pieces: [Task<String, Error>] = [], joints: [Task<String, Error>] = []
        /// The text since the last cut, while nobody speaks.
        var guess: Task<String, Error>?

        init(_ microphone: any SoundSource, _ feed: Audio.Continuation) {
            (self.microphone, self.feed) = (microphone, feed)
        }
    }

    public init(parts: Parts = Parts()) { self.parts = parts }

    /// Gets the model ready, which takes a fifth of a second. The first time ever it is downloaded, and `progress` goes from 0 to 1
    /// then. The first time after an update of the app or of macOS it takes up to half a minute.
    public func load(progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws {
        let task = loading ?? Task { [parts] in
            // The first look at the devices takes 40 ms, so it happens before somebody waits for it.
            _ = InputDevice.current
            try await parts.ears.load(from: parts.models, progress: progress)
        }
        loading = task
        do {
            try await task.value
        } catch {
            if loading == task { loading = nil }
            throw error
        }
        restLater()
    }

    /// Opens the microphone, and returns when it is open. What is said while the model is still loading waits for it.
    /// `onLoss` is told when the microphone goes away later on and there is no other. What was heard until then is still there.
    ///
    /// False when the key went up before that, or was pressed once more. Then there is nothing to `finish`, and it would end the
    /// dictation that came after.
    @discardableResult
    public func begin(onLoss: @escaping @Sendable (String) -> Void = { _ in }) async throws -> Bool {
        drop()
        resting?.cancel()
        // A model can have gone by itself since the last time. Then it comes back now, and whatever is read waits for that.
        if let before = loading {
            loading = Task { [parts] in
                try await before.value
                try await parts.ears.load(from: parts.models) { _ in }
            }
        }
        Task { try? await load() }

        let (audio, feed) = Audio.makeStream(), converter = SpeechConverter()
        let microphone = parts.source(
            { [meter] sound, rate in
                let samples = converter.convert(sound, from: rate)
                meter.hear(samples, at: Date.timeIntervalSinceReferenceDate)
                feed.yield(samples)
            },
            { feed.finish(throwing: HearingError($0)) })
        let recording = Recording(microphone, feed)
        self.recording = recording
        if !mayListen { mayListen = await parts.mayListen() }
        // Meanwhile the key can have gone up.
        guard self.recording === recording else { return false }
        do {
            guard mayListen else { throw HearingError("Allow the microphone in System Settings, under Privacy & Security") }
            microphone.start()
            // The first sound proves that it works.
            for try await samples in audio {
                recording.sound = samples ?? []
                break
            }
        } catch {
            if self.recording === recording { drop() }
            throw error
        }
        guard self.recording === recording else { return false }
        recording.listening = Task { await listen(to: audio, for: recording, onLoss) }
        return true
    }

    /// Ends with the microphone, or soon after the key has gone up.
    private func listen(to audio: Audio, for recording: Recording, _ onLoss: @Sendable (String) -> Void) async {
        var cutter = Cutter(), end: Int?
        _ = cutter.hear(recording.sound)
        do {
            for try await samples in audio {
                if samples == nil { end = recording.sound.count }
                recording.sound += samples ?? []
                let cut = cutter.hear(samples ?? []), silence = cutter.loudness.silence
                // It holds no more than what was said before the pause, and a cut can lie before that.
                if cut != nil || cutter.loudness.isVoice {
                    recording.guess?.cancel()
                    recording.guess = nil
                }
                if let cut { readPiece(upTo: cut, of: recording) }
                if let cut = recording.cuts.last, recording.sound.count >= cut + Self.around { readJoint(of: recording) }
                // Whoever pauses may have finished. So it begins to read at once, and the text is there sooner.
                if silence >= 0.2, cutter.hasVoice, recording.guess == nil {
                    recording.guess = read((recording.cuts.last ?? 0)..<recording.sound.count, of: recording)
                }
                // People let go of the key on the last sound, so it goes on until that is over.
                if let end, silence >= 0.1 || recording.sound.count - end >= Self.longestTail { return }
            }
        } catch {
            recording.problem = error.localizedDescription
            onLoss(error.localizedDescription)
        }
    }

    private static let longestTail = VoiceMeter.sampleRate * 3 / 10
    /// This much on both sides of a cut tells whether a sentence ends there. With half of it, every eighth cut stays unclear.
    private static let around = 5 * VoiceMeter.sampleRate

    /// Reads a part of the sound in the background.
    private func read(_ part: Range<Int>, of recording: Recording) -> Task<String, Error> {
        let sound = Array(recording.sound[part.clamped(to: recording.sound.indices)])
        return Task {
            try await load()
            try Task.checkCancellation()
            return try await parts.ears.read(sound)
        }
    }

    /// Reads what was said since the last cut, unless that has been done since the person fell silent.
    private func readPiece(upTo end: Int, of recording: Recording) {
        recording.pieces.append(recording.guess ?? read((recording.cuts.last ?? 0)..<end, of: recording))
        recording.guess = nil
        recording.cuts.append(end)
    }

    /// Reads what lies around the last cut, once.
    private func readJoint(of recording: Recording) {
        guard let cut = recording.cuts.last, recording.joints.count < recording.cuts.count else { return }
        recording.joints.append(read(cut - Self.around..<cut + Self.around, of: recording))
    }

    /// Reads what is left, and puts it together with what was read while the person talked.
    private func text(of recording: Recording) async throws -> String {
        readJoint(of: recording)
        readPiece(upTo: recording.sound.count, of: recording)
        var text = try await recording.pieces[0].value
        for (piece, joint) in zip(recording.pieces.dropFirst(), recording.joints) {
            text = try await joined(text, piece.value, across: joint.value)
        }
        return text
    }

    /// Closes the microphone once the last word is over, and returns what was said since `begin`. `onClose` comes in between, before
    /// the speech is turned into text.
    public func finish(onClose: @Sendable () async -> Void = {}) async -> Heard {
        guard let recording else { return Heard() }
        self.recording = nil
        guard let listening = recording.listening else {
            close(recording)
            return Heard(problem: "The microphone was not open yet")
        }
        recording.feed.yield(nil)
        // Nothing comes any more from a microphone that has just gone away.
        let limit = Task {
            try await Task.sleep(for: .milliseconds(400))
            recording.feed.finish()
        }
        await listening.value
        limit.cancel()
        close(recording)
        await onClose()
        var heard = Heard(sound: recording.sound, problem: recording.problem)
        do {
            if let text = try? await text(of: recording) {
                heard.text = text
            } else {
                // One piece has failed, perhaps long ago. So everything is read once more.
                heard.text = try await read(heard.sound.indices, of: recording).value
            }
        } catch {
            heard.problem = error.localizedDescription
        }
        restLater()
        return heard
    }

    /// Closes the microphone and forgets what was said.
    public func drop() {
        if let recording { close(recording) }
        recording = nil
        restLater()
    }

    private func close(_ recording: Recording) {
        recording.microphone.stop()
        recording.feed.finish()
    }

    /// Gives the memory of the model back when nobody has dictated for a while.
    private func restLater() {
        resting?.cancel()
        guard recording == nil else { return }
        resting = Task {
            try await Task.sleep(for: parts.modelStays)
            try Task.checkCancellation()
            loading = nil
            await parts.ears.rest()
        }
    }
}
