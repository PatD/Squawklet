import MapKit
import SquawkletCore
import SwiftUI

struct MapPicker: View {
    @ObservedObject var model: AppModel
    @Environment(\.dismissWindow) private var dismissWindow
    @ViewState private var camera: MapCameraPosition = .automatic
    @ViewState private var middle: CLLocationCoordinate2D?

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
                    if let middle { model.setHome(Coordinate(middle.latitude, middle.longitude), automatic: false) }
                    dismissWindow(id: "map")
                }
                .keyboardShortcut(.defaultAction).disabled(middle == nil)
            }
            .padding(12)
        }
        .frame(width: 560, height: 460)
        .onAppear {
            let place = model.home.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) }
            let span = place == nil ? 40.0 : 0.3
            camera = .region(MKCoordinateRegion(center: place ?? CLLocationCoordinate2D(latitude: 39.5, longitude: -98.4),
                                                span: MKCoordinateSpan(latitudeDelta: span, longitudeDelta: span)))
        }
    }
}
