import SquawkletCore
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @ObservedObject var model: AppModel
    @Environment(\.openWindow) private var openWindow
    @ViewState private var atLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        Form {
            Section {
                Picker("Menu bar shows", selection: $model.style) { ForEach(MenuBarStyle.allCases) { Text($0.title).tag($0) } }
                LabeledContent("Overhead means within") {
                    Slider(value: $model.radius, in: 5...25, step: 5).frame(width: 150)
                    Text("\(Int(model.radius)) miles").monospacedDigit().frame(width: 60, alignment: .trailing)
                }
                Toggle("Open at login", isOn: $atLogin).onChange(of: atLogin) { _, on in
                    do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } } catch {}
                    let actual = SMAppService.mainApp.status == .enabled
                    if actual != on { atLogin = actual }
                }
            }
            Section {
                Picker("Colors", selection: $model.theme) { ForEach(ColorTheme.allCases) { Text($0.title).tag($0) } }
                LabeledContent("Radar faces") {
                    Slider(value: $model.up, in: 0...345, step: 15).frame(width: 150)
                    Text(Geo.compass(model.up)).monospacedDigit().frame(width: 60, alignment: .trailing)
                }
                Toggle("Airports and airstrips", isOn: $model.airportsOn)
                Toggle("Map lines (roads, runways and towns)", isOn: $model.mapOn)
                if model.mapOn, model.mapShapes == nil {
                    Text(model.mapProblem.map { "\($0) Trying again in a few minutes." } ?? "Loading the map…").foregroundStyle(.secondary)
                }
                Toggle("Ping when a plane arrives overhead", isOn: $model.ping)
                Toggle("⌃⌥S opens the radar window", isOn: $model.shortcut)
            } header: {
                Text("Radar")
            } footer: {
                Text("Map lines send your position, rounded to about a mile, to OpenStreetMap’s Overpass service, about once a month. On the radar, scroll or pinch to zoom, drag to turn it, and use the arrow keys to step through planes.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Location") {
                LabeledContent(model.home == nil ? "Not set" : "Set") {
                    Button("Use My Location") { model.useMyLocation() }
                    Button("Choose on a Map…") { openWindow(id: "map") }
                }
                if model.locationState == .denied { Text("Location is turned off for Squawklet in System Settings.").foregroundStyle(.secondary) }
            }
            Section {
                Toggle("Keep a sky logbook", isOn: $model.logging)
                LabeledContent("Saved to") {
                    Text((model.logPath as NSString).abbreviatingWithTildeInPath).lineLimit(1).truncationMode(.middle).help(model.logPath)
                }
                HStack {
                    Spacer()
                    Button("Choose File…") { chooseLog() }
                    Button("Show in Finder") { model.showLogbook() }
                }
                if let problem = model.logProblem { Text(message(problem)).foregroundStyle(.red) }
            } header: {
                Text("Sky logbook")
            } footer: {
                Text("A CSV file with a line for every plane that comes within your overhead distance, and every space station pass, while Squawklet is running and your Mac is awake.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                Toggle("Use a receiver on my network", isOn: $model.receiverOn)
                if model.receiverOn {
                    TextField("Address", text: $model.receiverAddress, prompt: Text("raspberrypi.local"))
                    LabeledContent("Status", value: receiverStatus)
                }
            } header: {
                Text("Home receiver")
            } footer: {
                Text("Optional. If you run an ADS-B receiver, such as readsb, tar1090 or PiAware on a Raspberry Pi, Squawklet adds what it hears to the internet data.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                Text("Live positions from [adsb.fi](https://adsb.fi) and [adsb.lol](https://adsb.lol). Routes and airlines from [Virtual Radar Server](https://github.com/vradarserver/standing-data). Space station orbits from [CelesTrak](https://celestrak.org). Map data © [OpenStreetMap contributors](https://www.openstreetmap.org/copyright). Airports from [OurAirports](https://ourairports.com).")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 460, height: 640)
    }

    private func chooseLog() {
        let panel = NSSavePanel()
        panel.title = "Sky Logbook"
        panel.message = "If you pick an existing logbook, new entries are added to the end of it."
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.nameFieldStringValue = (model.logPath as NSString).lastPathComponent
        panel.directoryURL = URL(fileURLWithPath: model.logPath).deletingLastPathComponent()
        if panel.runModal() == .OK, let url = panel.url { model.logPath = url.path }
    }

    private func message(_ problem: LogFile.Problem) -> String {
        switch problem {
        case .notALogbook: return "That file isn’t a Squawklet logbook, so nothing was added to it. Choose another file."
        case let .cannotWrite(why): return "Can’t write the logbook: \(why) New entries are waiting and will be retried."
        }
    }

    private var receiverStatus: String {
        switch model.receiverState {
        case .off: return "Enter its address"
        case .searching: return "Looking…"
        case let .connected(n): return "Connected, hearing \(n) \(n == 1 ? "plane" : "planes")"
        case .unreachable: return "Not found. Trying again every 30 seconds"
        }
    }
}
