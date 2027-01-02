import Foundation
import Testing
@testable import DictationKit

/// Another app asks, and a pretend model answers.
@Suite struct EarsPortTests {
    private let name = "dev.vihuynh72.downstroke.test.\(UUID().uuidString)"

    private func question(_ sound: [Int16], version: UInt8 = EarsPort.version) -> Data {
        Data([version]) + sound.withUnsafeBytes { Data($0) }
    }

    /// Nil when nobody answers at all.
    private func answer(to question: Data) async -> String? {
        await withCheckedContinuation { asked in
            DispatchQueue.global().async { [name] in
                var answer: Unmanaged<CFData>?
                guard let port = CFMessagePortCreateRemote(nil, name as CFString),
                      CFMessagePortSendRequest(port, 0, question as CFData, 5, 5, "answer" as CFString, &answer) == kCFMessagePortSuccess
                else { return asked.resume(returning: nil) }
                asked.resume(returning: String(decoding: answer?.takeRetainedValue() as Data? ?? Data(), as: UTF8.self))
            }
        }
    }

    @Test func theSoundArrivesAndTheTextComesBack() async {
        let port = EarsPort(name: name) { $0 == [0, 0.5, -1] ? "Café, please" : "wrong" }
        #expect(await answer(to: question([0, 16_384, -32_768])) == "Café, please")
        withExtendedLifetime(port) {}
    }

    @Test func aMinuteFitsAndMoreIsRefused() async {
        let port = EarsPort(name: name) { "\($0.count)" }, minute = [Int16](repeating: 7, count: 960_000)
        #expect(await answer(to: question(minute)) == "960000")
        #expect(await answer(to: question(minute + [7])) == "")
        withExtendedLifetime(port) {}
    }

    @Test func itSaysThatItCannot() async {
        let port = EarsPort(name: name) { $0.isEmpty ? nil : "text" }
        #expect(await answer(to: question([])) == "")
        #expect(await answer(to: question([1], version: 2)) == "")
        #expect(await answer(to: Data()) == "")
        #expect(await answer(to: question([1]) + [0]) == "")
        #expect(await answer(to: question([1])) == "text")
        withExtendedLifetime(port) {}
    }

    /// Nobody gets the text of somebody else, and the model never has two at once.
    @Test func everybodyGetsTheirOwnAnswer() async {
        actor Model {
            var isBusy = false
            func read(_ sound: [Float]) async -> String {
                guard !isBusy else { return "two at once" }
                isBusy = true
                try? await Task.sleep(for: .milliseconds(20))
                isBusy = false
                return "\(sound.count)"
            }
        }
        let model = Model(), port = EarsPort(name: name) { await model.read($0) }
        async let one = answer(to: question([1])), two = answer(to: question([1, 2]))
        #expect(await [one, two] == ["1", "2"])
        withExtendedLifetime(port) {}
    }

    @Test func nobodyAnswersOnceItIsGone() async {
        var port = EarsPort(name: name) { _ in "text" }
        #expect(port != nil)
        port = nil
        #expect(await answer(to: question([1])) == nil)
    }
}
