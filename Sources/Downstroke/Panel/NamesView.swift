import SwiftUI

/// The names, with what they were mistaken for in quiet words behind them.
struct NamesView: View {
    let names: Names

    var body: some View {
        if names.rows.isEmpty {
            Text(names.typed.isEmpty ? "Type a name that is written wrong, such as your own" : "A name has one to four words, and no signs").foregroundStyle(Ink.muted)
        } else {
            RowList(choice: names.choice) { ForEach(names.rows) { NameRow(names: names, row: $0) } }
        }
    }
}

private struct NameRow: View {
    let names: Names, row: Names.Name

    var body: some View {
        if names.bin.id == row.id { Gone(undo: names.undo) } else {
            let isChosen = names.choice.id == row.id, isOpen = names.opened == row.id
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "plus").font(.system(size: 13, weight: .medium)).foregroundStyle(isChosen ? Ink.ink : Ink.muted)
                    .opacity(row.isNew ? 1 : 0).frame(width: 20, height: RowView.height)
                Text("\(row.isNew ? "Add “\(row.name)”" : row.name)\(Text("   \(row.misheard)\(isOpen && !row.once.isEmpty ? "\nHeard once, does not count yet: \(row.once)" : "")").foregroundStyle(Ink.muted))")
                    .lineSpacing(3).lineLimit(isOpen ? nil : 1).padding(.vertical, 11).frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.leading, 12).padding(.trailing, 36)
            .accessibilityElement(children: .ignore).accessibilityLabel(row.spoken)
            .accessibilityAddTraits(isChosen ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { names.press(row) }
            .accessibilityActions { if !row.isNew { Button("Delete") { names.delete(row) } } }
            .overlay(alignment: .topTrailing) {
                if isChosen, !row.isNew {
                    Button { names.delete(row) } label: {
                        Image(systemName: "trash").font(.system(size: 13, weight: .medium)).foregroundStyle(Ink.muted)
                            .frame(width: 36, height: RowView.height).contentShape(.rect)
                    }
                    .buttonStyle(.plain).accessibilityHidden(true)
                }
            }
            .background(isChosen ? Ink.raised : .clear, in: .rect(cornerRadius: PanelView.corner - PanelView.inset))
            .contentShape(.rect)
            .onTapGesture { names.press(row) }
            .onHover { if $0 { names.point(at: row) } }
        }
    }
}
