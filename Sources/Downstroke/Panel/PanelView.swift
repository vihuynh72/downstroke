import DictationKit
import SwiftUI

/// What is looked for, the rows, and the foot. Icons stand in one column and words in the next, from top to bottom.
struct PanelView: View {
    @Bindable var panel: PanelModel
    @FocusState private var isTyping: Bool

    static let size = NSSize(width: 480, height: 490)
    static let top = 52.0, bottom = 44.0, corner = 16.0, inset = 8.0

    var body: some View {
        VStack(spacing: 0) {
            if panel.settings.page == nil { find } else { title }
            Ink.raised.frame(height: 1)
            Group {
                switch panel.settings.page {
                case nil: list
                case .names: NamesView(names: panel.settings.names)
                case .page: PageView(pages: panel.settings.pages)
                default: SettingsView(settings: panel.settings)
                }
            }
            .frame(maxHeight: .infinity)
            Ink.raised.frame(height: 1)
            foot
        }
        .font(Ink.text).foregroundStyle(Ink.ink).autocorrectionDisabled()
        .frame(width: Self.size.width, height: Self.size.height)
        .background(Ink.ground, in: shape)
        .overlay(shape.strokeBorder(Ink.hairline))
        .onChange(of: panel.correction == nil) { if $1 { isTyping = true } }
    }

    private var shape: some InsettableShape { RoundedRectangle(cornerRadius: Self.corner, style: .continuous) }

    private var find: some View {
        HStack(spacing: 12) {
            Image(nsImage: AppDelegate.icon ?? NSImage()).foregroundStyle(Ink.muted).frame(width: 20).accessibilityHidden(true)
            field("Find what you said", $panel.words)
        }
        .padding(.horizontal, 20).frame(height: Self.top)
    }

    private func field(_ hint: String, _ text: Binding<String>) -> some View {
        TextField(hint, text: text, prompt: Text(hint).foregroundStyle(Ink.muted))
            .textFieldStyle(.plain).font(Ink.find).tint(Ink.ink)
            .focused($isTyping).onAppear { isTyping = true }
            .accessibilityLabel(hint)
    }

    /// The way back, and what the page is called or what is looked for there.
    private var title: some View {
        HStack(spacing: 0) {
            Button(action: panel.settings.back) {
                HStack(spacing: 12) {
                    Image(systemName: "chevron.left").font(.system(size: 13, weight: .medium)).foregroundStyle(Ink.muted).frame(width: 20)
                    if panel.settings.page != .names {
                        Text(panel.settings.title).font(Ink.find)
                        Spacer()
                    }
                }
                .padding(.leading, 20).padding(.trailing, 12).frame(height: Self.top).contentShape(.rect)
            }
            .buttonStyle(.plain).accessibilityLabel("Back from \(panel.settings.title)")
            if panel.settings.page == .names { field("Find or add a name", Bindable(panel.settings.names).typed) }
            if panel.settings.file != nil { Signs(signs: [.init("square.and.pencil", "Open the file", "⌘O", act: panel.settings.openFile)]).padding(.trailing, 12) }
        }
    }

    @ViewBuilder private var list: some View {
        if let rows = panel.rows, !rows.isEmpty {
            RowList(choice: panel.choice) {
                ForEach(rows) { row in RowView(panel: panel, row: row).onAppear { if row.id == rows.last?.id { panel.more() } } }
            }
        } else if panel.rows == nil {
            Color.clear
        } else if panel.hasNothing {
            HStack(spacing: 8) {
                Text("Hold")
                Keycap("fn")
                Text("and talk")
            }
            .foregroundStyle(Ink.muted).accessibilityElement(children: .combine)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // Or begin with what was dictated elsewhere.
            .overlay(alignment: .top) { panel.settings.willow.map { LineView(line: $0, isChosen: true).padding(Self.inset) } }
        } else {
            Text("Nothing with these words. Try just one").foregroundStyle(Ink.muted)
        }
    }

