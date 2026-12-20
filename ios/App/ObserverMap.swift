import MapKit
import SwiftUI

struct ObserverMap: View {
    let coordinates: ObserverCoordinates
    let reading: MoonReading
    let select: (ObserverCoordinates) -> Void

    @State private var camera: MapCameraPosition = .region(region(.portland))
    @State private var center = ObserverCoordinates.portland
    @State private var distance = 30_000.0
    @State private var choiceInMap: ObserverCoordinates?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            MapReader { proxy in
                Map(position: $camera, interactionModes: [.pan, .zoom]) {
                    MapPolyline(coordinates: ray, contourStyle: .geodesic)
                        .stroke(reading.belowHorizon ? .orange : .cyan,
                                style: StrokeStyle(lineWidth: 4, lineCap: .round,
                                                   dash: reading.belowHorizon ? [7, 6] : []))
                    Marker("Observer", systemImage: "location.fill", coordinate: coordinates.mapCoordinate)
                        .tint(.indigo)
                }
                .onMapCameraChange(frequency: .onEnd) { context in
                    let point = context.region.center
                    if let point = ObserverCoordinates(latitude: point.latitude, longitude: point.longitude) {
                        center = point
                    }
                    distance = context.camera.distance
                }
                .onTapGesture(coordinateSpace: .local) { location in
                    guard let position = proxy.convert(location, from: .local),
                          let point = ObserverCoordinates(latitude: position.latitude,
                                                          longitude: position.longitude) else { return }
                    selectInMap(point)
                }
                .overlay {
                    Image(systemName: "plus")
                        .font(.title2.weight(.bold))
                        .foregroundStyle(.primary)
                        .padding(6)
                        .background(.regularMaterial, in: Circle())
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
                .frame(height: 300)
                .clipShape(.rect(cornerRadius: 16))
            }
            Text(reading.belowHorizon ? "Dashed line · Moon below horizon" : "Solid line · Moon above horizon")
                .font(.footnote)
            ViewThatFits {
                HStack { mapButtons }.fixedSize(horizontal: true, vertical: false)
                VStack(alignment: .leading) { mapButtons }
            }
            Text("Tap the map or pan and select its center. If map tiles are unavailable, enter coordinates below.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .onChange(of: coordinates, initial: true) { _, point in
            let preserveCamera = choiceInMap == point
            choiceInMap = nil
            if !preserveCamera { centerOn(point) }
        }
    }

    private var mapButtons: some View {
        Group {
            Button("Use map center") { selectInMap(center) }
            Button("Center on observer") { centerOn(coordinates) }
        }
        .buttonStyle(.bordered)
    }

    private func selectInMap(_ point: ObserverCoordinates) {
        choiceInMap = point == coordinates ? nil : point
        select(point)
    }

    private func centerOn(_ point: ObserverCoordinates) {
        center = point
        camera = .region(Self.region(point))
    }

    private var ray: [CLLocationCoordinate2D] {
        let length = min(200_000, max(25, distance * 0.35))
        return (0...16).map { step in
            if step == 0 { return coordinates.mapCoordinate }
            return coordinates.destination(bearing: reading.azimuth, meters: length * Double(step) / 16)
                .mapCoordinate
        }
    }

    private static func region(_ point: ObserverCoordinates) -> MKCoordinateRegion {
        MKCoordinateRegion(center: point.mapCoordinate, latitudinalMeters: 35_000, longitudinalMeters: 35_000)
    }
}

private extension ObserverCoordinates {
    var mapCoordinate: CLLocationCoordinate2D {
        // Mercator maps cannot display the poles. Numerical results retain the exact latitude.
        CLLocationCoordinate2D(latitude: min(85, max(-85, latitude)), longitude: longitude)
    }
}
