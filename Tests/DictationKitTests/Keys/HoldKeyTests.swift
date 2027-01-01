import DictationKit
import Testing

@Suite struct HoldKeyTests {
    typealias Happening = (time: Double, event: HoldKey.Event)

    /// All that the key asks for when these things happen one after the other.
    private func signs(_ happenings: [Happening]) -> [KeySign] {
        var key = HoldKey()
        return happenings.flatMap { key.take($0.event, at: $0.time) }
    }

    private let press = HoldKey.Event.press(withControl: false)
    private let pressWithControl = HoldKey.Event.press(withControl: true)
    private let control = HoldKey.Event.control(isDown: true)
    private let letter = HoldKey.Event.other
    private let isHeld = HoldKey.Event.look(isHeld: true)
    private let isUp = HoldKey.Event.look(isHeld: false)
    /// Two taps: from here on it goes on without the key.
    private var twice: [Happening] { [(0, press), (0.1, .release), (0.3, press), (0.4, .release)] }

    // MARK: Holding

    @Test func listensFromTheMomentTheKeyGoesDown() {
        #expect(signs([(0, press)]) == [.begin(.dictate)])
    }

    @Test func isFinishedWhenTheKeyIsLetGo() {
        #expect(signs([(0, press), (0.3, .release)]) == [.begin(.dictate), .finish])
        #expect(signs([(0, press), (660, .release)]) == [.begin(.dictate), .finish])
    }

