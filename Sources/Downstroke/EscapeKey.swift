import Carbon.HIToolbox

/// Takes Escape away from every app while it is wanted. A hot key needs no permission, works while a password is being typed,
/// and does not hold up any other key.
@MainActor
final class EscapeKey {
    /// A hot key only answers to exactly its modifiers, and the person can hold Fn and Control for talking.
    private static let modifiers = [0, kEventKeyModifierFnMask, controlKey, kEventKeyModifierFnMask | controlKey]
    /// "ESCA" in ASCII.
    private nonisolated static let signature: OSType = 0x4553_4341

    private let onPress: () -> Void
    private var keys: [EventHotKeyRef?] = []

    /// The app keeps it for as long as it runs.
    init(onPress: @escaping () -> Void) {
        self.onPress = onPress
        var pressed = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, key in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            // Other hot keys of this app come through here too.
            guard id.signature == EscapeKey.signature else { return OSStatus(eventNotHandledErr) }
            MainActor.assumeIsolated { Unmanaged<EscapeKey>.fromOpaque(key!).takeUnretainedValue().onPress() }
            return noErr
        }, 1, &pressed, Unmanaged.passUnretained(self).toOpaque(), nil)
    }

    var isTaken = false {
        didSet {
            guard isTaken != oldValue else { return }
            keys.forEach { UnregisterEventHotKey($0) }
            keys = (isTaken ? Self.modifiers : []).map { modifiers in
                var key: EventHotKeyRef?
                let id = EventHotKeyID(signature: Self.signature, id: UInt32(modifiers))
                // Only for us. Other apps that have taken Escape as well, such as Clear Dive, get it back afterwards.
                RegisterEventHotKey(UInt32(kVK_Escape), UInt32(modifiers), id, GetApplicationEventTarget(),
                                    OptionBits(kEventHotKeyExclusive), &key)
                return key
            }
        }
    }
}
