import Foundation

/// Lets other apps of this person on this Mac ask what was said, so that a large model lies in memory only once. Neither the sound nor
/// the text is kept or written down anywhere.
///
/// The question is a byte with the version and then the sound at 16 kHz, as Int16. The answer is the text in UTF-8, or nothing for
/// "I cannot right now".
public final class EarsPort {
    public static let name = "dev.vihuynh72.downstroke.ears"
    static let version: UInt8 = 1, longest = 60 * VoiceMeter.sampleRate

    /// What macOS gets to hold, for as long as it can still ask.
    private final class Ears {
        let read: @Sendable ([Float]) async -> String?
        init(_ read: @escaping @Sendable ([Float]) async -> String?) { self.read = read }
    }

    private let port: CFMessagePort

    /// `read` says nil when it cannot. It is asked for one sound at a time. Nil when another copy of the app answers already.
    public init?(name: String = name, read: @escaping @Sendable ([Float]) async -> String?) {
        let info = Unmanaged.passRetained(Ears(read))
        // It has to hold what it is given for as long as it needs it.
        var context = CFMessagePortContext(version: 0, info: info.toOpaque(), retain: { UnsafeRawPointer(Unmanaged<AnyObject>.fromOpaque($0!).retain().toOpaque()) },
                                           release: { Unmanaged<AnyObject>.fromOpaque($0!).release() }, copyDescription: nil)
        defer { info.release() }
        guard let port = CFMessagePortCreateLocal(nil, name as CFString, { _, _, question, info in
            guard let sound = EarsPort.sound(in: question as Data?), let info else { return nil }
            let ears = Unmanaged<Ears>.fromOpaque(info).takeUnretainedValue(), done = DispatchSemaphore(value: 0)
            nonisolated(unsafe) var text: String?
            Task {
                text = await ears.read(sound)
                done.signal()
            }
            // This is a thread of its own, and the next question waits behind it.
            done.wait()
            return text.map { Unmanaged.passRetained(Data($0.utf8) as CFData) }
        }, &context, nil) else { return nil }
        self.port = port
        CFMessagePortSetDispatchQueue(port, DispatchQueue(label: "downstroke.ears", qos: .userInitiated))
    }

    deinit { CFMessagePortInvalidate(port) }

    /// Nil for what this version does not understand, and for what would keep the model busy too long.
    static func sound(in question: Data?) -> [Float]? {
        guard let question, question.first == version, question.count % 2 == 1, question.count / 2 <= longest else { return nil }
        return question.withUnsafeBytes { bytes in
            stride(from: 1, to: bytes.count, by: 2).map { Float(Int16(littleEndian: bytes.loadUnaligned(fromByteOffset: $0, as: Int16.self))) / 32_768 }
        }
    }
}
