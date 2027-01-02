import AVFoundation
import UIKit

/// Listens for the keyboard, and goes on while another app is in front. iOS lets an app begin that only while somebody looks at it, so the
/// first time the keyboard brings it to the front for a moment.
@MainActor @Observable
final class Recorder {
    static let shared = Recorder()

    private(set) var said: Line.Said?
    private(set) var levels = [Float](repeating: 0, count: 36)
    private let engine = AVAudioEngine(), speech = Speech()
    /// The Mac of this person, which hears better than iOS, since when they talk to it, and what they have said before.
    @ObservationIgnored private var mac: (ears: MacEars, start: ContinuousClock.Instant, before: String)?
    /// Whether it was there when somebody looked last. Nil while nobody knows, or when there is none.
    private(set) var isMacThere: Bool?
    @ObservationIgnored private var hello: MacEars?
    @ObservationIgnored private var isOpen = false
    @ObservationIgnored private var lastAsk: Line.Ask?
    @ObservationIgnored private var closing: Task<Void, Error>?

    private init() {
        Line.hear(.ask) { [weak self] _ in self?.look() }
        // The keyboard has to know whether anybody would hear it.
        Line.hear(.ping) { [weak self] _ in if self?.isOpen == true || UIApplication.shared.applicationState == .active { Line.call(.pong) } }
        let center = NotificationCenter.default
        center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            let isBeginning = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt == AVAudioSession.InterruptionType.began.rawValue
            MainActor.assumeIsolated { if isBeginning { self?.keep("Something else has taken the microphone") } }
        }
        // Another microphone, such as a headset that was just put on.
        center.addObserver(forName: .AVAudioEngineConfigurationChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.openAgain() }
        }
    }

    private func openAgain() {
        guard isOpen else { return }
        // The session stays, because in the background iOS would not give a new one.
        close(endsSession: false)
        do { try open() } catch { keep("The microphone has changed") }
    }

    /// Does what the keyboard has asked for last. Nothing that is older than a moment: then nobody waits for it any more.
    func look() {
        guard let ask = Line.last(Line.Ask.self, at: .ask), ask != lastAsk, ask.at > .now - 20 else { return }
        lastAsk = ask
        switch ask.what {
        case .begin: begin(ask)
        case .done where ask.id == said?.id: done()
        case .cancel where ask.id == said?.id: cancel()
        default: break
        }
    }

    private func begin(_ ask: Line.Ask) {
        closing?.cancel()
        change(.init(id: ask.id, phase: .listening, words: ask.before))
        if let problem = speech.problem { return keep(problem) }
        do { try open() } catch { return keep("The microphone does not open. Is there a call?") }
        speech.begin(names: ask.names, after: ask.before) { [weak self] words in
            guard let self, said?.phase == .listening else { return }
            said?.words = words
            if let said { change(said) }
            closeLater()
        }
        mac?.ears.drop()
        hello?.drop()
        mac = MacLine.own.map { (MacEars($0), .now, ask.before) }
        closeLater()
    }

    /// Looks whether the Mac is there as soon as the app opens. iOS then asks about the local network here, and not in the middle of
    /// the first words.
    func greetMac() async {
        // The keyboard can have opened the app to talk.
        try? await Task.sleep(for: .seconds(1))
        guard !Task.isCancelled, said == nil, hello == nil, let line = MacLine.own else { return }
        await line.wake()
        guard said == nil, hello == nil else { return }
        let mac = MacEars(line)
        hello = mac
        let isThere = await mac.isThere()
        mac.drop()
        hello = nil
        // The question of iOS covers the app, and it looks again afterwards.
        if !Task.isCancelled, said == nil { isMacThere = isThere }
    }

    /// For somebody who begins in the app. The next keyboard that opens has it.
    func begin() { begin(Line.Ask(id: UUID(), what: .begin)) }

    func done() {
        guard var said, said.phase == .listening || said.phase == .kept else { return }
        let wasListening = said.phase == .listening
        said.phase = .working
        change(said)
        let mac = mac
        self.mac = nil
        Task {
            if wasListening {
                let heard = Task { await speech.finish() }
                // The keyboard gives up after five seconds, and would write a text that comes later a second time.
                let better = if let mac { await mac.ears.text(within: min(.seconds(4.5), .seconds(1.5) + mac.start.duration(to: .now) / 10)) } else { String?.none }
                guard self.said?.id == said.id else { return }
                if better != nil { isMacThere = true }
                if let mac, let better {
                    speech.stop()
                    said.words = mac.before.isEmpty ? better : mac.before + " " + better
                } else if case let words = await heard.value, !words.isEmpty { said.words = words }
            }
            guard self.said?.id == said.id else { return }
            said.phase = .done
            change(said)
            self.said = nil
            closeLater()
        }
    }

    func cancel() {
        said = nil
        Line.clear(.said)
        Line.call(.said)
        speech.stop()
        mac?.ears.drop()
        mac = nil
        closeLater()
    }

    /// Nobody can be heard any more, but nothing of what was said gets lost.
    private func keep(_ why: String) {
        close()
        guard var said, said.phase == .listening else { return }
        (said.phase, said.why) = (.kept, why)
        said.words = speech.words.isEmpty ? said.words : speech.words
        change(said)
        speech.stop()
        mac?.ears.drop()
        mac = nil
    }

    private func change(_ said: Line.Said) {
        self.said = said
        self.said?.at = .now
        Line.tell(self.said, at: .said)
    }

    /// While somebody talks, a quarter of an hour without a word means that they have forgotten it. Afterwards it is as long as they want.
    private func closeLater() {
        closing?.cancel()
        let minutes = said == nil ? Line.settings.minutes : 15
        closing = Task {
            try await Task.sleep(for: .seconds(minutes * 60))
            said == nil ? close() : keep("Nobody has said anything for a while")
        }
    }

    // MARK: - The microphone

    private func open() throws {
        guard !isOpen else { return }
        let session = AVAudioSession.sharedInstance()
        // A film or music in another app goes on.
        try session.setCategory(.playAndRecord, mode: .default, options: [.mixWithOthers, .allowBluetoothHFP, .defaultToSpeaker])
        // Otherwise no key of any keyboard could be felt while it listens.
        try? session.setAllowHapticsAndSystemSoundsDuringRecording(true)
        try session.setActive(true)
        let input = engine.inputNode, from = input.outputFormat(forBus: 0)
        guard from.sampleRate > 0, let to = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: Double(Speech.rate), channels: 1, interleaved: true),
              let converter = AVAudioConverter(from: from, to: to) else { throw CocoaError(.featureUnsupported) }
        input.installTap(onBus: 0, bufferSize: AVAudioFrameCount(from.sampleRate / 10), format: from, block: Self.tap(from: from, to: to, with: converter))
        engine.prepare()
        do { try engine.start() } catch {
            input.removeTap(onBus: 0)
            throw error
        }
        isOpen = true
    }

    /// It runs on a thread of the microphone, so it must not belong to the main one.
    private nonisolated static func tap(from: AVAudioFormat, to: AVAudioFormat, with converter: AVAudioConverter) -> AVAudioNodeTapBlock {
        { buffer, _ in
            let room = AVAudioFrameCount(Double(buffer.frameLength) * to.sampleRate / from.sampleRate) + 64
            guard let small = AVAudioPCMBuffer(pcmFormat: to, frameCapacity: room) else { return }
            var unread: AVAudioPCMBuffer? = buffer
            converter.convert(to: small, error: nil) { _, status in
                defer { unread = nil }
                status.pointee = unread == nil ? .noDataNow : .haveData
                return unread
            }
            let samples = UnsafeBufferPointer(start: small.int16ChannelData![0], count: Int(small.frameLength))
            let power = samples.reduce(Float(0)) { $0 + Float($1) * Float($1) } / Float(max(1, samples.count)), sound = Data(buffer: samples)
            DispatchQueue.main.async { MainActor.assumeIsolated { shared.hear(sound, level: power.squareRoot() / 32_768) } }
        }
    }

    /// Between two dictations the sound is thrown away at once.
    private func hear(_ sound: Data, level: Float) {
        guard said?.phase == .listening else { return }
        speech.hear(sound)
        mac?.ears.hear(sound)
        let shown = min(1, level * 9)
        levels = levels.dropFirst() + [shown]
        Line.call(.level, number: UInt64(shown * 1_000))
    }

    private func close(endsSession: Bool = true) {
        guard isOpen else { return }
        isOpen = false
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        if endsSession { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
    }
}
