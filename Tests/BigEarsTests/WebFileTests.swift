import CryptoKit
import DictationKit
import Foundation
import Synchronization
import Testing
@testable import BigEars

/// A web with one file on it. It knows what was asked for, and can stop answering after a while.
private final class SmallWeb: URLProtocol {
    struct State {
        var file = Data(), asked: [String] = [], answers = Int.max
    }
    static let states = Mutex<[String: State]>([:])

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let url = request.url!, range = request.value(forHTTPHeaderField: "Range")!
        let state = Self.states.withLock { states in
            states[url.host()!]!.asked.append(range)
            states[url.host()!]!.answers -= 1
            return states[url.host()!]!
        }
        let ends = range.dropFirst("bytes=".count).split(separator: "-").map { Int($0)! }, isThere = state.answers >= 0
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: isThere ? 206 : 503, httpVersion: nil, headerFields: nil)!,
                            cacheStoragePolicy: .notAllowed)
        if isThere { client?.urlProtocol(self, didLoad: state.file[ends[0]...ends[1]]) }
        client?.urlProtocolDidFinishLoading(self)
    }
}

@Suite final class WebFileTests {
    private let folder = URL.temporaryDirectory.appending(path: "webfile-\(UUID().uuidString)"), host = UUID().uuidString.lowercased()
    private let data = Data((0..<100).map { UInt8($0) })
    private let web: URLSession = {
        let settings = URLSessionConfiguration.ephemeral
        settings.protocolClasses = [SmallWeb.self]
        return URLSession(configuration: settings)
    }()
    private var file: WebFile {
        WebFile(url: URL(string: "https://\(host)/model")!, bytes: 100, sha256: SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined(),
                piece: 40, pause: .zero)
    }
    private var asked: [String] { SmallWeb.states.withLock { $0[host]!.asked } }
    private var arrived: Data? { try? Data(contentsOf: folder.appending(path: "model")) }

    init() { serve(data) }
    deinit { try? FileManager.default.removeItem(at: folder) }

    private func serve(_ data: Data, answers: Int = .max) { SmallWeb.states.withLock { $0[host] = .init(file: data, answers: answers) } }

    private func fetch() async throws -> [Double] {
        var steps: [Double] = []
        try await WebFile.fetch([file], into: folder, from: web) { steps.append($0) }
        return steps
    }

    @Test func arrivesInPiecesAndOnlyOnce() async throws {
        #expect(try await fetch() == [0, 0.4, 0.8, 1])
        #expect(arrived == data && asked == ["bytes=0-39", "bytes=40-79", "bytes=80-99"])
        #expect(try await fetch() == [1])
        #expect(asked.count == 3)
    }

    @Test func goesOnWhereItStopped() async throws {
        serve(data, answers: 1)
        await #expect(throws: HearingError("the server answers 503")) { try await self.fetch() }
        #expect(arrived == nil && !file.isThere(in: folder))
        serve(data)
        #expect(try await fetch() == [0.4, 0.8, 1])
        #expect(arrived == data && asked == ["bytes=40-79", "bytes=80-99"])
    }

    @Test func startsOverWhenThePartFromTheLastTimeIsBroken() async throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(count: 60).write(to: folder.appending(path: "model.part"))
        _ = try await fetch()
        #expect(arrived == data)
    }

    @Test func whatArrivesBrokenIsNotKept() async throws {
        serve(Data(count: 100))
        await #expect(throws: HearingError("it arrives broken")) { try await self.fetch() }
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
    }

    @Test func aFileOfTheWrongSizeIsReplaced() async throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try data.prefix(99).write(to: folder.appending(path: "model"))
        #expect(!file.isThere(in: folder))
        _ = try await fetch()
        #expect(arrived == data)
    }
}
