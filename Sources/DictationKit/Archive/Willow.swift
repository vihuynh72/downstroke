import CryptoKit
import Foundation

extension Archive {
    /// Takes over the history of Willow Voice from its folder, which is only read. Every dictation with a text comes along,
    /// with the text as it was corrected, and its sound. What is here already is not added again.
    /// Returns how many were added. `progress` hears how many of the files have been looked at.
    @discardableResult
    public func bringAlong(from willow: URL, progress: @Sendable (_ done: Int, _ total: Int) -> Void = { _, _ in }) async throws -> Int {
        let files = FileManager.default
        let transcripts = try files.contentsOfDirectory(at: willow.appending(path: "Transcripts"), includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }
        var here = Set(loaded().map(\.dictation.id))
        var added = 0
        for (done, file) in transcripts.enumerated() {
            defer { progress(done + 1, transcripts.count) }
            // A dictation that is made while this runs must not wait for all of it.
            await Task.yield()
            guard let data = try? Data(contentsOf: file), let old = try? JSONDecoder().decode(Willow.self, from: data),
                  old.status != "cancelled" else { continue }
            let text = old.afterEdit.flatMap { $0.isEmpty ? nil : $0 } ?? old.text ?? ""
            guard !text.isEmpty else { continue }
            let name = file.deletingPathExtension().lastPathComponent
            let id = UUID(uuidString: old.id ?? name) ?? Self.id(for: name)
            let date = old.date.map(Date.init(timeIntervalSinceReferenceDate:))
                ?? (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .now

            // The sound first: if this stops in between, the next run finds the text missing and does both.
            let named = old.audioURL.flatMap(URL.init(string:)).flatMap { $0.isFileURL ? $0 : nil }
            let places = [named, named.map { willow.appending(path: "Recordings/\($0.lastPathComponent)") },
                          willow.appending(path: "Recordings/\(name).opus")]
            if let sound = places.compactMap({ $0 }).first(where: { files.fileExists(atPath: $0.path) }) {
                let copy = try directory("sounds/\(Self.month(date))").appending(path: "\(id.uuidString).opus")
                if !files.fileExists(atPath: copy.path) { try? files.copyItem(at: sound, to: copy) }
            }
            guard here.insert(id).inserted else { continue }
            try add(Dictation(id: id, date: date, seconds: old.recordingDuration ?? 0, heard: old.text ?? text, text: text,
                              app: old.appContext?.application?.name ?? "", bundle: old.appContext?.application?.bundle_id ?? "",
                              window: old.appContext?.window?.title ?? ""))
            added += 1
        }
        return added
    }

    /// For a name that is no UUID: one that is the same at every run.
    private static func id(for name: String) -> UUID {
        SHA256.hash(data: Data(name.utf8)).withUnsafeBytes { UUID(uuid: $0.loadUnaligned(as: uuid_t.self)) }
    }
}

/// One file in Willow's `Transcripts`. Everything may be missing.
private struct Willow: Decodable {
    struct Context: Decodable {
        struct Application: Decodable { var name, bundle_id: String? }
        struct Window: Decodable { var title: String? }
        var application: Application?
        var window: Window?
    }
    var id, text, audioURL, status, afterEdit: String?
    var recordingDuration, date: Double?
    var appContext: Context?
}
