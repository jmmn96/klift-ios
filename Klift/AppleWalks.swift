@preconcurrency import MapKit
import KliftKit

/// Walking directions from Apple Maps (klift ADR 0078). At most 45 questions in any minute, as Apple refuses more: it waits for
/// room, and stops when its task is cancelled. Apple's lines are only in memory, never on disk or sent.
actor AppleWalks: Walks {
    static let shared = AppleWalks()
    private var asked: [ContinuousClock.Instant] = []
    private var lines: [[RoutePoint]: [RoutePoint]] = [:]

    private struct Unreachable: LocalizedError {
        let isOffline: Bool
        var errorDescription: String? { isOffline ? String(localized: "Apple Maps can't make a route now. Are you online?") : String(localized: "Apple Maps didn't answer. Try again in a minute.") }
    }

    func walk(from: RoutePoint, to: RoutePoint) async throws -> [RoutePoint] {
        if let known = lines[[from, to]] { return known }
        try await waitForRoom()
        let request = MKDirections.Request()
        (request.source, request.destination, request.transportType) = (place(from), place(to), .walking)
        do {
            let answer = try await MKDirections(request: request).calculate()
            try Task.checkCancellation()
            guard let way = answer.routes.first?.polyline else { throw WalkError.noWay }
            var found = [CLLocationCoordinate2D](repeating: CLLocationCoordinate2D(), count: way.pointCount)
            way.getCoordinates(&found, range: NSRange(location: 0, length: way.pointCount))
            let line = found.map { RoutePoint($0.latitude, $0.longitude) }
            if lines.count > 500 { lines = [:] }
            lines[[from, to]] = line
            return line
        } catch let error as MKError {
            try Task.checkCancellation()
            switch error.code {
            case .loadingThrottled: throw WalkError.tooManyRequests
            case .directionsNotFound, .placemarkNotFound: throw WalkError.noWay
            // over Apple's limit can be `.unknown` too, so only a network error says so
            default: throw Unreachable(isOffline: error.errorUserInfo[NSUnderlyingErrorKey] is URLError)
            }
        }
    }

    private func waitForRoom() async throws {
        let clock = ContinuousClock()
        while true {
            try Task.checkCancellation()
            let now = clock.now
            asked.removeAll { $0 <= now - .seconds(60) }
            if asked.count < 45 { return asked.append(now) }
            try await Task.sleep(until: asked[0] + .seconds(60), clock: clock)
        }
    }

    private func place(_ point: RoutePoint) -> MKMapItem {
        if #available(iOS 26, *) { return MKMapItem(location: CLLocation(latitude: point.latitude, longitude: point.longitude), address: nil) }
        return MKMapItem(placemark: MKPlacemark(coordinate: point.coordinate))
    }
}

/// Where routes come from. A UI test fakes it in a debug build: `KLIFT_ROUTES=fake` gives a fixed position and streets on a grid.
enum Routing {
    static var walks: any Walks {
        #if DEBUG
        if isFake { return GridWalks() }
        #endif
        return AppleWalks.shared
    }

    #if DEBUG
    static var isFake: Bool { ProcessInfo.processInfo.environment["KLIFT_ROUTES"] == "fake" }
    /// Retiro park in Madrid.
    nonisolated static let fakeStart = RoutePoint(40.4153, -3.6845)
    #endif
}

#if DEBUG
/// Streets every 100 m, north–south and east–west, with the fake start on a crossing.
nonisolated private struct GridWalks: Walks {
    func walk(from: RoutePoint, to: RoutePoint) async throws -> [RoutePoint] {
        let start = Routing.fakeStart, north = 100 / 111_320.0, east = north / cos(start.latitude * .pi / 180)
        func corner(_ p: RoutePoint) -> (Double, Double) {
            (start.latitude + ((p.latitude - start.latitude) / north).rounded() * north, start.longitude + ((p.longitude - start.longitude) / east).rounded() * east)
        }
        let a = corner(from), b = corner(to)
        return [RoutePoint(a.0, a.1), RoutePoint(a.0, b.1), RoutePoint(b.0, b.1)]
    }
}
#endif
