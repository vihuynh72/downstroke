import Foundation
import notify
import Security

/// What the keyboard and the app tell each other. Only the app may go on recording while another one is in front, and only the keyboard can
/// write. With a free Apple account they have no folder in common, but one place in the keychain, and a notification of the system says
/// that something new lies there.
enum Line {
    /// What the keyboard wants.
    struct Ask: Codable, Equatable {
        enum What: String, Codable { case begin, done, cancel }
        var id: UUID
        var what: What
        /// Words to expect, and what was said before a pause.
        var names: [String] = []
        var before = ""
        var at = Date.now
    }

    /// How far the app is with what somebody says.
    struct Said: Codable, Equatable {
        enum Phase: String, Codable {
            case listening, working, done
            /// Nobody listens any more, and the words wait for somebody to go on, or to say that they are done.
            case kept
        }
        var id: UUID
        var phase: Phase
        var words = ""
        var why = ""
        var at = Date.now
    }

    struct Settings: Codable, Equatable {
        /// Whether the app records, so that it goes on in every other app.
        var staysOn = true
        /// How many minutes the microphone stays open after that, so that the next time nobody has to come by the app.
        var minutes = 10
    }

    enum Place: String { case ask, said, settings, level, ping, pong }

    static var settings: Settings {
        get { last(Settings.self, at: .settings) ?? Settings() }
        set { tell(newValue, at: .settings) }
    }

    // MARK: - The keychain

    private static func query(_ place: Place) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: "dev.vihuynh72.downstroke", kSecAttrAccount: place.rawValue, kSecUseDataProtectionKeychain: true]
    }

    static func tell(_ value: some Encodable, at place: Place) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        // It stays on this iPhone, and is there as soon as it was unlocked once.
        let new: [CFString: Any] = [kSecValueData: data, kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        if SecItemUpdate(query(place) as CFDictionary, new as CFDictionary) == errSecItemNotFound {
            SecItemAdd(query(place).merging(new) { $1 } as CFDictionary, nil)
        }
        call(place)
    }

    static func last<T: Decodable>(_ type: T.Type, at place: Place) -> T? {
        var found: CFTypeRef?
        guard SecItemCopyMatching(query(place).merging([kSecReturnData: true]) { $1 } as CFDictionary, &found) == errSecSuccess else { return nil }
        return (found as? Data).flatMap { try? JSONDecoder().decode(type, from: $0) }
    }

    static func clear(_ place: Place) { SecItemDelete(query(place) as CFDictionary) }

    // MARK: - The notifications

    private static func name(_ place: Place) -> String { "dev.vihuynh72.downstroke.\(place.rawValue)" }

    static func call(_ place: Place) { notify_post(name(place)) }

    /// Until the app ends. `act` gets the number that came along.
    @MainActor static func hear(_ place: Place, act: @escaping @MainActor (UInt64) -> Void) {
        var token: Int32 = 0
        notify_register_dispatch(name(place), &token, .main) { token in
            var number: UInt64 = 0
            notify_get_state(token, &number)
            MainActor.assumeIsolated { act(number) }
        }
    }

    /// A number goes along with the notification itself. How loud it is changes too often for the keychain.
    @MainActor static func call(_ place: Place, number: UInt64) {
        if levelToken == nil {
            var token: Int32 = 0
            notify_register_check(name(place), &token)
            levelToken = token
        }
        notify_set_state(levelToken!, number)
        call(place)
    }
    @MainActor private static var levelToken: Int32?
}
