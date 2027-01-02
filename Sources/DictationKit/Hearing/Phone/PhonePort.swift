import DictationKit
import Foundation
import IrohLib
import notify
import Security
import Synchronization

/// Lets the iPhone of this person ask this Mac what was said, from any network. Nothing runs until `iPhone/install.sh` has paired one, and
/// every other device is turned away before it can say anything. Neither the sound nor the text is kept or written down anywhere.
public actor PhonePort {
    private let folder: URL, read: @Sendable ([Float]) async -> String?, options: @Sendable () throws -> EndpointOptions
    private(set) var endpoint: Endpoint?
    private var isOpening = false
    private var talk: (connection: Connection, task: Task<Void, Never>)?

    /// The public key of the iPhone, which install.sh writes, and the one of this Mac, which it waits for. Read anew each time, because
    /// the person can have another iPhone, or none.
    private var phone: EndpointId? {
        (try? String(contentsOf: folder.appending(path: "iphone.txt"), encoding: .utf8)).flatMap { try? EndpointId.fromString(s: $0.trimmingCharacters(in: .whitespacesAndNewlines)) }
    }

    /// `read` is what other apps ask too. It says nil when it cannot, and for no sound at all it only gets ready.
    public init(folder: URL = Archive.standardFolder, options: @escaping @Sendable () throws -> EndpointOptions = { .init(secretKey: try key(), alpns: [MacEars.alpn]) },
                read: @escaping @Sendable ([Float]) async -> String?) {
        (self.folder, self.options, self.read) = (folder, options, read)
        var token: Int32 = 0
        notify_register_dispatch("dev.vihuynh72.downstroke.paired", &token, .global()) { [weak self] _ in Task { await self?.open() } }
        Task { await open() }
    }

    func open() async {
        guard endpoint == nil, !isOpening, phone != nil else { return }
        isOpening = true
        defer { isOpening = false }
        guard let endpoint = try? await Endpoint.bind(options: options()) else { return }
        self.endpoint = endpoint
        try? Data(endpoint.id().description.utf8).write(to: folder.appending(path: "mac.txt"))
        Task {
            while let incoming = await endpoint.acceptNext() {
                // Somebody who is slow to say who they are keeps nobody else waiting.
                Task { if let connection = try? await incoming.accept().connect() { await take(connection) } }
            }
        }
    }

    public func close() async { try? await endpoint?.close() }

    private func take(_ connection: Connection) async {
        // This waits for the first sound. An iPhone that only looks whether this Mac is there loads no model, and takes nobody's place.
        guard connection.remoteId() == phone, let stream = try? await connection.acceptBi() else { return Self.end(connection) }
        // It records one thing at a time, so it has given up the last one.
        let last = talk
        talk = (connection, Task {
            if let last {
                Self.end(last.connection)
                await last.task.value
            }
            try? await answer(connection, stream)
            Self.end(connection)
        })
    }

    private static func end(_ connection: Connection) { try? connection.close(errorCode: 0, reason: Data()) }

    /// The listener cuts, reads and joins it while the person talks, like what this Mac hears itself.
    private func answer(_ connection: Connection, _ stream: BiStream) async throws {
        let sound = stream.recv(), tape = Tape()
        var parts = Listener.Parts()
        (parts.ears, parts.source, parts.mayListen, parts.modelStays) = (Asked(read: read), { hears, _ in tape.connect(hears) }, { true }, .seconds(60))
        let listener = Listener(parts: parts)
        do {
            try await listener.begin()
            var unread = Data()
            while case let piece = try await sound.read(sizeLimit: 1 << 16), !piece.isEmpty {
                unread += piece
                // A piece can end in the middle of a number.
                let whole = unread.prefix(unread.count / 2 * 2)
                tape.play(whole.withUnsafeBytes { bytes in
                    stride(from: 0, to: bytes.count, by: 2).map { Float(Int16(littleEndian: bytes.loadUnaligned(fromByteOffset: $0, as: Int16.self))) / 32_768 }
                })
                unread = Data(unread.dropFirst(whole.count))
            }
            // The listener waits for the last word to end, and nothing more comes that could tell.
            tape.play([Float](repeating: 0, count: VoiceMeter.sampleRate / 5))
            let heard = await listener.finish()
            if let problem = heard.problem { throw HearingError(problem) }
            try await stream.send().writeAll(buf: Data(heard.text.utf8))
            try await stream.send().finish()
            _ = await connection.closed()
        } catch {
            await listener.drop()
            throw error
        }
    }

    /// The secret key of this Mac, which is made once.
    @Sendable public static func key() throws -> Data {
        let place: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: "dev.vihuynh72.downstroke.mac", kSecAttrLabel: "Downstroke, for your iPhone"]
        var found: CFTypeRef?
        switch SecItemCopyMatching(place.merging([kSecReturnData: true]) { $1 } as CFDictionary, &found) {
        case errSecSuccess: if let key = found as? Data { return key }
        case errSecItemNotFound:
            let key = SecretKey.generate().toBytes()
            if SecItemAdd(place.merging([kSecValueData: key]) { $1 } as CFDictionary, nil) == errSecSuccess { return key }
        default: break
        }
        throw HearingError("The Keychain does not give the key")
    }
}

/// What comes from the iPhone, in place of a microphone.
private final class Tape: SoundSource {
    private let hears = Mutex<(@Sendable ([Float], Double) -> Void)?>(nil)

    func connect(_ hears: @escaping @Sendable ([Float], Double) -> Void) -> Tape {
        self.hears.withLock { $0 = hears }
        return self
    }

    func play(_ sound: [Float]) { hears.withLock(\.self)?(sound, Double(VoiceMeter.sampleRate)) }

    /// The listener begins with the first sound, even when there is nothing in it.
    func start() { play([]) }
    func stop() {}
}

/// The model of the app, which is loaded and freed elsewhere.
private struct Asked: Hearing {
    let read: @Sendable ([Float]) async -> String?

    func load(from folder: URL, progress: @escaping @Sendable (Double) -> Void) async { _ = await read([]) }

    func read(_ sound: [Float]) async throws -> String {
        guard let text = await read(sound) else { throw HearingError("The Mac cannot right now") }
        return text
    }

    func rest() {}
}
