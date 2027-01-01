import CoreGraphics
import Testing
@testable import Typing

@Suite struct TypingTests {
    private let size = CGSize(width: 393, height: 216)

    @Test(arguments: [Board.Page.letters, .numbers, .signs], [true, false]) func everyPointBelongsToOneKey(page: Board.Page, showsGlobe: Bool) {
        let board = Board(page: page, shift: .off, size: size, showsGlobe: showsGlobe, extra: ["@", "."])
        for x in stride(from: 0.5, to: size.width, by: 3) {
            for y in stride(from: 0.5, to: size.height, by: 3) { #expect(board.places.count { $0.reach.contains(CGPoint(x: x, y: y)) } == 1, "\(x) \(y)") }
        }
        for place in board.places {
            #expect(place.reach.contains(place.frame) && place.frame.width > 25 && place.frame.maxX <= size.width)
            #expect(board.place(at: CGPoint(x: place.frame.midX, y: place.frame.midY)) == place)
        }
    }

    @Test func aFingerBesideTheKeysMeansTheNearestOne() {
        let board = Board(page: .letters, shift: .once, size: size, showsGlobe: false)
        #expect(board.place(at: CGPoint(x: 2, y: 70))?.key == .text("A"))
        #expect(board.place(at: CGPoint(x: 5, y: -8))?.key == .text("Q"))
        #expect(board.place(at: CGPoint(x: 390, y: 230))?.key == .enter)
    }

    @Test(arguments: [(nil, true), ("", true), ("Hi.", false), ("Hi. ", true), ("Hi ", false), ("Really? ", true), ("He said \"no.\" ", true), ("One\n", true), ("a, ", false), ("  ", true)])
    func aSentenceBeginsWithACapital(before: String?, begins: Bool) { #expect(Typing.beginsASentence(after: before) == begins) }

    @Test(arguments: [("Hi ", true), ("Hi. ", false), ("Hi  ", false), ("Hi", false), (" ", false), ("(yes) ", true)])
    func twoSpacesAreAFullStop(before: String, isStop: Bool) { #expect(Typing.isFullStop(after: before) == isStop) }

    @Test(arguments: [("Hi there", 5), ("Hi there ", 6), ("Hi", 2), ("", 1), ("  ", 2)])
    func aWholeWordGoes(before: String, count: Int) { #expect(Typing.lengthOfTheLastWord(in: before) == count) }
}
