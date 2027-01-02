import KliftKit
import MapKit
import SwiftUI

extension RoutePoint {
    nonisolated var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }
}

extension MKCoordinateRegion {
    /// All the points, with some room around them.
    init?(around points: [RoutePoint]) {
        guard let first = points.first else { return nil }
        var south = first.latitude, north = first.latitude, west = first.longitude, east = first.longitude
        for point in points {
            (south, north) = (min(south, point.latitude), max(north, point.latitude))
            (west, east) = (min(west, point.longitude), max(east, point.longitude))
        }
        self.init(center: CLLocationCoordinate2D(latitude: (south + north) / 2, longitude: (west + east) / 2),
                  span: MKCoordinateSpan(latitudeDelta: max(0.005, (north - south) * 1.3), longitudeDelta: max(0.005, (east - west) * 1.3)))
    }
}

/// The start of a route.
struct StartDot: View {
    var body: some View {
        Circle().fill(.white).frame(width: 18, height: 18).overlay { Circle().strokeBorder(Color.blue, lineWidth: 5) }
    }
}

/// A route on Apple's map, with its start.
struct RouteMap: View {
    let line: [RoutePoint]
    var showsMe = false
    var isLive = true
    @State private var camera = MapCameraPosition.automatic

    var body: some View {
        Map(position: $camera, interactionModes: isLive ? .all : []) {
            if line.count > 1 { MapPolyline(coordinates: line.map(\.coordinate)).stroke(.blue, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round)) }
            if let start = line.first { Annotation("Start", coordinate: start.coordinate) { StartDot() } }
            if showsMe { UserAnnotation() }
        }
        .onChange(of: line, initial: true) { if let region = MKCoordinateRegion(around: line) { camera = .region(region) } }
        .accessibilityLabel("Map of the route")
    }
}
