import AppKit
import SwiftUI

/// The colours and the type. There is no accent: what matters is light on black.
enum Ink {
    static let ground = Color.black
    static let ink = color(0xECE8DF), muted = color(0x8E8A80)
    /// The edge of what lies on a dark window.
    static let hairline = color(0x3A3934)

    static let words = font("Geist", 13), number = font("Geist Mono", 12)

    private static func font(_ family: String, _ size: CGFloat) -> Font {
        let wanted = NSFontDescriptor(fontAttributes: [.family: family, .traits: [NSFontDescriptor.TraitKey.weight: NSFont.Weight.medium]])
        return Font((NSFont(descriptor: wanted, size: size) ?? .systemFont(ofSize: size, weight: .medium)) as CTFont)
    }

    private static func color(_ hex: Int) -> Color {
        Color(red: Double(hex >> 16) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}
