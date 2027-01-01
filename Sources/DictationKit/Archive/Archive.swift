import AVFoundation

/// Everything that was dictated, on this Mac, until the person deletes it. The texts are one file a month with
/// one dictation on each line, the sound is one file each.
public actor Archive {
    public static let standardFolder = URL.applicationSupportDirectory.appending(path: "openwhisper")

    let folder: URL
    /// Nil until the texts are first asked for. A new dictation does not have to wait for the old ones.
    var entries: [Entry]?
    private var inOrder = true
    /// Sound is written and removed here, one thing after the other, so a deleted one cannot come back.
    private let sounds = DispatchQueue(label: "openwhisper.archive.sounds", qos: .utility)

    struct Entry {
        var dictation: Dictation
        /// The text without case and accents, as bytes, so that searching is quick.
        var folded: [UInt8]

        init(_ dictation: Dictation) {
            self.dictation = dictation
            folded = Archive.fold(dictation.text)
        }
    }

    public init(folder: URL = Archive.standardFolder) {
        self.folder = folder
        if FileManager.default.fileExists(atPath: folder.path) {
            try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
        }
    }

    /// Saves one dictation. The text is on the disk when this returns, the sound (one channel, 16 kHz) follows.
    public func keep(_ dictation: Dictation, sound: [Float]) async throws {
        try add(dictation)
        guard !sound.isEmpty else { return }
        let file = try directory("sounds/\(Self.month(dictation.date))").appending(path: "\(dictation.id.uuidString).caf")
        sounds.async {
            do { try Self.write(sound, to: file) } catch { NSLog("The sound of a dictation was not saved: %@", "\(error)") }
        }
    }

    /// Waits until all sound is on the disk, for use before the app quits.
    public func finish() {
        sounds.sync {}
    }

    /// The person has corrected a text by hand. One that is gone stays gone.
    public func change(_ id: UUID, text: String) throws {
        guard var dictation = loaded().first(where: { $0.dictation.id == id })?.dictation else { return }
        dictation.text = text
        try add(dictation)
    }

    /// The newest first.
    public func recent(_ count: Int) -> [Dictation] {
        loaded().suffix(max(count, 0)).reversed().map(\.dictation)
    }

    /// Those that have every one of these words, or part of a word, in their text. The newest first.
    public func search(_ words: String, limit: Int) -> [Dictation] {
        let wanted = Self.words(in: words).map(Self.fold)
        var found: [Dictation] = []
        for entry in loaded().reversed() {
            if found.count >= limit { break }
            let has = wanted.allSatisfy { word in
                entry.folded.withUnsafeBytes { text in
                    word.withUnsafeBytes { memmem(text.baseAddress, text.count, $0.baseAddress, $0.count) != nil }
                }
            }
            if has { found.append(entry.dictation) }
        }
        return found
    }

    /// The words of a search, without the signs around them: whoever says "invoice" gets "Invoice." written.
    public static func words(in search: String) -> [String] {
        search.split(whereSeparator: \.isWhitespace).map { $0.trimmingCharacters(in: .punctuationCharacters) }.filter { !$0.isEmpty }
    }

    /// Where the sound of a dictation is, if there is one.
    public func sound(of id: UUID) -> URL? {
        guard let date = loaded().first(where: { $0.dictation.id == id })?.dictation.date else { return nil }
        sounds.sync {}
        return soundFiles(id, date).first { FileManager.default.fileExists(atPath: $0.path) }
    }

    public func delete(_ id: UUID) throws {
        guard let date = loaded().first(where: { $0.dictation.id == id })?.dictation.date else { return }
        try (deleted() + [id]).map(\.uuidString).joined(separator: "\n").write(to: deletedFile, atomically: true, encoding: .utf8)
        let file = textFile(date)
        let kept = try Data(contentsOf: file).split(separator: UInt8(ascii: "\n")).compactMap { line -> Data? in
            // Written anew, a line loses what is not kept any more, such as the title of the window.
            if let other = try? JSONDecoder().decode(Dictation.self, from: line) { return other.id == id ? nil : try? JSONEncoder().encode(other) }
            // A torn line of this dictation still holds some of its words.
            return String(decoding: line, as: UTF8.self).contains(id.uuidString) ? nil : line
        }
        // Atomic: written next to the file and then put in its place.
        try Data(kept.flatMap { $0 + [UInt8(ascii: "\n")] }).write(to: file, options: .atomic)
        entries?.removeAll { $0.dictation.id == id }
        try sounds.sync {
            for sound in soundFiles(id, date) where FileManager.default.fileExists(atPath: sound.path) {
                try FileManager.default.removeItem(at: sound)
            }
        }
    }

    /// The ids of the texts that were deleted one by one. They do not come back with a history from elsewhere.
    func deleted() throws -> [UUID] {
        guard FileManager.default.fileExists(atPath: deletedFile.path) else { return [] }
        return try String(contentsOf: deletedFile, encoding: .utf8).split(separator: "\n").compactMap { UUID(uuidString: String($0)) }
    }

    private var deletedFile: URL { folder.appending(path: "deleted.txt") }

    /// Removes every text and sound. What else lies in the folder stays.
    public func deleteAll() throws {
        try sounds.sync {
            for name in ["texts", "sounds", "drafts"] {
                let url = folder.appending(path: name)
                if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
            }
        }
        entries = []
    }

    /// Appends one line. What is already in the file is never written again, so a crash cannot damage it.
    func add(_ dictation: Dictation) throws {
        _ = try directory("texts")
        let file = open(textFile(dictation.date).path, O_RDWR | O_APPEND | O_CREAT, 0o600)
        guard file >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        let handle = FileHandle(fileDescriptor: file, closeOnDealloc: true)
        var line = try JSONEncoder().encode(dictation) + [UInt8(ascii: "\n")]
        // A line that was cut off must not take the new one with it.
        let end = try handle.seekToEnd()
        if end > 0 {
            try handle.seek(toOffset: end - 1)
            if try handle.read(upToCount: 1) != Data("\n".utf8) { line = Data("\n".utf8) + line }
        }
        try handle.write(contentsOf: line)
        try handle.synchronize()

        guard entries != nil else { return }
        if let i = entries!.lastIndex(where: { $0.dictation.id == dictation.id }) {
            entries![i] = Entry(dictation)
        } else {
            if let last = entries!.last, last.dictation.date > dictation.date { inOrder = false }
            entries!.append(Entry(dictation))
        }
    }

    /// All of them, the oldest first.
    func loaded() -> [Entry] {
        if entries == nil {
            var byID: [UUID: Dictation] = [:]
            let texts = folder.appending(path: "texts")
            let names = (try? FileManager.default.contentsOfDirectory(atPath: texts.path)) ?? []
            let decoder = JSONDecoder()
            for name in names.sorted() where name.hasSuffix(".jsonl") {
                guard let data = try? Data(contentsOf: texts.appending(path: name)) else { continue }
                // A later line with the same id is the newer one. A line that cannot be read is passed over.
                for line in data.split(separator: UInt8(ascii: "\n")) {
                    if let dictation = try? decoder.decode(Dictation.self, from: line) { byID[dictation.id] = dictation }
                }
            }
            entries = byID.values.map(Entry.init)
            inOrder = false
        }
        if !inOrder {
            entries!.sort { $0.dictation.date < $1.dictation.date }
            inOrder = true
        }
        return entries!
    }

    /// A folder inside the archive, which only this user can open.
    func directory(_ path: String) throws -> URL {
        let files = FileManager.default, url = folder.appending(path: path)
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        try files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
        try files.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// By the time in London, so that a dictation stays in its file when the Mac moves to another time zone.
    static func month(_ date: Date) -> String {
        date.formatted(.iso8601.year().month())
    }

    private func textFile(_ date: Date) -> URL {
        folder.appending(path: "texts/\(Self.month(date)).jsonl")
    }

    private func soundFiles(_ id: UUID, _ date: Date) -> [URL] {
        // opus: sound that was brought along from elsewhere.
        ["caf", "opus"].map { folder.appending(path: "sounds/\(Self.month(date))/\(id.uuidString).\($0)") }
    }

    private static func fold(_ text: String) -> [UInt8] {
        Array(text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).utf8)
    }

    /// AAC at 32 kbit/s, under another name until it is whole. In a CAF file, which has no empty room in front as m4a has.
    private static func write(_ sound: [Float], to url: URL) throws {
        let part = url.deletingPathExtension().appendingPathExtension("part.caf")
        let file = try AVAudioFile(forWriting: part, settings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: VoiceMeter.sampleRate,
            AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 32_000,
        ])
        guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(sound.count)),
              let channel = buffer.floatChannelData?[0] else { throw CocoaError(.fileWriteUnknown) }
        sound.withUnsafeBufferPointer { channel.update(from: $0.baseAddress!, count: $0.count) }
        buffer.frameLength = buffer.frameCapacity
        try file.write(from: buffer)
        file.close()
        _ = try FileManager.default.replaceItemAt(url, withItemAt: part)
    }
}
