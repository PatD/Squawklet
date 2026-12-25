import AppKit

/// The menu from a right-click or Control-click on the menu bar item. `MenuBarExtra` has no
/// such thing, so this watches for those clicks on the item's own window.
@MainActor
final class StatusMenu {
    static let shared = StatusMenu()
    private var monitor: Any?
    private weak var model: AppModel?
    private var openRadar = {}, openSettings = {}, openAbout = {}

    func install(model: AppModel, openRadar: @escaping () -> Void, openSettings: @escaping () -> Void, openAbout: @escaping () -> Void) {
        self.model = model
        self.openRadar = openRadar
        self.openSettings = openSettings
        self.openAbout = openAbout
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.rightMouseDown, .leftMouseDown]) { event in
            let taken = MainActor.assumeIsolated { StatusMenu.shared.take(event) }
            return taken ? nil : event
        }
    }

    /// True if the click was for the menu.
    private func take(_ event: NSEvent) -> Bool {
        guard event.type == .rightMouseDown || event.modifierFlags.contains(.control),
              let window = event.window, window.className.contains("StatusBar") else { return false }
        menu().popUp(positioning: nil, at: NSPoint(x: window.frame.minX, y: window.frame.minY - 5), in: nil)
        return true
    }

    private func menu() -> NSMenu {
        let menu = NSMenu()
        func add(_ title: String, key: String = "", _ run: @escaping () -> Void) {
            menu.addItem(Item(title, key: key, run: run))
        }
        add("Open Radar Window", openRadar)
        if let model, model.pause.isOn {
            add("Resume Updates") { model.resumeUpdates() }
        } else if let model {
            add("Pause for 1 Hour") { model.pauseUpdates(forAnHour: true) }
            add("Pause Until I Resume") { model.pauseUpdates(forAnHour: false) }
        }
        menu.addItem(.separator())
        add("Settings…", key: ",", openSettings)
        add("Check for Updates…") { Updates.check() }
        add("About Squawklet", openAbout)
        menu.addItem(.separator())
        add("Quit Squawklet", key: "q") { NSApp.terminate(nil) }
        return menu
    }

    private final class Item: NSMenuItem {
        private var run: () -> Void = {}

        convenience init(_ title: String, key: String, run: @escaping () -> Void) {
            self.init(title: title, action: #selector(fire), keyEquivalent: key)
            self.run = run
            target = self
        }

        @objc private func fire() { run() }
    }
}
