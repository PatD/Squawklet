import SwiftUI

@main
enum Main {
    static func main() {
        if let i = CommandLine.arguments.firstIndex(of: "--snapshot"), CommandLine.arguments.count > i + 1 {
            MainActor.assumeIsolated { Snapshot.write(to: URL(fileURLWithPath: CommandLine.arguments[i + 1])) }
        } else {
            SquawkletApp.main()
        }
    }
}

struct SquawkletApp: App {
    @StateObject private var model = AppModel(demo: CommandLine.arguments.contains("--demo"))

    var body: some Scene {
        MenuBarExtra {
            PanelView(model: model)
        } label: {
            MenuLabel(model: model)
        }
        .menuBarExtraStyle(.window)

        Settings { SettingsView(model: model) }

        Window("About Squawklet", id: "about") { AboutView() }
            .windowResizability(.contentSize)

        Window("Choose Location", id: "map") { MapPicker(model: model) }
            .windowResizability(.contentSize)

        Window("Squawklet Radar", id: "radar") { RadarWindow(model: model) }
            .windowResizability(.contentMinSize)
            .defaultSize(width: 680, height: 580)
    }
}

/// The menu bar item. It's always there, so it's where the keyboard shortcut learns how to open a window.
struct MenuLabel: View {
    @ObservedObject var model: AppModel
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        Image(nsImage: model.menuBarImage).accessibilityLabel(model.menuBarDescription)
            .onAppear { HotKey.shared.action = { NSApp.activate(); openWindow(id: "radar") }
                StatusMenu.shared.install(model: model,
                    openRadar: { NSApp.activate(); openWindow(id: "radar") },
                    openSettings: { NSApp.activate(); openSettings() },
                    openAbout: { NSApp.activate(); openWindow(id: "about") }) }
    }
}
