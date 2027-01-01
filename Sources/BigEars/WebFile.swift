import CryptoKit
import DictationKit
import Foundation

/// A large file on the web that never changes.
struct WebFile {
    let url: URL
    let bytes: Int
    let sha256: String

    /// How many bytes are fetched at a time. A connection that breaks loses no more than these.
    var piece = 32_000_000
    /// How long it waits before it asks again when something went wrong.
    var pause = Duration.seconds(1)

    func place(in folder: URL) -> URL { folder.appending(path: url.lastPathComponent) }

    /// Only a file that is complete and right ever gets its name, so its size is enough to know it.
    func isThere(in folder: URL) -> Bool { size(of: place(in: folder)) == bytes }

    /// Looks at every byte, which takes a second for a big file.
    func isRight(at place: URL) -> Bool {
        guard let data = try? Data(contentsOf: place, options: .alwaysMapped) else { return false }
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() == sha256
    }

    private func size(of place: URL) -> Int { (try? FileManager.default.attributesOfItem(atPath: place.path)[.size] as? Int) ?? 0 }

    /// Brings the files that are missing into the folder. It goes on where it stopped the last time, and `progress` goes from 0 to 1.
    static func fetch(_ files: [WebFile], into folder: URL, from web: URLSession = .shared, progress: (Double) -> Void) async throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var before = 0
        let all = Double(files.map(\.bytes).reduce(0, +))
        for file in files {
            if !file.isThere(in: folder) { try await file.fetch(into: folder, from: web) { progress(Double(before + $0) / all) } }
            before += file.bytes
        }
        progress(1)
    }

    private func fetch(into folder: URL, from web: URLSession, progress: (Int) -> Void) async throws {
        let files = FileManager.default, part = folder.appending(path: url.lastPathComponent + ".part")
        // What was there from the last time can be broken. Then it starts over, once.
        for _ in 0..<2 {
            if !files.fileExists(atPath: part.path) { files.createFile(atPath: part.path, contents: nil) }
            let handle = try FileHandle(forWritingTo: part)
            defer { try? handle.close() }
            var have = Int(try handle.seekToEnd())
            while have < bytes {
                progress(have)
                let data = try await fetch(have..<min(have + piece, bytes), from: web)
                try handle.write(contentsOf: data)
                have += data.count
            }
            if isRight(at: part) {
                try? files.removeItem(at: place(in: folder))
                return try files.moveItem(at: part, to: place(in: folder))
            }
            try files.removeItem(at: part)
        }
        throw HearingError("it arrives broken")
    }

    private func fetch(_ range: Range<Int>, from web: URLSession) async throws -> Data {
        var request = URLRequest(url: url), tries = 0
        request.setValue("bytes=\(range.lowerBound)-\(range.upperBound - 1)", forHTTPHeaderField: "Range")
        while true {
            do {
                let (data, answer) = try await web.data(for: request)
                let status = (answer as? HTTPURLResponse)?.statusCode ?? 0
                guard status == 206, data.count == range.count else { throw HearingError("the server answers \(status)") }
                return data
            } catch {
                tries += 1
                guard tries < 4 else { throw error }
                try await Task.sleep(for: pause * tries)
            }
        }
    }
}
