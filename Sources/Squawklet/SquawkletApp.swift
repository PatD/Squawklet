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
            Image(nsImage: model.menuBarImage).accessibilityLabel(model.menuBarDescription)
        }
        .menuBarExtraStyle(.window)

        Settings { SettingsView(model: model) }

        Window("Choose Location", id: "map") { MapPicker(model: model) }
            .windowResizability(.contentSize)
    }
}
