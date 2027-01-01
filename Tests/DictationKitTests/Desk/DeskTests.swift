import AppKit
import Carbon.HIToolbox
import Testing
@testable import DictationKit

extension NSPasteboard {
    /// The name that macOS calls unique is only the time, so two programs that run tests at once can get the same one.
    static func ofOurOwn() -> NSPasteboard { NSPasteboard(name: .init("dictation-\(UUID())")) }
}

/// Writes into a pretend app, on a clipboard of its own. No event reaches the Mac.
@MainActor @Suite(.serialized, .timeLimit(.minutes(1))) final class DeskTests {
    /// One field that does what the keys say, as far as it is told to.
    private final class App: Reader {
        var place = Place(app: "Chat", bundle: "com.example.chat", field: .text(before: "", selection: "", after: "")), reach = Reach.everything
        var takesPastes = true, takesLetters = true
        /// Which field has the keyboard, whether the one before is gone, and whether each look gives it another name.
        var field = DeskTests.element(1), isBuiltAnew = false, isNamedAnew = false
        /// What the field becomes at the second look.
        var second: Place.Field?
        /// What the person does after some letters.
        var later = {}
        /// How often it still has to be asked for its page. And it can hang, and then does nothing and gets to the keys later. In a browser
        /// only the page does, and the window goes on answering.
        var sleeps = 0, hangs = false, answers = true, wakesAtTheNextLook = false
        private(set) var events: [CGEvent] = [], waiting: [CGEvent] = [], text = "", looks = 0
        /// What lay on the clipboard with the last paste, and while letters came.
        private(set) var marks: [NSPasteboard.PasteboardType] = [], left: String?
        let board = NSPasteboard.ofOurOwn()

        func wake() -> Bool {
            sleeps -= 1
            return sleeps < 0
        }

        func look() -> Spot {
            if wakesAtTheNextLook, !waiting.isEmpty { DispatchQueue.main.sync { goOn() } }
            guard answers else { return Spot(place: Place(app: place.app, bundle: place.bundle)) }
            looks += 1
            if looks == 2, let second { place.field = second }
            return Spot(place: place, reach: reach, field: isNamedAnew ? DeskTests.element(pid_t(100 + looks)) : field, isOnAPage: hangs)
        }

        func exists(_ field: Place.Element) -> Bool { !isBuiltAnew }
        func text(of field: Place.Element) -> String? { text }
        func counted(in field: Place.Element) -> String? { nil }
        func select(_ stretch: Range<Int>, in field: Place.Element) -> String? { nil }

        /// On the main thread, where everything that uses a clipboard belongs.
        func take(_ event: CGEvent) { DispatchQueue.main.sync { get(event) } }

        /// Gets to everything that was pressed meanwhile.
        func goOn() {
            (hangs, answers, wakesAtTheNextLook) = (false, true, false)
            let pressed = waiting
            waiting = []
            pressed.forEach(get)
        }

        private func get(_ event: CGEvent) {
            if hangs {
                waiting.append(event)
                return later()
            }
            events.append(event)
            guard event.type == .keyDown else { return }
            var units = [UInt16](repeating: 0, count: 40), count = 0
            event.keyboardGetUnicodeString(maxStringLength: 40, actualStringLength: &count, unicodeString: &units)
            let key = Int(event.getIntegerValueField(.keyboardEventKeycode)), isPaste = key == kVK_ANSI_V && event.flags.contains(.maskCommand)
            let new = isPaste ? takesPastes ? board.string(forType: .string) ?? "" : ""
                : !takesLetters ? "" : key == 0 ? String(decoding: units.prefix(count), as: UTF16.self) : "\n"
            if isPaste { marks = board.types ?? [] } else if key == 0 { left = board.string(forType: .string) }
            text += new
            if case .text(let before?, _, let after) = place.field, !new.isEmpty { place.field = .text(before: before + new, selection: "", after: after) }
            if text.count > 100 { later() }
        }
    }

    private let app = App()
    /// Stands for any window or field.
    private nonisolated static func element(_ number: pid_t) -> Place.Element { Place.Element(node: AXUIElementCreateApplication(number)) }

    private func desk(isPlain: Bool = true, patience: Double = 0.05) -> Desk {
        Desk(reader: app, keyboard: { Keyboard(v: 9, isPlain: isPlain) }, post: app.take, board: app.board, patience: patience)
    }

    init() {
        app.place.home = Self.element(2)
        copy("my own")
    }
    isolated deinit { app.board.releaseGlobally() }

    private func copy(_ text: String, _ mark: String? = nil) {
        app.board.clearContents()
        app.board.setString(text, forType: .string)
        app.board.setData(Data([1, 2]), forType: .init("com.example.private"))
        if let mark { app.board.setData(Data(), forType: .init(mark)) }
    }

    private var copied: String? { app.board.string(forType: .string) }
    /// A busy machine may need longer.
    private func comesBack(_ text: String = "my own") async throws -> Bool {
        for _ in 0..<200 where copied != text { try await Task.sleep(for: .milliseconds(50)) }
        return copied == text
    }

    // MARK: Pasting

    @Test func pastesAndGivesTheClipboardBack() async throws {
        try await desk().insert("Hello.")
        #expect(app.text == "Hello." && app.marks.contains(.init("org.nspasteboard.TransientType")))
        #expect(app.events.map(\.type) == [.flagsChanged, .keyDown, .keyUp, .flagsChanged] && app.events.last?.flags.contains(.maskCommand) == false)
        #expect(app.events.allSatisfy { $0.getIntegerValueField(.eventSourceUserData) == HandsMark.value })
        #expect(try await comesBack() && app.board.data(forType: .init("com.example.private")) == Data([1, 2]))
    }

    @Test func twoTextsInARowDoNotKeepEachOther() async throws {
        let desk = desk()
        try await desk.insert("One.")
        try await desk.insert(" Two.")
        #expect(app.text == "One. Two.")
        #expect(try await comesBack())
    }

    /// A button that copies, and every text field of the app. This brought the app down when the desk had a thread of its own for it.
    @Test func theRestOfTheAppUsesTheClipboardToo() async throws {
        let desk = desk(), writing = Task { for _ in 0..<25 { try await desk.insert("Hello.") } }
        var isDone = false
        Task {
            _ = await writing.result
            isDone = true
        }
        while !isDone {
            for _ in 0..<20 { _ = (app.board.types, copied) }
            try await Task.sleep(for: .microseconds(100))
        }
        try await writing.value
        #expect(app.text.count == 150)
    }

    @Test func eachTextStaysThereForItsOwnTime() {
        let clipboard = Clipboard(app.board)
        #expect(clipboard.keep())
        let one = clipboard.lend("One."), two = clipboard.lend("Two.")
        clipboard.giveBack(one)
        #expect(copied == "Two.")
        // Some programs write the same text again, without anybody having copied something.
        copy("Two.")
        clipboard.giveBack(two)
        #expect(copied == "my own")
        // What the person copies meanwhile stays, and so does a text that was left for them.
        let three = clipboard.lend("Three.")
        copy("newer")
        clipboard.giveBack(three)
        #expect(clipboard.keep() && copied == "newer")
        let four = clipboard.lend("Four.")
        clipboard.leave("Five.")
        clipboard.giveBack(four)
        #expect(copied == "Five.")
    }

    @Test func whatIsCopiedBetweenTwoTextsComesBack() async throws {
        let desk = desk()
        try await desk.insert("One.")
        copy("newer")
        try await desk.insert("Two.")
        #expect(try await comesBack("newer") && app.text == "One.Two.")
    }

    /// A paste that comes too late would put it there twice, so the clipboard is empty while it types.
    @Test func typesWhereAFieldTakesNoPaste() async throws {
        (app.takesPastes, app.place.field) = (false, .text(before: "So ", selection: "", after: ""))
        try await desk().insert("we go.")
        #expect(app.text == "we go." && app.left == nil)
        #expect(try await comesBack())
    }

    /// The person presses Command before they press V.
    @Test func whatWasCopiedIsBackWhenThePersonNeedsIt() async throws {
        let desk = desk(patience: 50)
        try await desk.insert("Hello.")
        #expect(copied == "Hello.")
        await desk.giveBack()
        #expect(copied == "my own")
        copy("newer")
        await desk.giveBack()
        #expect(copied == "newer")
    }

    /// It can hang already before the text comes, or only then.
    @Test(arguments: [true, false]) func anAppThatHangsGetsTheTextWhenItWakesUp(isEarly: Bool) async throws {
        let desk = desk(patience: 0.3), place = await desk.place()
        (app.hangs, app.answers) = (true, !isEarly)
        app.later = { [app] in app.answers = false }
        let writing = Task { try await desk.insert("we go.", at: place) }
        while app.waiting.isEmpty { try await Task.sleep(for: .milliseconds(1)) }
        try await Task.sleep(for: .milliseconds(700))
        app.goOn()
        try await writing.value
        #expect(app.text == "we go.")
        #expect(try await comesBack())
    }

    /// Nobody waits for ever. The text lies there for the person by then, and for the app too.
    @Test func anAppThatDoesNotWakeUpGetsTheTextLater() async throws {
        app.later = { [app] in app.answers = false }
        app.hangs = true
        let desk = desk()
        await #expect(throws: DeskError.notTaken(by: "Chat")) { try await desk.insert("we go.") }
        await desk.giveBack()
        #expect(copied == "we go.")
        app.goOn()
        #expect(app.text == "we go.")
    }

    @Test func anAppThatWakesUpInTheLastMomentGetsNoLettersToo() async throws {
        (app.hangs, app.wakesAtTheNextLook) = (true, true)
        try await desk().insert("we go.")
        #expect(app.text == "we go.")
    }

    /// The letters are on their way by then, and the cmd+V before them must not find what the person had copied.
    @Test func aPageThatHangsGetsTheTextOnceToo() async throws {
        app.hangs = true
        let desk = desk(patience: 0.3)
        // An empty field is believed.
        try await desk.insert("we go.")
        await desk.giveBack()
        try await Task.sleep(for: .milliseconds(450))
        #expect(copied == nil)
        app.goOn()
        // For another one it waits.
        app.hangs = true
        let writing = Task { try await desk.insert(" And stay.") }
        try await Task.sleep(for: .milliseconds(900))
        #expect(copied == nil)
        app.goOn()
        try await writing.value
        #expect(app.text == "we go. And stay.")
    }

    // MARK: Typing

    /// Somebody has copied a password. A clipboard that macOS would ask about is treated the same.
    @Test func typesWhereTheClipboardMayNotBeRead() async throws {
        copy("secret", "org.nspasteboard.ConcealedType")
        let text = String(repeating: "Ein Wörtchen 👩‍👧 und ", count: 20), count = app.board.changeCount
        try await desk().insert(text)
        #expect(app.text == text && copied == "secret" && app.board.changeCount == count)
        #expect(app.events.count(where: { $0.type == .keyDown }) < text.count / 10)
    }

    @Test func aBrowserThatLosesPastesGetsLetters() async throws {
        app.place.bundle = "com.google.Chrome"
        try await desk().insert("Hello.")
        #expect(app.text == "Hello." && app.marks.isEmpty)
        // Without a field they could be shortcuts of the page.
        (app.place.field, app.takesLetters) = (.unknown, false)
        try await desk().insert(" Again.")
        #expect(app.text == "Hello. Again.")
    }

    /// Return alone would send a message.
    @Test(arguments: [("com.example.chat", "", .maskShift), ("com.apple.mail", "", []), ("com.apple.Safari", "Plan - Google Docs", [])] as [(String, String, CGEventFlags)])
    func aNewLineSendsNothing(bundle: String, window: String, flag: CGEventFlags) async throws {
        copy("secret", "org.nspasteboard.ConcealedType")
        app.place = Place(app: "", bundle: bundle, window: window, field: .text(before: nil, selection: "", after: nil))
        try await desk().insert("a\nb")
        let line = try #require(app.events.first { $0.type == .keyDown && $0.getIntegerValueField(.keyboardEventKeycode) != 0 })
        #expect(app.text == "a\nb" && Int(line.getIntegerValueField(.keyboardEventKeycode)) == kVK_Return)
        #expect(line.flags.intersection([.maskControl, .maskShift, .maskCommand]) == flag)
    }

    /// A line break would run the first line in a shell, and without the space the next text would stick to this one.
    @Test func inATerminalATextIsOneLineWithASpaceBehindIt() async throws {
        (app.place.isTerminal, app.place.field) = (true, .text(before: nil, selection: "", after: nil))
        let desk = desk()
        try await desk.insert("Hi Sam,\n\nthe deck is ready. \r\n")
        #expect(app.text == "Hi Sam, the deck is ready. ")
        #expect(await desk.place(sincePress: .seconds(900)).field == .text(before: app.text, selection: "", after: nil))
        copy("secret", "org.nspasteboard.ConcealedType")
        try await desk.insert("One\n  two")
        #expect(app.text == "Hi Sam, the deck is ready. One two ")
    }

    /// macOS drops them in an app that was not chosen, and nothing would tell that the text is lost.
    @Test func typesOnlyWhereLettersArrive() async throws {
        copy("secret", "org.nspasteboard.ConcealedType")
        (app.place.field, app.reach, app.takesPastes) = (.unknown, .chosenApps, false)
        await #expect(throws: DeskError.notAllowed(in: "Chat")) { try await desk().insert("Hello.") }
        #expect(copied == "Hello." && app.text == "")
    }

    /// Telex would make "á" of "as".
    @Test func doesNotTypeThroughAnInputMethod() async throws {
        copy("secret", "org.nspasteboard.ConcealedType")
        try await desk(isPlain: false).insert("as it is")
        #expect(app.text == "as it is" && app.events.count == 4)
    }

    // MARK: No place for it

    @Test func looksOnceMoreRightBeforeThePaste() async throws {
        app.second = .password
        await #expect(throws: DeskError.password) { try await desk().insert("Hello.") }
        #expect(app.events.isEmpty && copied == "Hello.")
    }

    @Test(arguments: [(Place.Field.password, Reach.everything, DeskError.password, 0), (.noField, .everything, .noField, 0), (.unknown, .nothing, .notAllowed(in: "Chat"), 0),
                      (.unknown, .chosenApps, .notAllowed(in: "Chat"), 4), (.unknown, .everything, .notTaken(by: "Chat"), 4)])
    func leavesTheTextOnTheClipboard(field: Place.Field, reach: Reach, error: DeskError, events: Int) async throws {
        (app.place.field, app.reach, app.takesPastes) = (field, reach, false)
        await #expect(throws: error) { try await desk().insert("Hello.") }
        #expect(copied == "Hello." && app.events.count == events)
        #expect(error.localizedDescription.hasSuffix("Your text is on the clipboard.") && error.localizedDescription.count < 60)
    }

    /// Between the last word and the text lie some tenths of a second, and a few seconds when Claude writes it.
    @Test func neverWritesIntoAnotherWindow() async throws {
        let desk = desk(), place = await desk.place()
        for (bundle, window) in [("com.example.chat", 3), ("com.example.mail", 2)] as [(String, pid_t)] {
            (app.place.bundle, app.place.home) = (bundle, Self.element(window))
            await #expect(throws: DeskError.elsewhere) { try await desk.insert("Hello.", at: place) }
            #expect(app.events.isEmpty && copied == "Hello.")
        }
        // The same window with a new title, and one that the app does not name this time.
        for window in [Self.element(2), nil] {
            app.place = Place(app: "Chat", bundle: "com.example.chat", window: "✳ Working", field: .unknown)
            app.place.home = window
            try await desk.insert("Hello.", at: place)
        }
        #expect(app.text == "Hello.Hello.")
    }

    /// Two terminals, two tabs or two chats share a window.
    @Test func neverWritesIntoAnotherFieldOfTheWindow() async throws {
        let desk = desk(), place = await desk.place()
        app.field = Self.element(4)
        for time in [Duration.zero, .seconds(900)] {
            await #expect(throws: DeskError.elsewhere) { try await desk.insert("Hello.", at: place, sincePress: time) }
            await #expect(throws: DeskError.elsewhere) { try await desk.replace(with: "Hello.", sincePress: time, at: place) }
        }
        #expect(app.events.isEmpty && copied == "Hello.")
        app.field = Self.element(1)
        try await desk.insert("Hello.", at: place)
        #expect(app.text == "Hello.")
    }

    /// Many web pages do that by themselves, and a chat that somebody opens has a new field too.
    @Test func aFieldThatIsBuiltAnewIsTheSameUntilSomebodyClicks() async throws {
        let desk = desk(), place = await desk.place()
        (app.field, app.isBuiltAnew) = (Self.element(4), true)
        try await desk.insert("Hello.", at: place, sincePress: .seconds(900))
        await #expect(throws: DeskError.elsewhere) { try await desk.insert(" Again.", at: place) }
        #expect(app.text == "Hello.")
    }

    /// The field of a chat can stay when another one is opened.
    @Test func neverWritesIntoAnotherPageWithTheSameField() async throws {
        app.place.page = URL(string: "https://example.com/chat/1?x=1#end")
        let desk = desk(), place = await desk.place()
        app.place.page = URL(string: "https://example.com/chat/1")
        try await desk.insert("One.", at: place)
        for page in ["https://example.com/chat/2", "https://example.org/chat/1"] {
            app.place.page = URL(string: page)
            await #expect(throws: DeskError.elsewhere) { try await desk.insert("Two.", at: place) }
            // A new chat gets an address of its own by itself.
            try await desk.insert("+", at: place, sincePress: .seconds(900))
        }
        app.place.page = nil
        try await desk.insert("Three.", at: place)
        #expect(app.text == "One.++Three.")
    }

    @Test func anAppThatNamesItsFieldAnewEveryTimeSaysNothingByThat() async throws {
        app.isNamedAnew = true
        let desk = desk(), place = await desk.place()
        try await desk.insert("Hello.", at: place)
        #expect(app.text == "Hello.")
    }

    /// The speech model was still being prepared, or Claude took its time.
    @Test func aLateTextStaysOutOfWhatSomebodyTypes() async throws {
        let desk = desk()
        var place = await desk.place()
        place.time = .now - .seconds(11)
        await #expect(throws: DeskError.late) { try await desk.insert("Hello.", at: place, sincePress: .seconds(5)) }
        #expect(app.events.isEmpty && copied == "Hello.")
        // They have only waited for it.
        try await desk.insert("One.", at: place, sincePress: .seconds(900))
        place.time = .now - .seconds(2)
        try await desk.insert("Two.", at: place, sincePress: .seconds(1))
        #expect(app.text == "One.Two.")
    }

    /// A text that is only there to be read, in an app that does not say so.
    @Test func noticesWhenNotEvenLettersArrive() async throws {
        (app.takesPastes, app.takesLetters, app.place.field) = (false, false, .text(before: "So ", selection: "", after: ""))
        await #expect(throws: DeskError.notTaken(by: "Chat")) { try await desk().insert("we go.") }
        #expect(copied == "we go.")
    }

    @Test(arguments: [true, false]) func stopsTypingWhenThePersonGoesElsewhere(isPassword: Bool) async throws {
        app.place.bundle = "com.google.Chrome"
        app.later = { [app] in if isPassword { app.place.field = .password } else { app.field = Self.element(4) } }
        let text = String(repeating: "a long text ", count: 200)
        await #expect(throws: DeskError.elsewhere) { try await desk().insert(text) }
        #expect(app.text.count < 1000 && copied == text)
    }

    // MARK: Apps that are made of web pages

    @Test(arguments: [(0, 1), (2, 3), (9, 5)]) func asksAnAppThatIsOnlyJustStartingAgain(refusals: Int, questions: Int) async {
        app.sleeps = refusals
        await desk().wake()
        #expect(refusals - app.sleeps == questions && app.looks == 0)
    }

    // MARK: The next text

    @Test func knowsItsLastTextWhereTheAppSaysNothing() async throws {
        let desk = desk(), own = Place.Field.text(before: "Hello.", selection: "", after: nil)
        app.place.field = .text(before: nil, selection: "", after: nil)
        try await desk.insert("Hello.")
        let time = ContinuousClock.now
        for field in [Place.Field.unknown, .text(before: nil, selection: "", after: nil), .text(before: "", selection: "", after: "")] {
            app.place.field = field
            #expect(await desk.place(sincePress: .seconds(900)).field == own)
            // They have pressed Return since, or nobody knows.
            #expect(await desk.place(sincePress: time.duration(to: .now) / 2).field == field)
            #expect(await desk.place().field == field)
        }
        app.place.field = .text(before: "Hello. And", selection: "", after: "")
        #expect(await desk.place(sincePress: .seconds(900)).field == app.place.field)
        (app.place.home, app.place.field) = (Self.element(3), .unknown)
        #expect(await desk.place(sincePress: .seconds(900)).field == .unknown)
    }

    @Test func readsTheLastFieldAgain() async throws {
        let desk = desk()
        #expect(await desk.textNow() == nil)
        try await desk.insert("Hello.")
        #expect(await desk.textNow() == "Hello.")
        // What a terminal says of itself is not what somebody has written there.
        app.place.isTerminal = true
        try await desk.insert("ls")
        #expect(await desk.textNow() == nil)
    }
}
