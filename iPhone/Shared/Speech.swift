import AVFoundation
import Speech

/// Turns speech into words with the recognizer of iOS, on the phone wherever it can.
@MainActor
final class Speech {
    static let rate = 16_000
    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en_US"))
    private let format = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: Double(rate), channels: 1, interleaved: true)!
    private var request: SFSpeechAudioBufferRecognitionRequest?, task: SFSpeechRecognitionTask?
    private var utterances = Utterances(), names: [String] = [], onWords: (String) -> Void = { _ in }
    /// Whether nothing more comes, and when the recognizer was started last.
    private var isOver = false, isFinishing = false, start = ContinuousClock.now
    /// What was heard since the last words. When the recognizer fails, the next one gets it again.
    private var unread = Data()

    /// Everything that was understood so far.
    var words: String { utterances.text }

    /// Why nothing can be understood. Nil when it can.
    var problem: String? {
        if SFSpeechRecognizer.authorizationStatus() != .authorized { return "Open Downstroke once and allow speech" }
        return recognizer?.isAvailable == true ? nil : "iOS cannot turn speech into text right now"
    }

    /// `names` are words that it should expect, and `before` is what was said before a pause. `onWords` gets all that was said so far, again
    /// and again.
    func begin(names: [String], after before: String = "", onWords: @escaping (String) -> Void) {
        (utterances, self.names, self.onWords) = (Utterances(after: before), names, onWords)
        (isOver, isFinishing, unread) = (false, false, Data())
        listen()
    }

    private func listen() {
        task?.cancel()
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.addsPunctuation = true
        request.contextualStrings = Array(names.prefix(100))
        request.requiresOnDeviceRecognition = recognizer?.supportsOnDeviceRecognition == true
        (self.request, start) = (request, .now)
        append(unread)
        task = recognizer?.recognitionTask(with: request) { [weak self] result, error in
            MainActor.assumeIsolated {
                guard let self, self.request === request else { return }
                if let result {
                    self.utterances.hear(result.bestTranscription.formattedString, isOver: result.isFinal || result.speechRecognitionMetadata != nil)
                    if !result.bestTranscription.formattedString.isEmpty { self.unread = Data() }
                    self.onWords(self.words)
                }
                // "No speech detected": there is nothing in it to read again.
                if (error as NSError?)?.code == 1110 { self.unread = Data() }
                if error != nil || result?.isFinal == true { self.hasEnded() }
            }
        }
    }

    /// It gives up when nobody says anything for a while. Somebody who reads or thinks goes on afterwards, so it begins again.
    private func hasEnded() {
        utterances.close()
        guard !isFinishing else { return isOver = true }
        request = nil
        let pause: Duration = start.duration(to: .now) < .seconds(1) ? .seconds(1) : .zero
        Task {
            try? await Task.sleep(for: pause)
            if !isFinishing, request == nil { listen() }
        }
    }

    func hear(_ sound: Data) {
        // Five minutes of it are enough to keep.
        unread = Data((unread + sound).suffix(5 * 60 * Self.rate * 2))
        append(sound)
    }

    private func append(_ sound: Data) {
        let count = AVAudioFrameCount(sound.count / 2)
        guard count > 0, let request, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count) else { return }
        buffer.frameLength = count
        sound.withUnsafeBytes { buffer.int16ChannelData![0].update(from: $0.bindMemory(to: Int16.self).baseAddress!, count: Int(count)) }
        request.append(buffer)
    }

    /// Everything that was said. The last words can need a moment.
    func finish() async -> String {
        isFinishing = true
        let mine = request
        mine?.endAudio()
        for _ in 0..<60 where !isOver && mine != nil && request === mine { try? await Task.sleep(for: .milliseconds(50)) }
        // Somebody can have begun anew meanwhile.
        if request === mine { stop() }
        return words
    }

    func stop() {
        isFinishing = true
        request = nil
        task?.cancel()
    }
}
