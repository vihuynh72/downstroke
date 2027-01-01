import CoreAudio
import Foundation

/// Something that delivers sound, as `Microphone` does.
public protocol SoundSource: Sendable {
    func start()
    func stop()
}

/// The microphone that `InputDevice` picks. It is open only between `start` and `stop`, and it opens again by itself when
/// the device changes or goes away.
///
/// It talks to Core Audio itself. An `AVAudioEngine` first joins the microphone and the loudspeakers in a device of its own,
/// and with a headset on that took one to two seconds. This takes a twentieth of a second.
public final class Microphone: SoundSource, @unchecked Sendable {
    // Opening a device blocks for a while, so it happens here and not on the main thread.
    // Everything that changes is touched only on this queue.
    private let queue = DispatchQueue(label: "openwhisper.microphone", qos: .userInteractive)
    private let onAudio: @Sendable ([Float], Double) -> Void
    private let onFailure: @Sendable (String) -> Void
    private var wanted = false
    private var current: (device: InputDevice, reader: AudioDeviceIOProcID)?
    /// Counts how often a device was opened, so that a look that was meant for an earlier one does nothing.
    private var opened = 0
    private var timer: DispatchSourceTimer?
    /// When the device that is open has sent sound last.
    private var heard: ContinuousClock.Instant?

    /// `onAudio` gets everything the microphone hears, as one channel, and its sample rate. `onFailure` gets one line for
    /// the person when it could not be opened, or went away and there is no other.
    public init(onAudio: @escaping @Sendable ([Float], Double) -> Void, onFailure: @escaping @Sendable (String) -> Void) {
        self.onAudio = onAudio
        self.onFailure = onFailure
    }

    public func start() {
        queue.async {
            self.wanted = true
            self.open(triesLeft: 5)
        }
    }

    public func stop() {
        queue.async {
            self.wanted = false
            self.close()
        }
    }

    /// Tries more than once, because a device that was just connected is not ready at once.
    private func open(triesLeft: Int) {
        guard wanted, current == nil else { return }
        let device = InputDevice.current
        guard triesLeft > 0 else {
            return onFailure(device.map { $0.isDeaf ? "The lid is closed, so the microphone is off" : "The microphone does not open" }
                ?? "There is no microphone")
        }
        if let device, !device.isDeaf {
            let ring = SampleRing()
            var reader: AudioDeviceIOProcID?
            AudioDeviceCreateIOProcIDWithBlock(&reader, device.id, nil) { _, sound, _, _, _ in ring.write(sound) }
            if let reader {
                current = (device, reader)
                opened += 1
                if AudioDeviceStart(device.id, reader) == noErr {
                    deliver(from: ring, of: device)
                    return watch(opened, triesLeft: triesLeft)
                }
                close()
            }
        }
        queue.asyncAfter(deadline: .now() + 0.3) { self.open(triesLeft: triesLeft - 1) }
    }

    private func deliver(from ring: SampleRing, of input: InputDevice) {
        let device = AudioHardwareDevice(id: input.id)
        // What was heard by an earlier device says nothing about this one.
        heard = nil
        // Strict, or macOS slows it down while the app seems to do nothing.
        let timer = DispatchSource.makeTimerSource(flags: .strict, queue: queue)
        timer.schedule(deadline: .now(), repeating: .milliseconds(10), leeway: .milliseconds(0))
        timer.setEventHandler { [self] in
            let samples = ring.take()
            if !samples.isEmpty {
                heard = .now
                // A headset may change its sample rate at the very moment it starts.
                onAudio(samples, (try? device.nominalSampleRate) ?? input.rate)
            } else if let heard, (try? device.isAlive) == false || heard.duration(to: .now) > .milliseconds(500) {
                // It has gone away. Even a quiet room has sound, so one that falls silent counts as well.
                close()
                open(triesLeft: 5)
            }
        }
        timer.activate()
        self.timer = timer
    }

    /// Looks every two seconds whether this is still the right device. One that has sent nothing until then is opened again.
    private func watch(_ number: Int, triesLeft: Int) {
        queue.asyncAfter(deadline: .now() + 2) { [weak self] in
            guard let self, let current, opened == number else { return }
            let isRight = InputDevice.current?.id == current.device.id && !current.device.isDeaf
            if heard != nil, isRight { return watch(number, triesLeft: 5) }
            close()
            open(triesLeft: isRight ? triesLeft - 1 : 5)
        }
    }

    private func close() {
        if let (device, reader) = current {
            AudioDeviceStop(device.id, reader)
            AudioDeviceDestroyIOProcID(device.id, reader)
        }
        current = nil
        timer?.cancel()
        timer = nil
    }
}
