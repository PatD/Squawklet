import AppKit
import SquawkletCore
import SwiftUI

/// A button that shows the radar's shortcut, and takes the next keys pressed after a click.
struct ShortcutField: View {
    @ObservedObject var model: AppModel
    @ViewState private var monitor: Any?
    @ViewState private var refused = false

    var body: some View {
        LabeledContent("Shortcut") {
            if model.shortcutKeys != .standard, monitor == nil {
                Button("Reset") { model.shortcutKeys = .standard }.accessibilityLabel("Reset shortcut to \(Shortcut.standard.words)")
            }
            Button(monitor == nil ? model.shortcutKeys.symbols : "Press keys…") { monitor == nil ? listen() : stop() }
                .accessibilityLabel(monitor == nil ? "Change shortcut, now \(model.shortcutKeys.words)" : "Press the new keys, or Escape to cancel")
        }
        .onDisappear { stop() }
        if let note { Text(note).foregroundStyle(.secondary).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading) }
    }

    private var note: String? {
        if refused { return "Hold at least two of ⌃, ⌥, ⇧ and ⌘, including ⌃ or ⌘, and press a key. Escape cancels." }
        if model.shortcutTaken { return "macOS wouldn’t allow those keys, probably because something else uses them. Try others." }
        if model.shortcutKeys.clashesWithVoiceOver {
            return model.voiceOver ? "Off while VoiceOver is on, because VoiceOver uses ⌃⌥ for its own commands. Choose keys without ⌃⌥ to use both."
                : "Turns off while VoiceOver is on, because VoiceOver uses ⌃⌥ for its own commands."
        }
        return nil
    }

    private func listen() {
        refused = false
        // Or pressing the current keys would open the radar.
        model.choosingShortcut = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 { stop(); return nil }
            var modifiers: Shortcut.Modifiers = []
            if event.modifierFlags.contains(.control) { modifiers.insert(.control) }
            if event.modifierFlags.contains(.option) { modifiers.insert(.option) }
            if event.modifierFlags.contains(.shift) { modifiers.insert(.shift) }
            if event.modifierFlags.contains(.command) { modifiers.insert(.command) }
            if let keys = Shortcut(pressed: Int(event.keyCode), characters: event.characters(byApplyingModifiers: []), modifiers: modifiers) {
                model.shortcutKeys = keys
                stop()
            } else {
                refused = true
            }
            return nil
        }
    }

    private func stop() {
        guard let monitor else { return }
        NSEvent.removeMonitor(monitor)
        self.monitor = nil
        refused = false
        model.choosingShortcut = false
    }
}
