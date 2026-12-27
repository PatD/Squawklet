import SquawkletCore
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @ObservedObject var model: AppModel
    @Environment(\.openWindow) private var openWindow
    @ViewState private var clearing = false
    @ViewState private var atLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        Form {
            Section {
                Choice(name: "Menu bar shows", value: $model.style, title: \.title)
                LabeledContent("Overhead means within") {
                    Slider(value: $model.radius, in: 5...25, step: 5).frame(width: pt(150))
                    Text("\(Int(model.radius)) miles").monospacedDigit().frame(width: pt(60), alignment: .trailing)
                }
                Choice(name: "Text size", value: $model.textSize, title: \.title)
                Toggle("Open at login", isOn: $atLogin).onChange(of: atLogin) { _, on in
                    do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } } catch {}
                    let actual = SMAppService.mainApp.status == .enabled
                    if actual != on { atLogin = actual }
                }
            }
            Section {
                Toggle(isOn: $model.firehawks) {
                    Text("Screaming Firehawks mode")
                    Text("A tilted radar on dark red glass, showing how high each plane is")
                }
                Choice(name: "Colors", value: $model.theme, title: \.title).disabled(model.firehawks)
                LabeledContent("Radar faces") {
                    Slider(value: $model.up, in: 0...345, step: 15).frame(width: pt(150))
                    Text(Geo.compass(model.up)).monospacedDigit().frame(width: pt(60), alignment: .trailing)
                }
                Toggle("Airports and airstrips", isOn: $model.airportsOn)
                Toggle("Map lines (roads, runways and towns)", isOn: $model.mapOn)
                if model.mapOn, model.mapShapes == nil {
                    Text(model.mapProblem.map { "\($0) Trying again in a few minutes." } ?? "Loading the map…").foregroundStyle(.secondary).leftAligned()
                }
                Toggle("Ping when a plane arrives overhead", isOn: $model.ping)
                Toggle("Open the radar window with a keyboard shortcut", isOn: $model.shortcut)
                if model.shortcut { ShortcutField(model: model) }
            } header: {
                Text("Radar").font(larger(.bold))
            } footer: {
                Text("Map lines send an approximate position, an area about 7 miles across, to OpenStreetMap’s Overpass service, about once a month. On the radar, scroll or pinch to zoom, drag to turn it, and use the arrow keys to step through planes.")
                    .font(.system(size: pt(10))).foregroundStyle(.secondary).leftAligned().padding(.horizontal, 10)
            }
            Section {
                LabeledContent(model.home == nil ? "Not set" : model.place.isPaused ? "Paused" : "Set") {
                    Button("Use My Location") { model.useMyLocation() }
                    Button("Choose on a Map…") { openWindow(id: "map") }
                }
                if model.locationState == .denied { Text("Location is turned off for Squawklet in System Settings.").foregroundStyle(.secondary).leftAligned() }
                Toggle(isOn: $model.precise) {
                    Text("Precise location")
                    Text(preciseNote)
                }
                Toggle("Update when my Mac moves", isOn: $model.follows).disabled(model.home == nil)
                LabeledContent("Saved on this Mac") {
                    Button("Clear Location") { model.clearLocation() }.disabled(model.home == nil)
                    Button("Clear Location and Data…") { clearing = true }
                }
            } header: {
                Text("Location").font(larger(.bold))
            } footer: {
                Text("Your location stays on this Mac, precise or not. An approximate position, an area about 7 miles across, goes to adsb.fi, or to adsb.lol if adsb.fi is down. If updating is on, that includes places you take your Mac. Choosing on a map uses Apple Maps, so Apple sees the area you look at.")
                    .font(.system(size: pt(10))).foregroundStyle(.secondary).leftAligned().padding(.horizontal, 10)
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
                if let problem = model.logProblem { Text(message(problem)).foregroundStyle(.red).leftAligned() }
            } header: {
                Text("Sky logbook").font(larger(.bold))
            } footer: {
                Text("A CSV file with a line for every plane that comes within your overhead distance, and every space station pass, while Squawklet is running and your Mac is awake. Its distances and times can be used to work out where you live, so don’t post it publicly.")
                    .font(.system(size: pt(10))).foregroundStyle(.secondary).leftAligned().padding(.horizontal, 10)
            }
            Section {
                Toggle("Use a receiver on my network", isOn: $model.receiverOn)
                if model.receiverOn {
                    TextField("Address", text: $model.receiverAddress, prompt: Text("raspberrypi.local"))
                    LabeledContent("Status", value: receiverStatus)
                }
            } header: {
                Text("Home receiver").font(larger(.bold))
            } footer: {
                Text("Optional. If you run an ADS-B receiver, such as readsb, tar1090 or PiAware on a Raspberry Pi, Squawklet adds what it hears to the internet data.")
                    .font(.system(size: pt(10))).foregroundStyle(.secondary).leftAligned().padding(.horizontal, 10)
            }
            Section {
                Credits().leftAligned()
            }
        }
        .formStyle(.grouped)
        .font(larger(.regular))
        .controlSize(TextSize.now == .standard ? .regular : .large)
        .frame(width: pt(460), height: min(pt(640), tallest))
        .background(WindowWatcher(onScreen: true) { _ in })
        .confirmationDialog("Clear your location and data?", isPresented: $clearing) {
            Button("Clear, but Keep the Logbook") { model.clearEverything(logbookToo: false) }
            Button("Clear and Delete the Logbook", role: .destructive) { model.clearEverything(logbookToo: true) }
        } message: {
            Text("This forgets your location, home receiver address, saved map and space station data. Deleting the logbook can’t be undone.")
        }
    }

    /// Leaves room for the title bar.
    private var tallest: CGFloat { max(400, (NSScreen.main?.visibleFrame.height ?? 800) - 40) }

    /// Nil at the standard size, so the form keeps its own fonts.
    private func larger(_ weight: Font.Weight) -> Font? {
        TextSize.now == .standard ? nil : .system(size: pt(13), weight: weight)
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

    private var preciseNote: String {
        guard model.precise else { return "Use this Mac’s exact position instead of one within about 250 feet" }
        if model.locationState == .asking { return "Finding your exact position…" }
        if let meters = model.place.accuracy {
            let feet = max(10, Int((meters * 3.28084 / 10).rounded()) * 10)
            return "Your Mac says it’s accurate to about \(feet.formatted()) feet"
        }
        return "Your Mac hasn’t given an exact position yet. Use My Location tries again."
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

/// A pop-up menu. macOS draws the usual kind at one size, so at larger text sizes the button is drawn here.
private struct Choice<Value: Hashable & Identifiable & CaseIterable>: View where Value.AllCases: RandomAccessCollection {
    var name: String
    @Binding var value: Value
    var title: KeyPath<Value, String>
    /// Held here so that every one of these is redrawn when the size changes, not just the one that changed it.
    var size = TextSize.now

    var body: some View {
        if size == .standard {
            picker
        } else {
            LabeledContent(name) {
                Menu { picker.pickerStyle(.inline).labelsHidden() } label: {
                    HStack(spacing: pt(6)) {
                        Text(value[keyPath: title])
                        Image(systemName: "chevron.up.chevron.down").font(.system(size: pt(10))).accessibilityHidden(true)
                    }
                    .font(.system(size: pt(13))).foregroundStyle(.primary)
                }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                .accessibilityLabel(name).accessibilityValue(value[keyPath: title])
            }
        }
    }

    private var picker: some View {
        Picker(name, selection: $value) { ForEach(Value.allCases) { Text($0[keyPath: title]).tag($0) } }
    }
}

private extension View {
    /// A grouped form pushes some loose text to the right; explanations should read from the left.
    func leftAligned() -> some View {
        multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
    }
}