    @Test func theNextDictationCanBeginAtOnce() {
        #expect(signs([(0, press), (2, .release), (2.01, press), (4, .release)])
            == [.begin(.dictate), .finish, .begin(.dictate), .finish])
    }

    // MARK: Pressing twice

    @Test func oneTapIsThrownAwayOnceNoSecondOneCanCome() {
        #expect(signs([(0, press), (0.29, .release), (0.63, isUp)]) == [.begin(.dictate)])
        #expect(signs([(0, press), (0.29, .release), (0.65, isUp), (9, isUp)]) == [.begin(.dictate), .cancel])
    }

    @Test func twoTapsGoOnWithoutTheKeyUntilTheNextPress() {
        #expect(signs([(0, press), (0.1, .release), (0.44, press)]) == [.begin(.dictate)])
        #expect(signs([(0, press), (0.1, .release), (0.44, press), (0.7, .release)]) == [.begin(.dictate), .lock])
        #expect(signs(twice + [(5, isUp), (300, press), (300.1, .release), (301, isUp)])
            == [.begin(.dictate), .lock, .finish])
    }

    @Test func aTouchAndThenAHoldEndsWhenTheKeyIsLetGo() {
        #expect(signs([(0, press), (0.1, .release), (0.25, press), (0.55, .release)]) == [.begin(.dictate), .finish])
        #expect(signs([(0, press), (0.1, .release), (0.3, pressWithControl), (9, .release), (9.1, press)])
            == [.begin(.dictate), .change(.scribe), .finish, .begin(.dictate)])
        // Its first moment can still be a shortcut.
        #expect(signs([(0, press), (0.1, .release), (0.3, press), (0.5, letter), (0.6, .release)]) == [.begin(.dictate), .cancel])
    }

    @Test func aSecondPressThatComesTooLateBeginsAnew() {
        #expect(signs([(0, press), (0.1, .release), (0.46, press)]) == [.begin(.dictate), .cancel, .begin(.dictate)])
    }

    @Test func aPressRightAfterALongOneIsNoSecondPress() {
        #expect(signs([(0, press), (1, .release), (1.1, press), (1.2, .release), (1.3, press), (1.4, .release)])
            == [.begin(.dictate), .finish, .begin(.dictate), .lock])
    }

    // MARK: Scribe

    @Test func controlMakesItScribeInEitherOrder() {
        #expect(signs([(0, press), (0.1, control), (1, .release)]) == [.begin(.dictate), .change(.scribe), .finish])
        #expect(signs([(0, pressWithControl), (1, .release)]) == [.begin(.scribe), .finish])
    }

    @Test func bothKeysTwiceKeepScribeOn() {
        #expect(signs([(0, pressWithControl), (0.1, .release), (0.3, pressWithControl), (0.4, .release)])
            == [.begin(.scribe), .lock])
        #expect(signs([(0, press), (0.02, control), (0.1, .release), (0.3, press), (0.32, control), (0.4, .release)])
            == [.begin(.dictate), .change(.scribe), .lock])
        // Control came only with the second press, or between the two.
        #expect(signs([(0, press), (0.1, .release), (0.3, pressWithControl), (0.4, .release)])
            == [.begin(.dictate), .change(.scribe), .lock])
        #expect(signs([(0, press), (0.1, .release), (0.2, control), (0.3, pressWithControl), (0.4, .release)])
            == [.begin(.dictate), .change(.scribe), .lock])
    }

    @Test func afterScribeTheNextOneIsPlainAgain() {
        #expect(signs([(0, pressWithControl), (1, .release), (2, control), (3, press)])
            == [.begin(.scribe), .finish, .begin(.dictate)])
    }

    // MARK: Twice, in every order

    /// `F` and `C` are Fn and Control going down, `f` and `c` coming up, each `step` seconds after the one before. A space is a
    /// pause of five seconds.
    private func signs(_ keys: String, step: Double) -> [KeySign] {
        var key = HoldKey(), time = 0.0, isFnDown = false, isControlDown = false
        return keys.flatMap { letter in
            time += letter == " " ? 5 : step
            switch letter {
            case "F", "f":
                isFnDown = letter == "F"
                return key.take(isFnDown ? .press(withControl: isControlDown) : .release, at: time)
            case "C", "c":
                isControlDown = letter == "C"
                return key.take(.control(isDown: isControlDown), at: time)
            default: return key.take(.look(isHeld: isFnDown), at: time)
            }
        }
    }

    /// From both keys at the same moment to one every quarter of a second.
    private let speeds = [0, 0.03, 0.08, 0.15, 0.25]
    /// Both keys pressed twice: whichever goes down first, whether they both come up between the two or one of them stays down,
    /// and whichever comes up first at the end.
    private var bothTwice: [String] {
        ["FC", "CF"].flatMap { down in
            ["fcFC", "fcCF", "cfFC", "cfCF", "fF", "cC"].flatMap { between in ["fc", "cf"].map { down + between + $0 } }
        }
    }
    private func scribe(_ keys: String) -> [KeySign] {
        keys.first == "F" ? [.begin(.dictate), .change(.scribe)] : [.begin(.scribe)]
    }

    @Test func bothKeysTwiceAreScribeWithFreeHands() {
        for keys in bothTwice { for speed in speeds {
            #expect(signs(keys, step: speed) == scribe(keys) + [.lock], "\(keys) at \(speed)")
        } }
    }

    @Test func theNextPressEndsItWhicheverKeyComesFirst() {
        let ends = ["Ff", "FCfc", "FCcf", "CFfc", "CFcf"]
        for keys in bothTwice { for end in ends { for speed in speeds {
            #expect(signs(keys + " " + end + " F", step: speed) == scribe(keys) + [.lock, .finish, .begin(.dictate)],
                    "\(keys) and \(end) at \(speed)")
        } } }
        // A dictation stays one, also with Control at its end.
        for end in ends { for speed in speeds {
            #expect(signs("FfFf " + end + " F", step: speed) == [.begin(.dictate), .lock, .finish, .begin(.dictate)])
        } }
    }

    @Test func controlWithOnlyOneOfTheTwoIsEnough() {
        for keys in ["FCfcFf", "FCcfFf", "CFfcFf", "CFcfFf", "FCfFcf", "CFfFcf"] { for speed in speeds {
            #expect(signs(keys, step: speed) == scribe(keys) + [.lock], "\(keys) at \(speed)")
        } }
        for keys in ["FfFCfc", "FfFCcf", "FfCFfc", "FfCFcf"] { for speed in speeds {
            #expect(signs(keys, step: speed) == [.begin(.dictate), .change(.scribe), .lock], "\(keys) at \(speed)")
        } }
    }

    @Test func aHoldWithBothKeysEndsWithFn() {
        let holds = ["FC fc", "FC cf", "CF fc", "CF cf", "FCc f", "CFc f", "FCcC fc", "FCcC cf", "FCfcFC fc", "CFfF cf", "FCc Cc f"]
        // Control was only tapped, in a first touch and in the hold after it, or long after the beginning.
        let taps = ["FCcfFCc f", "CFcfCFc f", "F Cfc", "F Ccf"]
        for keys in holds + taps { for speed in speeds {
            #expect(signs(keys, step: speed) == scribe(keys) + [.finish], "\(keys) at \(speed)")
        } }
    }

    /// Fn comes up first and goes down last, so it pauses for longer than the person.
    @Test func thePauseIsTheOneBetweenTheTwoPresses() {
        #expect(signs([(0, pressWithControl), (0.1, .release), (0.15, .control(isDown: false)), (0.48, control),
                       (0.55, pressWithControl), (0.65, .release)]) == [.begin(.scribe), .lock])
    }

    // MARK: Other keys

    @Test func anotherKeyMakesItAShortcut() {
        #expect(signs([(0, press), (0.2, letter), (0.5, .release)]) == [.begin(.dictate), .cancel])
        #expect(signs([(0, press), (0.1, control), (0.2, letter), (0.5, .release)])
            == [.begin(.dictate), .change(.scribe), .cancel])
        #expect(signs([(0, press), (0.1, .release), (0.2, letter), (0.3, press)])
            == [.begin(.dictate), .cancel, .begin(.dictate)])
    }

    @Test func aBumpedKeyLaterOnChangesNothing() {
        #expect(signs([(0, press), (0.29, letter)]) == [.begin(.dictate), .cancel])
        #expect(signs([(0, press), (0.3, letter), (60, letter), (61, .release)]) == [.begin(.dictate), .finish])
        #expect(signs([(0, press), (0.1, control), (5, letter), (6, .release)])
            == [.begin(.dictate), .change(.scribe), .finish])
    }

    @Test func onesHandsAreFreeToTypeAfterTwoTaps() {
        #expect(signs(twice + [(3, letter), (4, letter), (5, press)]) == [.begin(.dictate), .lock, .finish])
    }

    @Test func withFreeHandsControlIsOnlyTyping() {
        #expect(signs(twice + [(3, control), (3.1, letter), (3.2, .control(isDown: false)), (5, control), (5.1, pressWithControl)])
            == [.begin(.dictate), .lock, .finish])
    }

    @Test func escapeAlwaysCancels() {
        #expect(signs([(0, press), (5, .escape), (6, .release)]) == [.begin(.dictate), .cancel])
        #expect(signs([(0, press), (0.1, .release), (0.2, .escape), (1, isUp)]) == [.begin(.dictate), .cancel])
        #expect(signs(twice + [(5, .escape), (6, isUp)]) == [.begin(.dictate), .lock, .cancel])
        // The text may still be on its way.
        #expect(signs([(0, press), (1, .release), (1.1, .escape)]) == [.begin(.dictate), .finish, .cancel])
    }

    // MARK: Nothing keeps it listening

    @Test func aReleaseThatGotLostIsNoticed() {
        #expect(signs([(0, press), (0.05, isHeld), (4, isHeld), (4.05, isUp), (4.1, .release)])
            == [.begin(.dictate), .finish])
        // The one of a tap too, be it the first or the second.
        #expect(signs([(0, press), (0.05, isHeld), (0.1, isUp), (0.3, press), (0.35, isHeld), (0.4, isUp), (9, isUp)])
            == [.begin(.dictate), .lock])
    }

    @Test func macOSIsNotBelievedAboutAKeyItNeverSaw() {
        #expect(signs([(0, press), (0.05, isUp), (3, isUp)]) == [.begin(.dictate)])
        #expect(signs([(0, press), (0.05, isUp), (3, isUp), (4, .release)]) == [.begin(.dictate), .finish])
    }

    @Test func withoutAnyReleaseTheNextPressEndsIt() {
        #expect(signs([(0, press), (60, press), (60.1, .release)]) == [.begin(.dictate), .finish])
    }

    @Test func somethingElseThanAKeyCanEndIt() {
        #expect(signs([(0, press), (5, .end(.cancel)), (900, .release)]) == [.begin(.dictate), .cancel])
        #expect(signs(twice + [(5, .end(.finish)), (6, press)]) == [.begin(.dictate), .lock, .finish, .begin(.dictate)])
        #expect(signs([(0, .end(.finish))]).isEmpty)
    }

    // MARK: The last text once more

    @Test func asksForTheLastTextOnlyWhileNobodyIsHeard() {
        #expect(signs([(0, .again)]) == [.again])
        #expect(signs([(0, press), (1, .again), (2, .release), (3, .again)]) == [.begin(.dictate), .finish, .again])
        #expect(signs([(0, press), (0.1, .release), (0.2, .again)]) == [.begin(.dictate)])
        #expect(signs(twice + [(3, .again)]) == [.begin(.dictate), .lock])
    }

    @Test func nothingHappensWithoutTheKey() {
        #expect(signs([(0, control), (1, letter), (2, letter), (3, .release), (4, isUp), (5, isHeld)]).isEmpty)
    }

    @Test func knowsWhetherSomebodyIsHeard() {
        var key = HoldKey()
        #expect(!key.isListening)
        for (time, event) in twice {
            _ = key.take(event, at: time)
            #expect(key.isListening)
        }
        _ = key.take(press, at: 5)
        #expect(!key.isListening)
    }
}
