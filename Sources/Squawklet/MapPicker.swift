import MapKit
import SquawkletCore
import SwiftUI

struct MapPicker: View {
    @ObservedObject var model: AppModel
    @Environment(\.dismissWindow) private var dismissWindow
    @ViewState private var camera: MapCameraPosition = .automatic
    @ViewState private var middle: CLLocationCoordinate2D?
    @ViewState private var start: Coordinate?

    var body: some View {
        VStack(spacing: 0) {
            Map(position: $camera)
                .onMapCameraChange(frequency: .continuous) { middle = $0.region.center }
                .overlay {
                    Image(systemName: "mappin").font(.system(size: 30)).foregroundStyle(.red).shadow(radius: 2)
                        .offset(y: -15).allowsHitTesting(false).accessibilityHidden(true)
                }
            HStack {
                Text("Move the map so the pin is on your home.").foregroundStyle(.secondary)
                Spacer()
                Button("Cancel") { dismissWindow(id: "map") }.keyboardShortcut(.cancelAction)
                Button("Use This Spot") {
                    if let middle { model.chooseHome(Coordinate(middle.latitude, middle.longitude)) }
                    dismissWindow(id: "map")
                }
                .keyboardShortcut(.defaultAction).disabled(!moved)
            }
            .padding(12)
        }
        .frame(width: 560, height: 460)
        .onAppear {
            // Apple sees which part of the map is shown, so it opens on the area, not on home itself.
            start = model.place.area
            let place = start.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) }
            let span = place == nil ? 40.0 : 0.3
            camera = .region(MKCoordinateRegion(center: place ?? CLLocationCoordinate2D(latitude: 39.5, longitude: -98.4),
                                                span: MKCoordinateSpan(latitudeDelta: span, longitudeDelta: span)))
        }
    }

    /// The map opens somewhere near home, so using it unmoved would put home in the wrong place.
    private var moved: Bool {
        guard let middle else { return false }
        return start.map { Geo.miles($0, Coordinate(middle.latitude, middle.longitude)) > 0.05 } ?? true
    }
}
