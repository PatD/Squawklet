import SquawkletCore
import SwiftUI

/// The radar on its own, to leave on a second screen or run full screen.
struct RadarWindow: View {
    @ObservedObject var model: AppModel
    var previewing = false
    @ViewState private var visible = false
    @ViewState private var window: NSWindow?

    private static let caption: CGFloat = 64

    var body: some View {
        GeometryReader { space in
            let magnify = max(1, min(space.size.width / RadarView.size.width, (space.size.height - Self.caption) / RadarView.size.height))
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                if model.home == nil {
                    Text("Set your location from the menu bar first").foregroundStyle(Phosphor.soft)
                } else if model.place.isPaused {
                    Text("Paused, because location is turned off. Click the plane in the menu bar.").foregroundStyle(Phosphor.soft)
                } else if model.pause.isOn {
                    Text(Resting.detail(model.pause)).foregroundStyle(Phosphor.soft)
                    Button("Resume Updates") { model.resumeUpdates() }.padding(.top, 8)
                } else {
                    RadarView(model: model, running: visible || previewing, magnify: magnify)
                }
                Spacer(minLength: 0)
                caption.frame(height: Self.caption)
            }
            .frame(width: space.size.width, height: space.size.height)
        }
        .frame(minWidth: 400, minHeight: 360)
        .foregroundStyle(Phosphor.bright)
        .background(Phosphor.screen)
        .environment(\.colorScheme, .dark)
        .background(WindowWatcher(found: { found in
            found?.collectionBehavior.insert(.fullScreenPrimary)
            window = found
        }) { visible = $0; model.window("radar", visible: $0) })
        .id(model.theme)
    }

    private var caption: some View {
        HStack(spacing: 12) {
            if model.pause.isOn {
                Text("Updates paused").font(.system(size: 16, weight: .semibold))
            } else if let contact = model.chosen {
                let flight = model.flight(contact)
                Tile(flight.code)
                VStack(alignment: .leading, spacing: 2) {
                    Text(flight.title).font(.system(size: 16, weight: .semibold))
                    Text(detail(contact, flight)).font(.system(size: 12)).foregroundStyle(Phosphor.soft)
                }
                .lineLimit(1)
            } else {
                Text("Nothing overhead").font(.system(size: 16, weight: .semibold))
            }
            Spacer()
            Button("Full Screen") { window?.toggleFullScreen(nil) }.buttonStyle(.plain).underline().font(.system(size: 12)).foregroundStyle(Phosphor.soft)
        }
        .padding(.horizontal, 20)
    }

    private func detail(_ contact: Contact, _ flight: Flight) -> String {
        var parts: [String] = []
        if let leg = model.leg(contact) { parts.append("\(leg.from.city) to \(leg.to.city)") } else { parts.append(flight.subtitle) }
        if let feet = contact.aircraft.altitudeFeet { parts.append("\(Int(feet).formatted()) ft") }
        parts.append(String(format: "%.1f mi ", contact.miles) + Geo.compass(contact.bearing))
        return parts.joined(separator: " · ")
    }
}
