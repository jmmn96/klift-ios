import CoreLocation
import KliftKit

/// Where you are, for the start of a route. Asked only when you want a route, never at launch, and only while Klift is in use.
enum WhereAmI {
    private static let manager = CLLocationManager()

    static var isAllowed: Bool { [.authorizedWhenInUse, .authorizedAlways].contains(manager.authorizationStatus) }

    /// One position, not older than a minute: the first within 50 m, else after 10 seconds the best one within 100 m. Nil when you refused
    /// or none was that good. `asking`: without permission yet, iOS asks for it; else it is just nil.
    static func find(asking: Bool) async -> RoutePoint? {
        #if DEBUG
        if Routing.isFake { return Routing.fakeStart }
        #endif
        if manager.authorizationStatus == .notDetermined {
            guard asking else { return nil }
            manager.requestWhenInUseAuthorization()
            while manager.authorizationStatus == .notDetermined, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(200)) }
        }
        guard isAllowed, !Task.isCancelled else { return nil }
        let search = Task {
            var best: (off: Double, point: RoutePoint)?
            do {
                for try await update in CLLocationUpdate.liveUpdates(.fitness) {
                    guard let found = update.location, (0...100).contains(found.horizontalAccuracy), found.timestamp.timeIntervalSinceNow > -60 else { continue }
                    if found.horizontalAccuracy < best?.off ?? .infinity { best = (found.horizontalAccuracy, RoutePoint(found.coordinate.latitude, found.coordinate.longitude)) }
                    if found.horizontalAccuracy <= 50 { break }
                }
            } catch {}
            return best?.point
        }
        let limit = Task {
            try? await Task.sleep(for: .seconds(10))
            if !Task.isCancelled { search.cancel() }
        }
        defer { limit.cancel() }
        return await withTaskCancellationHandler { await search.value } onCancel: { search.cancel() }
    }
}
