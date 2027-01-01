import AppKit
import DictationKit
import Testing

/// The bar has room for one line, and what is longer loses its end, which is where it says what to do.
@Suite struct LinesTests {
    private static let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    /// Every line for the bar that stands in the code, and whether it is a button. What macOS or Claude Code says can have any length.
    private static func lines() throws -> [(text: String, isButton: Bool)] {
        let files = FileManager.default.enumerator(at: root.appending(path: "Sources"), includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? []
        let line = #/(tell|mention|ask|notice|failed|missing|limit|HearingError)\(\s*(?:[\w.]+ \? [\w.]+ : )?"((?:\\.|[^"\\])+)"/#
        var lines: [(text: String, isButton: Bool)] = []
        for file in files where file.pathExtension == "swift" {
            for found in try String(contentsOf: file, encoding: .utf8).matches(of: line) where !found.2.contains(#/localizedDescription|said\)/#) {
                lines.append((String(found.2).replacing(#/\\\(.*\)/#, with: "100"), found.1 == "ask"))
            }
        }
        return lines
    }

    @Test func everyLineFitsIntoTheBar() throws {
        let fonts = try #require(CTFontManagerCreateFontDescriptorsFromURL(Self.root.appending(path: "Fonts/Geist.ttf") as CFURL) as? [CTFontDescriptor])
        // The file holds all weights, and the bar is set in medium.
        let medium = CTFontDescriptorCreateCopyWithAttributes(fonts[0], [kCTFontVariationAttribute: [0x7767_6874: 500]] as CFDictionary)
        let font = CTFontCreateWithFontDescriptor(medium, 13, nil), lines = try Self.lines()
        #expect(lines.count > 20)
        let desk: [DeskError] = [.elsewhere, .late, .password, .noField, .notTaken(by: "Microsoft Word"), .notAllowed(in: "Microsoft Word"), .lastNotFound, .stillSelected]
        for (text, isButton) in lines + desk.map({ ($0.localizedDescription, false) }) {
            let width = NSAttributedString(string: text, attributes: [.font: font]).size().width
            // Of 480 points the edges, the sign and its gap take 54, and the arrow of a button 26 more.
            #expect(width <= (isButton ? 400 : 426), "\(text)")
        }
    }
}