    /// What to press in any app, and what there is beside the texts.
    private var foot: some View {
        HStack(spacing: 6) {
            if let trouble = panel.trouble {
                Image(systemName: "exclamationmark.triangle").font(.system(size: 13, weight: .medium)).frame(width: 20).padding(.trailing, 6)
                Text(trouble).lineLimit(1).foregroundStyle(Ink.ink)
            } else {
                HStack(spacing: 6) {
                    Keycap("fn")
                    Text("Talk").padding(.trailing, 10)
                    Keycap("fn")
                    Keycap("⌃")
                    Text("Scribe")
                }
                .accessibilityElement(children: .ignore).accessibilityAddTraits(.isStaticText)
                .accessibilityLabel("Hold fn to talk, and Control with it for Scribe")
            }
            Spacer()
            Signs(signs: [.init("gearshape", "Settings", "⌘,", act: panel.toggleSettings), .init("power", "Quit", "⌘Q") { NSApp.terminate(nil) }])
        }
        .font(Ink.words).foregroundStyle(Ink.muted)
        .padding(.leading, 20).padding(.trailing, 12).frame(height: Self.bottom)
    }
}

/// Rows that scroll, and go along with the one that is chosen.
struct RowList<ID: Hashable, Rows: View>: View {
    let choice: Choice<ID>
    @ViewBuilder let rows: () -> Rows

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView { LazyVStack(spacing: 0, content: rows) }
                .contentMargins(PanelView.inset, for: .scrollContent).scrollIndicators(.never).scrollBounceBehavior(.basedOnSize)
                // An opened row has its new height only after this.
                .onChange(of: choice.steps) { Task { choice.id.map { scroll.scrollTo($0) } } }
        }
    }
}

/// A key as it is on the keyboard.
struct Keycap: View {
    let name: String
    init(_ name: String) { self.name = name }

    var body: some View {
        // Geist has no signs for these keys.
        Text(name).font(.system(size: 12, weight: .medium)).foregroundStyle(Ink.ink)
            .padding(.horizontal, 6).frame(minWidth: 22, minHeight: 20).fixedSize()
            .background(Ink.raised, in: .rect(cornerRadius: 5))
            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Ink.hairline))
    }
}

/// Something to press, with the key that does the same.
struct KeyButton: View {
    let name: String, key: String, act: () -> Void
    init(_ name: String, _ key: String, act: @escaping () -> Void) { (self.name, self.key, self.act) = (name, key, act) }

    var body: some View {
        Button(action: act) {
            HStack(spacing: 8) {
                Text(name).font(Ink.words).foregroundStyle(Ink.ink)
                Keycap(key)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain).accessibilityLabel(name)
    }
}

/// Icons to press. What the one under the pointer is called, and its key, stand in front of them.
struct Signs: View {
    struct Sign {
        let icon: String, name: String, key: String, act: () -> Void
        init(_ icon: String, _ name: String, _ key: String, act: @escaping () -> Void) { (self.icon, self.name, self.key, self.act) = (icon, name, key, act) }
    }
    let signs: [Sign]
    @State private var over: String?

    var body: some View {
        HStack(spacing: 0) {
            if let sign = signs.first(where: { $0.name == over }) {
                Text(sign.name).foregroundStyle(Ink.ink).padding(.trailing, 8)
                Keycap(sign.key).padding(.trailing, 6)
            }
            ForEach(signs, id: \.name) { sign in
                Button(action: sign.act) {
                    Image(systemName: sign.icon).font(.system(size: 13, weight: .medium)).foregroundStyle(over == sign.name ? Ink.ink : Ink.muted)
                        .frame(width: 28, height: 28).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .onHover { over = $0 ? sign.name : over == sign.name ? nil : over }
                .accessibilityLabel(sign.name)
            }
        }
        .font(Ink.words)
    }
}
