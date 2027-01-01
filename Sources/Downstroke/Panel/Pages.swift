import Foundation
import Observation
import SwiftUI

/// The pages that Scribe follows, as plain text that somebody can read and change.
@MainActor @Observable
final class Pages {
    struct Page {
        let icon: String, name: String, title: String, file: String
        var hint = "Say it in a few words, and paste two or three you wrote yourself"
    }

    static let all = [
        Page(icon: "bubble.left", name: "Chats", title: "How you write in chats", file: "style/chat.md"),
        Page(icon: "envelope", name: "Emails", title: "How you write emails", file: "style/mail.md"),
        Page(icon: "terminal", name: "Prompts for AI tools", title: "How you write to AI tools", file: "style/prompt.md"),
        Page(icon: "doc.text", name: "Everything else", title: "How you write elsewhere", file: "style/other.md"),
        Page(icon: "person.text.rectangle", name: "Facts about you", title: "Facts about you", file: "about me.txt",
             hint: "Your name, your people and your projects, one on each line"),
    ]
    /// So many letters go along with an order.
    static let longest = 5_000

    /// The one that is open, by its number.
    private(set) var number: Int?
    /// What stands on it now.
    var text = ""
    /// What stood in the file when it was opened. Nil when that could not be read, and then nobody may write over it.
    private var before: String?
    @ObservationIgnored var onTrouble: (String) -> Void = { _ in }
    private let folder: URL, clearDive: URL

    init(folder: URL, clearDive: URL) { (self.folder, self.clearDive) = (folder, clearDive) }

    var page: Page? { number.map { Self.all[$0] } }
    var canWrite: Bool { before != nil }

    /// Without a page with facts of our own, Scribe reads the one of Clear Dive.
    var file: URL? {
        guard let page else { return nil }
        return [folder, clearDive].map { $0.appending(path: page.file) }.first { FileManager.default.fileExists(atPath: $0.path) } ?? folder.appending(path: page.file)
    }

    /// Where it goes, so that somebody can trust it.
    var note: String {
        file?.path.hasPrefix(clearDive.path) == true
            ? "Shared with Clear Dive. Goes to Claude when you ask it or Scribe"
            : "Stays on this Mac until you ask Scribe, then goes to Claude"
    }

    func open(_ number: Int) {
        self.number = number
        guard let file else { return }
        before = FileManager.default.fileExists(atPath: file.path) ? try? String(contentsOf: file, encoding: .utf8) : ""
        text = before ?? ""
        if before == nil { onTrouble("This page cannot be read") }
    }

    /// Whoever leaves a page keeps what they have written. False when the disk does not take it, and then the page stays open.
    func close() -> Bool {
        if let page, let file, let before, text != before {
            do {
                try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                // Another app has changed it meanwhile, such as Clear Dive. What it wrote stays beside it.
                if let now = try? String(contentsOf: file, encoding: .utf8), now != before {
                    let other = file.deletingPathExtension().appendingPathExtension("other.\(file.pathExtension)")
                    try now.write(to: other, atomically: true, encoding: .utf8)
                    onTrouble("Another app changed it too. That is in “\(other.lastPathComponent)”")
                }
                try text.write(to: file, atomically: true, encoding: .utf8)
            } catch {
                onTrouble("“\(page.name)” was not saved: \(error.reason)")
                return false
            }
        }
        number = nil
        return true
    }
}

/// A page to read and change, and above it where it goes.
struct PageView: View {
    @Bindable var pages: Pages
    @FocusState private var isWriting: Bool
    @State private var cursor: TextSelection?

    var body: some View {
        if let page = pages.page {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: page.icon).font(.system(size: 14, weight: .medium)).frame(width: 20).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(pages.note)
                        if pages.text.count > Pages.longest {
                            Text("Scribe reads the first \(Pages.longest.formatted()) letters, and this page has \(pages.text.count.formatted())").foregroundStyle(Ink.ink)
                        }
                    }
                    .font(Ink.words)
                }
                .foregroundStyle(Ink.muted).padding(.horizontal, 20).padding(.top, 14).padding(.bottom, 18)
                TextEditor(text: $pages.text, selection: $cursor)
                    .accessibilityLabel(page.title)
                    .lineSpacing(3).scrollContentBackground(.hidden).scrollIndicators(.never).tint(Ink.ink)
                    // The editor of macOS begins its lines five points further in.
                    .overlay(alignment: .topLeading) {
                        if pages.text.isEmpty, pages.canWrite { Text(page.hint).foregroundStyle(Ink.muted).padding(.leading, 5).allowsHitTesting(false) }
                    }
                    .padding(.leading, 47).padding(.trailing, 15)
                    .focused($isWriting).disabled(!pages.canWrite)
                    // Put at the beginning in the same moment, the cursor would not come into it at all.
                    .onAppear { Task { (cursor, isWriting) = (TextSelection(insertionPoint: pages.text.startIndex), true) } }
            }
        }
    }
}
