import Carbon.HIToolbox
import SquawkletCore

/// The radar window's shortcut, from anywhere. The Carbon call is the way to do this without asking for Accessibility access.
final class HotKey {
    static let shared = HotKey()
    var action: () -> Void = {}
    private var key: EventHotKeyRef?
    private var handler: EventHandlerRef?

    /// Nil turns it off. False if macOS wouldn't give us those keys.
    @discardableResult
    func set(_ shortcut: Shortcut?) -> Bool {
        if let key { UnregisterEventHotKey(key); self.key = nil }
        guard let shortcut else { return true }
        if handler == nil {
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
                DispatchQueue.main.async { HotKey.shared.action() }
                return noErr
            }, 1, &spec, nil, &handler)
        }
        var modifiers = 0
        if shortcut.modifiers.contains(.control) { modifiers |= controlKey }
        if shortcut.modifiers.contains(.option) { modifiers |= optionKey }
        if shortcut.modifiers.contains(.shift) { modifiers |= shiftKey }
        if shortcut.modifiers.contains(.command) { modifiers |= cmdKey }
        let id = EventHotKeyID(signature: OSType(0x53514B54), id: 1)
        return RegisterEventHotKey(UInt32(shortcut.keyCode), UInt32(modifiers), id, GetApplicationEventTarget(), 0, &key) == noErr
    }
}
