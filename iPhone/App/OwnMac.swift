import Foundation
import IrohLib

extension MacEars {
    /// The Mac of this person, when `install.sh` has put the keys of both where the names are.
    static func own() -> MacEars? {
        func line(_ file: String) -> String? {
            let place = Bundle.main.builtInPlugInsURL?.appending(path: "DownstrokeKeyboard.appex/\(file).txt")
            return place.flatMap { try? String(contentsOf: $0, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines) }
        }
        guard let key = line("phone-key").flatMap({ Data(base64Encoded: $0) }), let mac = line("mac").flatMap({ try? EndpointId.fromString(s: $0) }) else { return nil }
        return MacEars(.init(secretKey: key), mac: EndpointAddr(id: mac, relayUrl: nil, addresses: []))
    }
}
