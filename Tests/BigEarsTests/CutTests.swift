import DictationKit
import Testing
@testable import BigEars

@Suite struct CutTests {
    private let second = VoiceMeter.sampleRate

    /// A voice that is as loud as it gets, apart from a pause at each of these seconds.
    private func voice(_ seconds: Int, pausesAt pauses: [Double] = []) -> [Float] {
        var sound = [Float](repeating: 0.5, count: seconds * second)
        for pause in pauses {
            let start = Int(pause * Double(second))
            sound.replaceSubrange(start..<start + second / 2, with: repeatElement(0.001, count: second / 2))
        }
        return sound
    }

    @Test func whatFitsIsNotCut() {
        #expect(Cut.pieces(of: []) == [0..<0])
        #expect(Cut.pieces(of: voice(35)) == [0..<35 * second])
    }

    @Test func aLongOneIsCutInAPauseNearTheMiddle() {
        let pieces = Cut.pieces(of: voice(50, pausesAt: [10, 26.2, 40]))
        #expect(pieces.count == 2 && pieces[0].lowerBound == 0 && pieces[1].upperBound == 50 * second)
        #expect(pieces[0].upperBound == pieces[1].lowerBound)
        #expect((26.2...26.7).contains(Double(pieces[0].upperBound) / Double(second)))
    }

    @Test(arguments: [36, 60, 61, 100, 660]) func noPieceIsTooLongOrMuchShorterThanTheOthers(seconds: Int) {
        let pieces = Cut.pieces(of: voice(seconds))
        #expect(pieces.first?.lowerBound == 0 && pieces.last?.upperBound == seconds * second)
        #expect(zip(pieces, pieces.dropFirst()).allSatisfy { $0.upperBound == $1.lowerBound })
        #expect(pieces.allSatisfy { (13 * second...35 * second).contains($0.count) })
    }
}
