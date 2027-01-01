import SoundAnalysis

/// Tells whether somebody speaks in a sound, and where, with the classifier that comes with macOS.
package enum VoiceFinder {
    /// From the first second with a voice in it to the last one, or nil for a cough, a key or a quiet room.
    package static func voice(in sound: [Float]) -> Range<Int>? {
        let found = Found(), rate = VoiceMeter.sampleRate
        // It looks at whole windows only, one every half second. With room behind it, the end is in one too.
        let buffer = SpeechConverter.buffer(of: sound + [Float](repeating: 0, count: max(rate / 2, rate - sound.count)))
        let analyzer = SNAudioStreamAnalyzer(format: buffer.format)
        do {
            let request = try SNClassifySoundRequest(classifierIdentifier: .version1)
            // What it was made for. With a whole second it misses five times as many single words.
            request.windowDuration = CMTime(value: 15_600, timescale: CMTimeScale(rate))
            try analyzer.add(request, withObserver: found)
            analyzer.analyze(buffer, atAudioFramePosition: 0)
            analyzer.completeAnalysis()
        } catch {
            // Rather a word too many than one that is lost.
            return sound.indices
        }
        return found.voice?.clamped(to: sound.indices)
    }

    private final class Found: NSObject, SNResultsObserving {
        var voice: Range<Int>?

        func request(_ request: SNRequest, didProduce result: SNResult) {
            guard let result = result as? SNClassificationResult,
                  // Measured on coughs, sneezes and laughter, and on single words from 300 people.
                  ["speech", "whispering"].contains(where: { (result.classification(forIdentifier: $0)?.confidence ?? 0) >= 0.4 }) else { return }
            let range = result.timeRange, rate = Double(VoiceMeter.sampleRate)
            voice = (voice?.lowerBound ?? Int(range.start.seconds * rate))..<Int(range.end.seconds * rate)
        }
    }
}
