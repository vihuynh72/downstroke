import AppKit
import Carbon.HIToolbox

/// Why a text was not written. In every case it lies on the clipboard.
public enum DeskError: LocalizedError, Equatable {
    /// The keyboard is no longer where the text was meant for.
    case elsewhere
    case password
    case noField
    /// With the name of the app.
    case notTaken(by: String)
    case notAllowed(in: String)

    /// One line for the person.
    public var errorDescription: String? {
        let reason = switch self {
        case .elsewhere: "You went to another window."
        case .password: "This is a password field."
        case .noField: "There is no text field here."
        case .notTaken(let app): "\(app.isEmpty ? "The app" : app) did not take it."
        case .notAllowed(let app): "I may not write in \(app.isEmpty ? "this app" : app)."
        }
        return reason + " Your text is on the clipboard."
    }
}

/// Finds out where the cursor is, and writes there.
public actor Desk {
    /// Other apps answer when they like. Whoever waits for them has a thread of its own.
    private let queue = DispatchSerialQueue(label: "dictation.desk", qos: .userInteractive)
    public nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    private let look: () -> Spot, read: (Place.Element) -> String?
    private let keyboard: @MainActor () -> Keyboard, keys: Keys, clipboard: Clipboard
    /// How many seconds an app has to take a text, and how long the text then stays on the clipboard. Some read it several times, and
    /// a clipboard manager can have been the first.
    private let patience: Double
    /// Where the last text went.
    private var last: (spot: Spot, text: String, time: ContinuousClock.Instant)?

    public init() {
        let reader = FieldReader()
        // Where the person has chosen single apps, macOS lets keys through only on this way.
        self.init(look: reader.look, read: reader.text, keyboard: Keyboard.now, post: { $0.post(tap: .cgSessionEventTap) }, board: .general, patience: 1)
    }

    /// Tests have a pretend app, a keyboard that nobody can change, and a clipboard of their own.
    init(look: @escaping () -> Spot, read: @escaping (Place.Element) -> String?, keyboard: @escaping @MainActor () -> Keyboard,
         post: @escaping (CGEvent) -> Void, board: NSPasteboard, patience: Double) {
        (self.look, self.read, self.keyboard, self.patience) = (look, read, keyboard, patience)
        (keys, clipboard) = (Keys(post: post), Clipboard(board))
    }

    /// Whether texts are pasted. Otherwise they are typed, because macOS would ask before the app can keep what the person has copied.
    /// They can allow it for good in the system settings, once macOS has asked them.
    public static var canPaste: Bool { NSPasteboard.general.accessBehavior == .alwaysAllow }

    /// Where the keyboard is now. It takes a few thousandths of a second, and about a tenth when the app hangs.
    /// Call it also when another app comes to the front: a browser tells about its fields only two seconds after the first question.
    ///
    /// `sincePress` is how long the person has not pressed a key or clicked, other than those for talking. Where an app does not say
    /// what stands before the cursor, it is the last text from here, if the person has touched nothing since.
    public func place(sincePress: Duration = .zero) -> Place {
        let spot = look()
        var place = spot.place
        guard let last, !place.isElsewhere(than: last.spot.place), spot.field == last.spot.field, sincePress > last.time.duration(to: .now) else { return place }
        switch place.field {
        case .unknown, .text(before: nil, _, _), .text(before: "", selection: "", _): place.field = .text(before: last.text, selection: "", after: nil)
        default: break
        }
        return place
    }

    /// Writes a text where the keyboard is now, instead of what is selected there, and exactly as it is. `Fit` makes it fit.
    /// It returns once the app has taken the text. What the person had copied is on the clipboard again a second later.
    ///
    /// `place` is where the text was meant for. When the person has gone to another window since, it is not written.
    public func insert(_ text: String, at place: Place? = nil) async throws {
        guard !text.isEmpty else { return }
        let keyboard = await keyboard()
        // From here on nothing waits for anybody else, so two texts cannot get mixed up.
        var spot = try target(for: text, meantFor: place)
        // Where macOS lets no letters through, they are lost without a word. That nobody takes a paste is noticed.
        let mayType = keyboard.isPlain && spot.reach == .everything
        var isTyped = mayType && Self.losesPastes(spot.place) && !text.contains(where: \.isNewline)
        if !isTyped {
            isTyped = !clipboard.keep() && mayType
            // What lies on the clipboard can take a moment to read, and the keyboard can be somewhere else by now.
            spot = try target(for: text, meantFor: place)
        }
        guard isTyped ? type(text, in: spot, keyboard) : paste(text, in: spot, keyboard) else {
            throw leave(text, spot.reach == .everything ? .notTaken(by: spot.place.app) : .notAllowed(in: spot.place.app))
        }
        last = (spot, text, .now)
    }

    /// What the field holds now that the last text went into, also when something else has the keyboard. Nil where the app does not say.
    public func textNow() -> String? {
        last.flatMap { $0.spot.place.isTerminal ? nil : $0.spot.field }.flatMap(read)
    }

    // MARK: Writing

    private func target(for text: String, meantFor place: Place?) throws -> Spot {
        let spot = look()
        if let place, spot.place.isElsewhere(than: place) { throw leave(text, .elsewhere) }
        switch spot.place.field {
        case .password: throw leave(text, .password)
        case .noField: throw leave(text, .noField)
        case .text, .unknown: if spot.reach == .nothing { throw leave(text, .notAllowed(in: spot.place.app)) }
        }
        return spot
    }

    private func leave(_ text: String, _ reason: DeskError) -> DeskError {
        clipboard.leave(text)
        return reason
    }

    private func paste(_ text: String, in spot: Spot, _ keyboard: Keyboard) -> Bool {
        guard let v = keyboard.v else { return false }
        let loan = clipboard.lend(text)
        defer {
            Task {
                try? await Task.sleep(for: .seconds(patience))
                clipboard.giveBack(loan)
            }
        }
        keys.press(v, holding: .command)
        if loan.isTaken(within: patience) { return true }
        // Letters only go where a field is known to be, because elsewhere they could be shortcuts.
        guard case .text = spot.place.field, keyboard.isPlain else { return false }
        // A cmd+V that the app gets to only later must find nothing, or the text would stand there twice.
        clipboard.withdraw(loan)
        return type(text, in: spot, keyboard)
    }

    private func type(_ text: String, in spot: Spot, _ keyboard: Keyboard) -> Bool {
        let place = spot.place, isAllTyped = keys.type(text, newLine: { newLine(in: place, keyboard) }, while: {
            let now = look().place
            return !now.isElsewhere(than: place) && now.field != .password
        })
        // A field that says nothing, or that it is empty, is believed.
        guard isAllTyped, case .text(let before?, let selection, _) = place.field, !before.isEmpty || !selection.isEmpty else { return isAllTyped }
        for _ in 0..<50 {
            if look().place.field != place.field { return true }
            usleep(UInt32(patience * 10_000))
        }
        return false
    }

    /// In a chat Return sends, and where it does not, Shift changes nothing or little.
    /// shortcut: goes by the best known apps, ask the field itself once apps can tell.
    private func newLine(in place: Place, _ keyboard: Keyboard) {
        let documents = [".textedit", ".notes", ".word", ".excel", ".pages", ".numbers", ".keynote", ".powerpoint", ".mail", ".outlook", ".xcode", ".obsidian", "notion.id"]
        if place.isTerminal { return keys.press(keyboard.j ?? CGKeyCode(kVK_ANSI_J), holding: .control) }
        // In a table, Shift goes up instead of down.
        let isDocument = documents.contains(where: place.bundle.lowercased().hasSuffix) || place.window.contains(#/- Google (Docs|Sheets|Slides)/#)
        keys.press(CGKeyCode(kVK_Return), holding: isDocument ? nil : .shift)
    }

    /// Chromium browsers read the clipboard after a cmd+V that a program has pressed, and now and then put nothing into the field.
    /// Typed letters arrive.
    private static func losesPastes(_ place: Place) -> Bool {
        guard case .text = place.field else { return false }
        return ["com.google.Chrome", "org.chromium.Chromium", "com.brave.Browser", "com.microsoft.edgemac", "company.thebrowser.", "com.vivaldi.Vivaldi",
                "com.operasoftware.Opera", "ai.perplexity.comet"].contains(where: place.bundle.hasPrefix)
    }
}
