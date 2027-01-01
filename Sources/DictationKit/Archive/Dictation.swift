import Foundation

/// One thing that was dictated.
public struct Dictation: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID, date: Date, seconds: Double
    /// As the speech model wrote it.
    public var heard: String
    /// As it was written at the cursor, or what Scribe wrote.
    public var text: String
    /// Where it was written.
    public var app: String, bundle: String, window: String
    public var isScribe: Bool

    public init(id: UUID = UUID(), date: Date = .now, seconds: Double, heard: String, text: String,
                app: String = "", bundle: String = "", window: String = "", isScribe: Bool = false) {
        (self.id, self.date, self.seconds, self.heard, self.text) = (id, date, seconds, heard, text)
        (self.app, self.bundle, self.window, self.isScribe) = (app, bundle, window, isScribe)
    }
}
