import AVFoundation
import Speech

/// Turns speech into words with the recognizer of iOS, on the phone wherever it can.
@MainActor
final class Speech {
    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en_US"))
    private let format = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: Double(WebMicrophone.rate), channels: 1, interleaved: true)!
    private var request: SFSpeechAudioBufferRecognitionRequest?, task: SFSpeechRecognitionTask?
    private var utterances = Utterances(), isOver = false

    /// Why nothing can be understood. Nil when it can.
    var problem: String? {
        if SFSpeechRecognizer.authorizationStatus() != .authorized { return "Open Downstroke once and allow speech" }
        return recognizer?.isAvailable == true ? nil : "iOS cannot turn speech into text right now"
    }

    /// `names` are words that it should expect. `onWords` gets all that was said so far, again and again.
    func begin(names: [String], onWords: @escaping (String) -> Void) {
        task?.cancel()
        (utterances, isOver) = (Utterances(), false)
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.addsPunctuation = true
        request.contextualStrings = Array(names.prefix(100))
        request.requiresOnDeviceRecognition = recognizer?.supportsOnDeviceRecognition == true
        self.request = request
        task = recognizer?.recognitionTask(with: request) { [weak self] result, error in
            MainActor.assumeIsolated {
                guard let self, self.request === request else { return }
                if let result {
                    self.utterances.hear(result.bestTranscription.formattedString, isOver: result.isFinal || result.speechRecognitionMetadata != nil)
                    onWords(self.utterances.text)
                }
                if error != nil || result?.isFinal == true { self.isOver = true }
            }
        }
    }

    func hear(_ sound: Data) {
        let count = AVAudioFrameCount(sound.count / 2)
        guard count > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count) else { return }
        buffer.frameLength = count
        sound.withUnsafeBytes { buffer.int16ChannelData![0].update(from: $0.bindMemory(to: Int16.self).baseAddress!, count: Int(count)) }
        request?.append(buffer)
    }

    /// Everything that was said. The last words can need a moment.
    func finish() async -> String {
        request?.endAudio()
        for _ in 0..<60 where !isOver { try? await Task.sleep(for: .milliseconds(50)) }
        request = nil
        task?.cancel()
        return utterances.text
    }
}
