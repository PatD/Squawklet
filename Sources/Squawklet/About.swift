import AppKit
import SquawkletCore
import SwiftUI

enum AppVersion {
    static var current: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0" }
}

/// Who the data comes from, as their terms ask.
struct Credits: View {
    var body: some View {
        Text("Live positions from [adsb.fi](https://adsb.fi) and [adsb.lol](https://adsb.lol). Routes and airlines from [Virtual Radar Server](https://github.com/vradarserver/standing-data). Space station orbits from [CelesTrak](https://celestrak.org). Map data © [OpenStreetMap contributors](https://www.openstreetmap.org/copyright). Airports from [OurAirports](https://ourairports.com).")
            .font(.system(size: pt(10))).foregroundStyle(.secondary)
    }
}

struct AboutView: View {
    var body: some View {
        VStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 72, height: 72).accessibilityHidden(true)
            Text("Squawklet").font(.system(size: pt(18), weight: .semibold))
            Text("Version \(AppVersion.current)").font(.system(size: pt(12))).foregroundStyle(.secondary)
            Credits().multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            Link("Squawklet on GitHub", destination: URL(string: "https://github.com/PatD/Squawklet")!).font(.system(size: pt(13)))
        }
        .padding(24)
        .frame(width: pt(320))
    }
}

/// Asks GitHub about newer versions, only when the person chooses to.
@MainActor
enum Updates {
    private static var asking = false

    static func check() {
        guard !asking else { return }
        asking = true
        Task {
            let answer = await ask()
            asking = false
            show(answer)
        }
    }

    private static func ask() async -> UpdateCheck {
        let settings = URLSessionConfiguration.ephemeral
        settings.timeoutIntervalForRequest = 10
        settings.timeoutIntervalForResource = 15
        settings.httpAdditionalHeaders = ["User-Agent": "Squawklet", "Accept": "application/vnd.github+json"]
        let session = URLSession(configuration: settings)
        defer { session.finishTasksAndInvalidate() }
        let reply = try? await session.data(from: UpdateCheck.ask)
        return UpdateCheck.read(status: (reply?.1 as? HTTPURLResponse)?.statusCode, body: reply?.0, current: AppVersion.current)
    }

    private static func show(_ answer: UpdateCheck) {
        let alert = NSAlert()
        var download = false
        switch answer {
        case .upToDate:
            alert.messageText = "You’re up to date"
            alert.informativeText = "Squawklet \(AppVersion.current) is the newest release."
        case .newer(let version):
            alert.messageText = "Squawklet \(version) is available"
            alert.informativeText = "You have \(AppVersion.current)."
            download = true
        case .noneReleased:
            alert.messageText = "No releases yet"
            alert.informativeText = "Nothing has been published to compare with. You have \(AppVersion.current)."
        case .failed:
            alert.messageText = "Couldn’t check for updates"
            alert.informativeText = "GitHub didn’t answer as expected. Try again later."
        }
        if download {
            alert.addButton(withTitle: "Open Download Page")
            alert.addButton(withTitle: "Later")
        } else {
            alert.addButton(withTitle: "OK")
        }
        NSApp.activate()
        if alert.runModal() == .alertFirstButtonReturn, download { NSWorkspace.shared.open(UpdateCheck.page) }
    }
}
