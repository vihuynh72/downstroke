import Foundation

extension Archive {
    /// Puts every text and sound into the Trash, in one folder with a telling name, and begins anew. What else lies in the archive
    /// stays. When the Trash does not take it, nothing has changed.
    public func throwAway(_ trash: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }) throws {
        // A sound that is still on its way would come back alone.
        finish()
        // In some languages the usual way to write a date has slashes in it.
        let day = Date.now.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day())
        let files = FileManager.default, all = try directory("Dictations until \(day)")
        func move(_ from: URL, _ to: URL) throws {
            for name in ["texts", "sounds"] where files.fileExists(atPath: from.appending(path: name).path) {
                try files.moveItem(at: from.appending(path: name), to: to.appending(path: name))
            }
        }
        do {
            try move(folder, all)
            try trash(all)
        } catch {
            try move(all, folder)
            // It is empty now. If it were not, this would do nothing.
            rmdir(all.path)
            throw error
        }
        entries = []
    }
}
