import AppKit
import SquawkletCore
import SwiftUI

/// Made-up planes over the middle of Kansas.
enum Demo {
    static let home = Coordinate(38.5, -98.5)

    static func planes(at t: TimeInterval) -> [Aircraft] {
        func plane(_ hex: String, _ call: String, _ type: String, miles: Double, bearing: Double, track: Double, alt: Double, knots: Double) -> Aircraft {
            let p = Geo.move(Geo.move(home, bearing: bearing, miles: miles), bearing: track, miles: knots * Geo.milesPerNauticalMile * t / 3600)
            return Aircraft(hex: hex, callsign: call, type: type, position: p, fixedAt: Date(), altitudeFeet: alt, speedKnots: knots, track: track)
        }
        return [
            plane("d1", "AAL2437", "A21N", miles: 4.2, bearing: 45, track: 262, alt: 36000, knots: 390),
            plane("d2", "FFT686", "A20N", miles: 8.1, bearing: 170, track: 88, alt: 35000, knots: 452),
            plane("d3", "N0000", "C172", miles: 4.6, bearing: 285, track: 180, alt: 3500, knots: 102),
            plane("d4", "UAL1666", "A320", miles: 31, bearing: 80, track: 262, alt: 34000, knots: 415),
        ]
    }

    static func trails(_ planes: [Aircraft]) -> [String: [Coordinate]] {
        Dictionary(uniqueKeysWithValues: planes.map { p in
            (p.hex, stride(from: 6.0, through: 0.5, by: -0.5).map { Geo.move(p.position, bearing: (p.track ?? 0) + 180, miles: $0) })
        })
    }
}

/// `Squawklet --snapshot folder` draws the views to PNG files, to check the look without touching the screen.
@MainActor
enum Snapshot {
    static func write(to folder: URL) {
        _ = NSApplication.shared
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let model = AppModel(demo: true)
        model.drawingSnapshot = true
        let planes = Demo.planes(at: 0)

        func save(_ view: some View, _ name: String) {
            let renderer = ImageRenderer(content: view)
            renderer.scale = 2
            guard let cg = renderer.cgImage, let png = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]) else {
                print("could not draw \(name)"); return
            }
            try? png.write(to: folder.appendingPathComponent(name + ".png"))
            print("drew \(name)")
        }
        model.setPlanes(planes); model.setTrails(Demo.trails(planes))
        save(PanelView(model: model, previewing: true), "busy")
        model.selected = "d3"
        save(PanelView(model: model, previewing: true), "private")
        if let shared = model.sharedRadar() { save(RadarView(model: model, running: false, picture: shared).background(Phosphor.screen), "shared-picture") }
        save(Paused(model: model).frame(width: 340).foregroundStyle(Phosphor.bright).background(Phosphor.screen), "paused")
        save(Resting(model: model, previewing: true).frame(width: 340).foregroundStyle(Phosphor.bright).background(Phosphor.screen), "resting")
        save(AboutView().background(Color(nsColor: .windowBackgroundColor)), "about")
        model.selected = nil
        model.showDemoHistory()
        model.zoom = 15
        model.up = 30
        model.setPlanes(planes); model.setTrails(Demo.trails(planes))
        save(PanelView(model: model, previewing: true, previewingToday: true), "map-and-today")
        save(RadarWindow(model: model, previewing: true).frame(width: 680, height: 580), "radar-window")
        model.theme = .amber
        save(PanelView(model: model, previewing: true), "amber")
        model.theme = .green
        model.showStrongContrast(true)
        save(PanelView(model: model, previewing: true), "increase-contrast")
        model.showStrongContrast(false)
        model.textSize = .largest
        save(PanelView(model: model, previewing: true, previewingToday: true), "largest-text")
        save(RadarWindow(model: model, previewing: true).frame(width: 760, height: 640), "largest-text-window")
        model.textSize = .standard
        model.mapOn = false
        model.zoom = nil
        model.up = 0
        model.setPlanes([planes[3]])
        save(PanelView(model: model, previewing: true), "quiet")
        model.showDown(.noNetwork)
        save(PanelView(model: model, previewing: true), "offline")
        var trouble = planes[0]
        trouble.squawk = "7700"
        model.setPlanes([trouble, planes[1]])
        model.showDemoStation()
        save(PanelView(model: model, previewing: true), "emergency-and-station")
        model.firehawks = true
        save(PanelView(model: model, previewing: true), "firehawks-emergency")
        model.setPlanes(planes); model.setTrails(Demo.trails(planes))
        save(PanelView(model: model, previewing: true), "firehawks")
        if let shared = model.sharedRadar() { save(RadarView(model: model, running: false, picture: shared).background(Phosphor.screen), "firehawks-shared-picture") }
        model.zoom = 15
        model.up = 30
        model.mapOn = true
        model.showDemoHistory()
        save(PanelView(model: model, previewing: true, previewingToday: true), "firehawks-map-and-today")
        model.mapOn = false
        model.up = 0
        save(RadarWindow(model: model, previewing: true).frame(width: 680, height: 580), "firehawks-window")
        model.textSize = .largest
        save(PanelView(model: model, previewing: true), "firehawks-largest-text")
        model.textSize = .standard
        model.zoom = nil
        model.showStrongContrast(true)
        save(PanelView(model: model, previewing: true), "firehawks-increase-contrast")
        model.showStrongContrast(false)
        model.setPlanes([planes[3]])
        save(PanelView(model: model, previewing: true), "firehawks-quiet")
        save(Paused(model: model).frame(width: 340).foregroundStyle(Phosphor.bright).background(Phosphor.screen), "firehawks-paused")
        model.firehawks = false
        model.showDown(.noNetwork)
        save(Welcome(model: model).frame(width: 340).foregroundStyle(Phosphor.bright).background(Phosphor.screen), "welcome")
        let items: [MenuBarImage.Content] = [
            .setup, .quiet, .plane("DL", second: nil, more: 0, heading: 285, small: false), .plane("DL", second: nil, more: 2, heading: 285, small: false),
            .plane("C172", second: nil, more: 0, heading: 180, small: true), .emergency("AA2437"), .plane("DL1432", second: "ATL›DEN", more: 0, heading: 285, small: false), .offline]
        for hawk in [false, true] {
            save(HStack(spacing: 18) { ForEach(items.indices, id: \.self) { Image(nsImage: MenuBarImage.draw(items[$0], hawk: hawk)).renderingMode(.template) } }
                .foregroundStyle(.white).padding(.horizontal, 14).frame(height: 32).background(.black), hawk ? "firehawks-menubar" : "menubar")
        }

        // The two looks side by side in the README.
        let pair = AppModel(demo: true)
        pair.drawingSnapshot = true
        for hawks in [false, true] {
            pair.firehawks = hawks
            pair.setPlanes(planes); pair.setTrails(Demo.trails(planes))
            pair.showDemoStation()
            save(VStack(spacing: 0) {
                HStack { Spacer(); Image(nsImage: pair.menuBarImage).renderingMode(.template).foregroundStyle(.white); Spacer() }
                    .frame(width: 340, height: 28).background(Color(white: 0.2))
                PanelView(model: pair, previewing: true)
            }, hawks ? "readme-firehawks" : "readme-default")
        }
        pair.firehawks = false
    }
}
