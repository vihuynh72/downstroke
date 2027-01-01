import DictationKit
import SwiftUI

/// The app that a text went to, the text in one line, and how long ago. Opened, the text goes on below its first line, and there is
/// what can be done with it.
struct RowView: View {
    let panel: PanelModel, row: Dictation
    static let height = 40.0

    private var isOpen: Bool { panel.opened == row.id }
    private var isChosen: Bool { panel.choice.id == row.id }

    var body: some View {
        if panel.bin.id == row.id { Gone(undo: panel.undo) } else {
            VStack(spacing: 0) {
                HStack(alignment: .top, spacing: 12) {
                    AppIcon(bundle: row.bundle, isGrey: !isChosen).frame(height: Self.height)
                    if isOpen { WholeText(panel: panel, row: row) } else {
                        Text(Self.line(of: row.text, finding: panel.words)).lineLimit(1).frame(maxWidth: .infinity, minHeight: Self.height, alignment: .leading)
                    }
                    HStack(spacing: 8) {
                        if row.isScribe { Image(systemName: "pencil").font(.system(size: 12, weight: .medium)) }
                        Text(Self.ago(row.date)).font(Ink.number)
                    }
                    .foregroundStyle(Ink.muted).frame(height: Self.height)
                }
                .padding(.leading, 12).padding(.trailing, 32)
                .accessibilityElement(children: isOpen && panel.correction != nil ? .contain : .ignore)
                .accessibilityLabel(row.text)
                .accessibilityValue(Self.spoken(row))
                .accessibilityAddTraits(isChosen ? [.isButton, .isSelected] : .isButton)
                .accessibilityAction { panel.copy(row) }
                .accessibilityAction(named: isOpen ? "Close" : "Open") { panel.open(row) }
                .accessibilityAction(named: "Play") { panel.play(row) }
                .accessibilityAction(named: "Correct") { panel.correct(row) }
                .accessibilityAction(named: "Delete") { panel.delete(row) }
                .overlay(alignment: .topTrailing) { end }
                if isOpen { tools }
            }
            .background(isChosen ? Ink.raised : .clear, in: .rect(cornerRadius: PanelView.corner - PanelView.inset))
            .contentShape(.rect)
            .onTapGesture { if !isOpen || panel.correction == nil { panel.copy(row) } }
            .onHover { if $0 { panel.point(at: row) } }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { panel.places[row.id] = $0 }
        }
    }

    private var end: some View {
        Button { panel.open(row) } label: {
            Image(systemName: isOpen ? "chevron.up" : "chevron.down").font(.system(size: 10, weight: .semibold))
                .opacity(isChosen ? 1 : 0).frame(width: 36, height: Self.height).contentShape(.rect)
        }
        // The row itself has this among its actions, so that nobody has to stop twice at each.
        .buttonStyle(.plain).accessibilityHidden(true)
    }

    private var tools: some View {
        HStack(spacing: 16) {
            if let sound = panel.sound, panel.correction == nil { SoundView(sound: sound) }
            Spacer()
            if panel.correction == nil {
                Signs(signs: [.init("square.on.square", "Copy", "↩") { panel.copy(row) }, .init("character.cursor.ibeam", "Correct", "⌘E") { panel.correct(row) },
                              .init("trash", "Delete", "⌘⌫") { panel.delete(row) }])
            } else {
                KeyButton("Cancel", "esc") { panel.correction = nil }
                KeyButton("Save", "↩", act: panel.save).padding(.trailing, 4)
            }
        }
        .padding(.leading, 44).padding(.trailing, 4).padding(.bottom, 8).frame(height: 36)
    }

