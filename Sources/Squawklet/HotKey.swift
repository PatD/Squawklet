import Carbon.HIToolbox

/// Control-Option-S from anywhere. The Carbon call is the way to do this without asking for Accessibility access.
final class HotKey {
    static let shared = HotKey()
    var action: () -> Void = {}
    private var key: EventHotKeyRef?
    private var handler: EventHandlerRef?

    func set(_ on: Bool) {
        if let key { UnregisterEventHotKey(key); self.key = nil }
        guard on else { return }
        if handler == nil {
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
                DispatchQueue.main.async { HotKey.shared.action() }
                return noErr
            }, 1, &spec, nil, &handler)
        }
        let id = EventHotKeyID(signature: OSType(0x53514B54), id: 1)
        RegisterEventHotKey(UInt32(kVK_ANSI_S), UInt32(controlKey | optionKey), id, GetApplicationEventTarget(), 0, &key)
    }
}
