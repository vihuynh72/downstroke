import SwiftUI

/// The lines of a page, in the same columns as the texts.
struct SettingsView: View {
    let settings: Settings

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(Array(settings.lines.enumerated()), id: \.offset) { i, line in
                        LineView(line: line, isChosen: settings.chosen == i).onHover { if $0 { settings.chosen = i } }
                    }
                }
            }
            .contentMargins(PanelView.inset, for: .scrollContent).scrollIndicators(.never).scrollBounceBehavior(.basedOnSize)
            .onChange(of: settings.steps) { scroll.scrollTo(settings.chosen) }
        }
    }
}

/// An icon, what it is, and what it is set to.
struct LineView: View {
    let line: Settings.Line
    var isChosen = false

    var body: some View {
        Button(action: line.act) {
            HStack(spacing: 12) {
                Image(systemName: line.icon.isEmpty ? "circle" : line.icon).font(.system(size: 14, weight: .medium))
                    .foregroundStyle(isChosen || line.icon == "checkmark" ? Ink.ink : Ink.muted).opacity(line.icon.isEmpty ? 0 : 1).frame(width: 20)
                Text(line.name).lineLimit(1)
                Spacer(minLength: 0)
                Text(line.value).lineLimit(1).truncationMode(.middle).monospacedDigit().foregroundStyle(Ink.muted)
                switch line.end {
                case .none: EmptyView()
                case .page: Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(isChosen ? Ink.ink : Ink.muted)
                case .isOn(let isOn): Switch(isOn: isOn)
                }
            }
            .font(Ink.text)
            .padding(.horizontal, 12).frame(height: RowView.height)
            .background(isChosen ? Ink.raised : .clear, in: .rect(cornerRadius: PanelView.corner - PanelView.inset))
            .contentShape(.rect)
        }
        .buttonStyle(.plain).focusable(false)
        .accessibilityLabel(line.name).accessibilityValue(line.spoken)
    }
}

private struct Switch: View {
    let isOn: Bool

    var body: some View {
        RoundedRectangle(cornerRadius: 5).fill(isOn ? Ink.ink : Ink.hairline).frame(width: 28, height: 16)
            .overlay(alignment: isOn ? .trailing : .leading) {
                RoundedRectangle(cornerRadius: 3).fill(isOn ? Ink.ground : Ink.muted).frame(width: 12, height: 12).padding(2)
            }
    }
}
