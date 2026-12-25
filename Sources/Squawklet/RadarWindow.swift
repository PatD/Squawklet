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
            // The words under the radar grow with it, though not as fast.
            let s = max(pt(1), min(sqrt(fit(space.size, caption: pt(Self.caption))), 2))
            let magnify = fit(space.size, caption: Self.caption * s)
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                if model.home == nil {
                    Text("Set your location from the menu bar first").font(.system(size: pt(13))).foregroundStyle(Phosphor.soft)
                } else if model.place.isPaused {
                    Text("Paused, because location is turned off. Click the plane in the menu bar.").font(.system(size: pt(13))).foregroundStyle(Phosphor.soft)
                } else if model.pause.isOn {
                    Text(Resting.detail(model.pause)).font(.system(size: pt(13))).foregroundStyle(Phosphor.soft)
                    Button("Resume Updates") { model.resumeUpdates() }.padding(.top, 8)
                } else {
                    RadarView(model: model, running: visible || previewing, magnify: magnify)
                }
                Spacer(minLength: 0)
                caption(s).frame(height: Self.caption * s)
            }
            .frame(width: space.size.width, height: space.size.height)
        }
        .frame(minWidth: max(400, RadarView.size.width * pt(1)), minHeight: max(360, (RadarView.size.height + Self.caption) * pt(1)))
        .foregroundStyle(Phosphor.bright)
        .background(Phosphor.screen)
        .environment(\.colorScheme, .dark)
        .background(WindowWatcher(found: { found in
            found?.collectionBehavior.insert(.fullScreenPrimary)
            window = found
        }) { visible = $0; model.window("radar", visible: $0) })
        .id(model.look)
    }

    private func fit(_ space: CGSize, caption: CGFloat) -> CGFloat {
        max(1, min(space.width / RadarView.size.width, (space.height - caption) / RadarView.size.height))
    }

    private func caption(_ s: CGFloat) -> some View {
        HStack(spacing: 12) {
            if model.pause.isOn {
                Text("Updates paused").font(.system(size: 16 * s, weight: .semibold))
            } else if let contact = model.chosen {
                let flight = model.flight(contact)
                Tile(flight.code, scale: s)
                VStack(alignment: .leading, spacing: 2) {
                    Text(flight.title).font(.system(size: 16 * s, weight: .semibold)).lineLimit(1)
                    Text(detail(contact, flight)).font(.system(size: 12 * s)).foregroundStyle(Phosphor.soft).lineLimit(2)
                }
            } else {
                Text("Nothing overhead").font(.system(size: 16 * s, weight: .semibold))
            }
            Spacer()
            Button("Full Screen") { window?.toggleFullScreen(nil) }.buttonStyle(.plain).underline().font(.system(size: 12 * s)).foregroundStyle(Phosphor.soft)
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
