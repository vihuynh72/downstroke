import DictationKit
import SwiftUI

/// The app that a text went to, the text in one line, and how long ago.
struct RowView: View {
    let panel: PanelModel, row: Dictation
    static let height = 40.0

    var body: some View {
        let isChosen = panel.chosen == row.id
        HStack(spacing: 12) {
            AppIcon(bundle: row.bundle, isGrey: !isChosen)
            Text(Self.line(of: row.text, finding: panel.words)).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 8) {
                if row.isScribe { Image(systemName: "pencil").font(.system(size: 12, weight: .medium)) }
                Text(Self.ago(row.date)).font(Ink.number)
            }
            .foregroundStyle(Ink.muted)
        }
        .padding(.horizontal, 12).frame(height: Self.height)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(row.text)
        .accessibilityValue("\(row.app), \(row.date.formatted(.relative(presentation: .named)))\(row.isScribe ? ", Scribe" : "")")
        .accessibilityAddTraits(isChosen ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { panel.copy(row) }
        .background(isChosen ? Ink.raised : .clear, in: .rect(cornerRadius: PanelView.corner - PanelView.inset))
        .contentShape(.rect)
        .onTapGesture { panel.copy(row) }
        .onHover { if $0 { panel.point(at: row) } }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { panel.places[row.id] = $0 }
    }

    /// A long text is one line too. When something is looked for, the line begins shortly before it, and what was found stands out.
    static func line(of text: String, finding words: String) -> AttributedString {
        let words = words.split(whereSeparator: \.isWhitespace)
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
