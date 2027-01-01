import CoreGraphics
import Testing
@testable import Typing

@Suite struct TypingTests {
    private let size = CGSize(width: 393, height: 216)

    @Test(arguments: [Board.Page.letters, .numbers, .signs, .emoji], [true, false]) func everyPointBelongsToOneKey(page: Board.Page, showsGlobe: Bool) {
        let board = Board(page: page, shift: .off, size: size, showsGlobe: showsGlobe, extra: ["@", "."])
        for x in stride(from: 0.5, to: size.width, by: 3) {
            // Above the last row there are the emoji.
            for y in stride(from: page == .emoji ? 162.5 : 0.5, to: size.height, by: 3) { #expect(board.places.count { $0.reach.contains(CGPoint(x: x, y: y)) } == 1, "\(x) \(y)") }
        }
        for place in board.places {
            #expect(place.reach.contains(place.frame) && place.frame.width > 25 && place.frame.maxX <= size.width)
            #expect(board.place(at: CGPoint(x: place.frame.midX, y: place.frame.midY)) == place)
        }
    }

    /// Measured on the keyboard of iOS 27, on an iPhone that is 393 points wide: where a key begins, and how wide it is.
    @Test(arguments: [(Board.Page.letters, "q", 6.7, 32.6), (.letters, "a", 25.7, 32.6), (.letters, "z", 64.3, 32.6), (.letters, "m", 296, 32.6), (.numbers, ".", 64.3, 48)])
    func aKeyIsWhereItIsOnTheOtherKeyboard(page: Board.Page, letter: String, x: Double, width: Double) throws {
        let frame = try #require(Board(page: page, shift: .off, size: size, showsGlobe: false).places.first { $0.key == .text(letter) }).frame
        #expect(abs(frame.minX - x) < 0.8 && abs(frame.width - width) < 0.8, "\(frame)")
    }

    @Test(arguments: [(Board.Key.shift, 6.7, 44.0, 684 - 575.0), (.delete, 342.3, 44.3, 109), (.page(.numbers), 6.7, 42, 163), (.page(.emoji), 54.7, 42.3, 163), (.space, 103, 187, 163), (.enter, 296, 90.7, 163)])
    func soIsEveryOtherKey(key: Board.Key, x: Double, width: Double, y: Double) throws {
        let frame = try #require(Board(page: .letters, shift: .off, size: size, showsGlobe: false).places.first { $0.key == key }).frame
        #expect(abs(frame.minX - x) < 0.8 && abs(frame.width - width) < 0.8 && frame.minY == y && frame.height == 43, "\(frame)")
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
