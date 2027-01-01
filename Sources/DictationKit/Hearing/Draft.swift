import Foundation

/// A dictation on the disk while it is being said, so that it is not lost when the app ends in the middle.
final class Draft: Equatable, @unchecked Sendable {
    /// When somebody began to talk. It is the name of the file too, in milliseconds since 1970.
    let start: Date
    /// Samples at 16 kHz and nothing else. So it can be read up to the last one, whenever the app has ended.
    private let file: URL
    /// The file stays locked as long as this is open, and the lock ends with the app. So nobody takes it for one that was left behind.
    private var handle: FileHandle?
    private var waiting: [Float] = []
    private var isOver = false
    // Everything that changes is touched only on this queue. A slow disk does not hold up whoever talks.
    private let queue = DispatchQueue(label: "openwhisper.draft", qos: .userInitiated)

    private init(_ start: Date, _ file: URL, _ handle: FileHandle? = nil) { (self.start, self.file, self.handle) = (start, file, handle) }

    /// The file is made with the first second of sound.
    convenience init(in folder: URL) {
        let start = Date.now
        self.init(start, folder.appending(path: "\(Int(start.timeIntervalSince1970 * 1000)).pcm"))
    }

    // Somebody else can still hold the handle for a while, and with it the lock.
    deinit { try? handle?.close() }

    static func == (one: Draft, other: Draft) -> Bool { one === other }

    /// Takes the next samples. They are written about once a second.
    func add(_ samples: [Float]) {
        queue.async { [self] in
            waiting += samples
            if waiting.count >= VoiceMeter.sampleRate { write() }
        }
    }

    /// Writes what is still waiting.
    func flush() { queue.async { self.write() } }

    /// Removes it from the disk.
    func discard() {
        queue.async { [self] in
            isOver = true
            try? FileManager.default.removeItem(at: file)
        }
    }

    private func write() {
        defer { waiting = [] }
        guard !isOver, !waiting.isEmpty else { return }
        do {
            if handle == nil {
                try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true,
                                                        attributes: [.posixPermissions: 0o700])
                handle = try Self.open(file, O_WRONLY | O_CREAT)
            }
            try handle?.write(contentsOf: waiting.withUnsafeBytes { Data($0) })
            // So it is there also when the Mac loses its power.
            try handle?.synchronize()
        } catch {
            // The disk is full or the folder cannot be written. The dictation goes on without it. Half a sample would spoil all after it.
            isOver = true
        }
    }

    private static func open(_ file: URL, _ how: Int32) throws -> FileHandle {
        let number = Darwin.open(file.path, how | O_EXLOCK | O_NONBLOCK, 0o600)
        guard number >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        return FileHandle(fileDescriptor: number, closeOnDealloc: true)
    }

    /// Those that were left behind when the app ended, with their sound, the oldest first. `isNew` is false for one that has been
    /// taken before and is here again: perhaps the app ended over it.
    static func leftBehind(in folder: URL) -> [(draft: Draft, sound: [Float], isNew: Bool)] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files.sorted { $0.lastPathComponent < $1.lastPathComponent }.compactMap { file in
            let name = file.deletingPathExtension(), taken = name.appendingPathExtension("taken"), isNew = file.pathExtension == "pcm"
            guard let time = Double(name.lastPathComponent), let handle = try? open(file, O_RDONLY), let data = try? handle.readToEnd() ?? Data(),
                  !isNew || (try? FileManager.default.moveItem(at: file, to: taken)) != nil else { return nil }
            return (Draft(Date(timeIntervalSince1970: time / 1000), taken, handle), data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }, isNew)
        }
    }
}