    /// A long text is one line too. When something is looked for, the line begins shortly before it, and what was found stands out.
    static func line(of text: String, finding words: String) -> AttributedString {
        let words = Archive.words(in: words)
        func places(in text: String) -> [Range<String.Index>] { words.compactMap { text.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) } }
        var start = text.startIndex
        if let first = places(in: text).map(\.lowerBound).min(), text.distance(from: start, to: first) > 36 {
            start = text[text.index(first, offsetBy: -16)..<first].firstIndex(where: \.isWhitespace) ?? first
        }
        let line = (start > text.startIndex ? "… " : "") + text[start...].prefix(200).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        var shown = AttributedString(line)
        shown.foregroundColor = words.isEmpty ? Ink.ink : Ink.muted
        for place in places(in: line) { if let place = Range(place, in: shown) { shown[place].foregroundColor = Ink.ink } }
        return shown
    }

    /// Where it went and when, for somebody who cannot see it.
    static func spoken(_ row: Dictation) -> String {
        [row.app, row.date.formatted(.relative(presentation: .named)), row.isScribe ? "Scribe" : ""].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    static func ago(_ date: Date, now: Date = .now) -> String {
        let minutes = Int(now.timeIntervalSince(date) / 60), day = 24 * 60
        return switch minutes {
        case ..<1: "now"
        case ..<60: "\(minutes)m"
        case ..<day: "\(minutes / 60)h"
        case ..<(6 * day): date.formatted(.dateTime.weekday())
        case ..<(300 * day): date.formatted(.dateTime.month().day())
        default: date.formatted(.dateTime.month().year())
        }
    }
}

/// The place of a row that is deleted and can still come back.
struct Gone: View {
    let undo: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "trash").font(.system(size: 13, weight: .medium)).frame(width: 20).accessibilityHidden(true)
            Text("Deleted")
            Spacer()
            KeyButton("Undo", "⌘Z", act: undo)
        }
        .foregroundStyle(Ink.muted).padding(.horizontal, 12).frame(height: RowView.height)
    }
}

/// Up to twelve lines at once. The last one fades when there are more.
private struct WholeText: View {
    @Bindable var panel: PanelModel
    let row: Dictation
    @FocusState private var isWriting: Bool
    @State private var position = ScrollPosition()
    @State private var above = 0.0
    @State private var below = 0.0
    private static let most = 250.0

    var body: some View {
        // What is being corrected is measured here too, so that the field is as high as its text.
        ScrollView { Text(panel.correction ?? row.text).lineSpacing(3).frame(maxWidth: .infinity, alignment: .leading) }
            .scrollIndicators(.never).scrollBounceBehavior(.basedOnSize)
            .scrollPosition($position)
            .onScrollGeometryChange(for: [Double].self) { [$0.visibleRect.minY, $0.contentSize.height - $0.visibleRect.maxY] } action: { (above, below) = ($1[0], $1[1]) }
            .onChange(of: panel.pages) { position.scrollTo(y: max(0, above + Double($1 - $0) * (Self.most - 42))) }
            .mask { LinearGradient(stops: [.init(color: .black, location: below > 1 ? 0.8 : 1), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom) }
            .opacity(panel.correction == nil ? 1 : 0)
            .overlay {
                if let text = Binding($panel.correction) {
                    TextEditor(text: text).lineSpacing(3).scrollContentBackground(.hidden).scrollIndicators(.never).tint(Ink.ink)
                        // The editor of macOS begins its lines five points further in.
                        .padding(.horizontal, -5)
                        .focused($isWriting).onAppear { isWriting = true }
                        .accessibilityLabel("The text to correct")
                }
            }
            .frame(maxHeight: Self.most).fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 11)
    }
}

/// What is left of the panel for a moment when a text was copied.
struct Receipt: View {
    let text: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "checkmark").font(.system(size: 13, weight: .semibold)).frame(width: 20)
            Text(RowView.line(of: text, finding: "")).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            Text("Copied").foregroundStyle(Ink.muted)
        }
        .font(Ink.text).foregroundStyle(Ink.ink)
        .padding(.horizontal, 12).frame(height: RowView.height)
        .background(Ink.ground, in: .rect(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Ink.hairline))
    }
}

/// Grey, so that a list of them stays quiet. The chosen one has its colours.
private struct AppIcon: View {
    let bundle: String, isGrey: Bool
    private static var known: [String: NSImage] = [:]

    var body: some View {
        if let icon = Self.icon(of: bundle) {
            Canvas { canvas, size in
                if isGrey { canvas.addFilter(.grayscale(1)) }
                canvas.draw(Image(nsImage: icon), in: CGRect(origin: .zero, size: size))
            }
            .frame(width: 20, height: 20)
        } else {
            Image(systemName: "app.dashed").font(.system(size: 16)).foregroundStyle(Ink.muted).frame(width: 20)
        }
    }

    /// Nil for an app that is not on this Mac.
    private static func icon(of bundle: String) -> NSImage? {
        if known[bundle] == nil, let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) {
            known[bundle] = NSWorkspace.shared.icon(forFile: app.path)
        }
        return known[bundle]
    }
}
