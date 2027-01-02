import DictationKit
import Foundation
import IrohLib
import Synchronization
import Testing
@testable import FarEars

/// A Mac with a pretend model and an iPhone. They talk over this computer only, without any server.
@Suite struct FarEarsTests {
    private let phone = SecretKey.generate()
    private let folder = URL.temporaryDirectory.appending(path: "downstroke.test.\(UUID().uuidString)")

    @Sendable private static func options(_ key: SecretKey) -> EndpointOptions {
        .init(preset: presetMinimal(), bindAddr: "127.0.0.1:0", secretKey: key.toBytes(), alpns: [MacEars.alpn], relayMode: .disabled())
    }

    private func mac(isPaired: Bool = true, read: @escaping @Sendable ([Float]) async -> String?) async throws -> (port: PhonePort, address: EndpointAddr?) {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if isPaired { try Data("\(phone.public())\n".utf8).write(to: folder.appending(path: "iphone.txt")) }
        let key = SecretKey.generate(), port = PhonePort(folder: folder, options: { Self.options(key) }, read: read)
        for _ in 0..<100 where await port.endpoint == nil && isPaired { try await Task.sleep(for: .milliseconds(20)) }
        return (port, await port.endpoint.map { EndpointAddr(id: $0.id(), relayUrl: nil, addresses: $0.boundSockets()) })
    }

    private func line(to address: EndpointAddr?, as key: SecretKey? = nil) throws -> MacLine { try MacLine(Self.options(key ?? phone), mac: #require(address)) }

    private func call(_ address: EndpointAddr?, as key: SecretKey? = nil) throws -> MacEars {
        try MacEars(line(to: address, as: key))
    }

    /// Ten syllables a second, in pieces that end in the middle of a number.
    private func talk(_ seconds: Int, to ears: MacEars) {
        let second = (0..<16_000).map { Int16($0 / 160 % 10 < 7 ? ($0 % 2 == 0 ? 3_000 : -3_000) : 10) }.withUnsafeBytes { Data($0) }
        for _ in 0..<seconds {
            ears.hear(second.prefix(1_601))
            ears.hear(second.dropFirst(1_601))
        }
    }

    /// Nothing comes, and that is clear after less than `seconds`.
    private func expectNothing(from ears: MacEars, within limit: Duration, after seconds: Int, _ place: SourceLocation = #_sourceLocation) async {
        let start = ContinuousClock.now, text = await ears.text(within: limit)
        #expect(text == nil && start.duration(to: .now) < .seconds(seconds), sourceLocation: place)
    }

    /// Says how many tenths of a second somebody spoke.
    @Sendable private static func count(_ sound: [Float]) async -> String? { "\(Int((Double(sound.count { abs($0) > 0.05 }) / 1_120).rounded()))" }

    @Test func theTextComesBackAndTheModelGetsReadyBefore() async throws {
        let asked = Mutex<[Int]>([])
        let isReady = { asked.withLock { $0.first == 0 } }
        let (port, address) = try await mac { sound in
            asked.withLock { $0.append(sound.count) }
            return await Self.count(sound)
        }
        // Somebody who only looks whether the Mac is there loads nothing.
        let line = try line(to: address), hello = MacEars(line)
        #expect(await hello.isThere())
        try await Task.sleep(for: .milliseconds(200))
        hello.drop()
        #expect(asked.withLock { $0.isEmpty })
        let ears = MacEars(line)
        talk(1, to: ears)
        for _ in 0..<100 where !isReady() { try await Task.sleep(for: .milliseconds(20)) }
        #expect(isReady())
        talk(2, to: ears)
        let text = await ears.text(within: .seconds(5))
        #expect(text == "30")
        // The next one goes over the same line, also after the app has slept.
        await line.wake()
        let next = MacEars(line)
        talk(1, to: next)
        #expect(await next.text(within: .seconds(5)) == "10")
        let id = await port.endpoint?.id().description
        #expect(try String(contentsOf: folder.appending(path: "mac.txt"), encoding: .utf8) == id)
        // Nothing of it lies anywhere.
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted() == ["iphone.txt", "mac.txt"])
        await port.close()
    }

    @Test func aStrangerGetsNothing() async throws {
        let wasAsked = Mutex(false)
        let (port, address) = try await mac { _ in
            wasAsked.withLock { $0 = true }
            return "secret"
        }
        let stranger = try call(address, as: .generate())
        talk(1, to: stranger)
        #expect(await stranger.text(within: .seconds(3)) == nil)
        #expect(wasAsked.withLock { !$0 })
        await port.close()
    }

    @Test func nothingListensBeforeAPhoneIsPaired() async throws {
        let port = try await mac(isPaired: false) { _ in "text" }.port
        await port.open()
        #expect(await port.endpoint == nil)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
        try Data(phone.public().description.utf8).write(to: folder.appending(path: "iphone.txt"))
        await port.open()
        // It may be opening already, because it looks by itself when it starts.
        for _ in 0..<100 where await port.endpoint == nil { try await Task.sleep(for: .milliseconds(20)) }
        #expect(await port.endpoint != nil)
        await port.close()
    }

    @Test func nobodyWaitsForAMacThatIsNotThereOrIsSlowOrCannot() async throws {
        let gone = try call(EndpointAddr(id: SecretKey.generate().public(), relayUrl: nil, addresses: ["127.0.0.1:9"]))
        #expect(await !gone.isThere(within: .milliseconds(300)))
        talk(1, to: gone)
        await expectNothing(from: gone, within: .milliseconds(300), after: 1)

        let (slow, address) = try await mac { _ in
            try? await Task.sleep(for: .seconds(2))
            return "late"
        }
        let ears = try call(address)
        talk(1, to: ears)
        await expectNothing(from: ears, within: .milliseconds(300), after: 1)
        await slow.close()

        let (busy, second) = try await mac { _ in nil }
        let refused = try call(second)
        talk(1, to: refused)
        await expectNothing(from: refused, within: .seconds(20), after: 5)
        await busy.close()
    }

    @Test func halfARecordingIsNotAnswered() async throws {
        let (port, address) = try await mac(read: Self.count)
        let broken = try call(address)
        talk(2, to: broken)
        try await Task.sleep(for: .milliseconds(300))
        await port.close()
        await expectNothing(from: broken, within: .seconds(20), after: 5)

        // Whoever throws a recording away and begins anew gets only the new one.
        let (again, second) = try await mac(read: Self.count)
        let line = try line(to: second), thrown = MacEars(line)
        talk(2, to: thrown)
        thrown.drop()
        let next = MacEars(line)
        talk(1, to: next)
        #expect(await next.text(within: .seconds(5)) == "10")
        await again.close()
    }

    @Test func fiveMinutesAreReadInPieces() async throws {
        let longest = Mutex(0)
        let (port, address) = try await mac { sound in
            longest.withLock { $0 = max($0, sound.count) }
            return sound.isEmpty ? "" : "la la la la"
        }
        let ears = try call(address)
        talk(300, to: ears)
        let text = await ears.text(within: .seconds(31))
        #expect(text?.split(separator: " ").count ?? 0 >= 32)
        #expect(longest.withLock { $0 } < 40 * 16_000)
        await port.close()
    }
}
