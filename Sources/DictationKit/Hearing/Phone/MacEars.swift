import Foundation
import IrohLib
import Synchronization

/// The way to the person's own Mac. It stays open as long as the app runs, because finding it anew takes seconds in a mobile network.
public actor MacLine {
    private let options: EndpointOptions, mac: EndpointAddr
    private var endpoint: Task<Endpoint, any Error>?

    public init(_ options: EndpointOptions, mac: EndpointAddr) { (self.options, self.mac) = (options, mac) }

    /// While an app sleeps, iOS can take its sockets, and the network can be another one.
    public func wake() async { await (try? endpoint?.value)?.networkChange() }

    func connect() async throws -> Connection {
        let opening = endpoint ?? Task { [options] in try await Endpoint.bind(options: options) }
        endpoint = opening
        do { _ = try await opening.value } catch {
            endpoint = nil
            throw error
        }
        return try await opening.value.connect(addr: mac, alpn: MacEars.alpn)
    }
}

/// The speech model of the person's own Mac, asked from the iPhone, for one recording. The two find each other by their public keys, in
/// any network, and nobody between them can read what they say.
///
/// The sound goes over while somebody talks, at 16 kHz as Int16, and the text comes back in UTF-8.
public final class MacEars: Sendable {
    public static let alpn = Data("downstroke/ears/1".utf8)

    private let sound: AsyncStream<Data>.Continuation
    private let answers: AsyncStream<String>, answer: AsyncStream<String>.Continuation
    private let asking: Task<Void, Never>
    private let stands: Stands, start = ContinuousClock.now

    private final class Stands: Sendable { let yet = Mutex(false) }

    /// Connects at once, so that the Mac is there when they are done. Until then the sound waits here.
    public init(_ line: MacLine) {
        let (pieces, sound) = AsyncStream<Data>.makeStream(), (answers, answer) = AsyncStream<String>.makeStream(), stands = Stands()
        (self.sound, self.answers, self.answer, self.stands) = (sound, answers, answer, stands)
        asking = Task {
            defer { answer.finish() }
            guard let connection = try? await line.connect() else { return }
            let end: @Sendable () -> Void = { try? connection.close(errorCode: 0, reason: Data()) }
            defer { end() }
            // Iroh does not notice that a task is cancelled, but it does notice this.
            await withTaskCancellationHandler {
                stands.yet.withLock { $0 = true }
                // A Mac that cannot right now sends nothing, and a stream that breaks off looks the same.
                if let text = try? await Self.text(of: pieces, over: connection), !text.isEmpty { answer.yield(text) }
            } onCancel: { end() }
        }
    }

    private static func text(of pieces: AsyncStream<Data>, over connection: Connection) async throws -> String {
        let stream = try await connection.openBi()
        for await piece in pieces { try await stream.send().writeAll(buf: piece) }
        // Otherwise half of a recording would look like a whole one.
        try Task.checkCancellation()
        try await stream.send().finish()
        return String(decoding: try await stream.recv().readToEnd(sizeLimit: 1 << 20), as: UTF8.self)
    }

    public func hear(_ piece: Data) { sound.yield(piece) }

    /// What was said, or nil when the Mac has no text within `limit`. One that was not there for five seconds is not waited
    /// for.
    public func text(within limit: Duration) async -> String? {
        sound.finish()
        defer { drop() }
        guard stands.yet.withLock({ $0 }) || start.duration(to: .now) < .seconds(5) else { return nil }
        let late = Task {
            try await Task.sleep(for: limit)
            answer.finish()
        }
        defer { late.cancel() }
        return await answers.first { _ in true }
    }

    /// Whether the Mac is there, for somebody who has nothing to say yet.
    public func isThere(within limit: Duration = .seconds(8)) async -> Bool {
        while !stands.yet.withLock({ $0 }), start.duration(to: .now) < limit, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(100)) }
        return stands.yet.withLock { $0 }
    }

    /// Nobody needs the text any more.
    public func drop() { asking.cancel() }
}
