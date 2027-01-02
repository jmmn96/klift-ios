import KliftKit
import MapKit
import SwiftUI

/// Tap the map where you want to go: Klift joins the points along the streets. It never changes a distance that was typed.
struct RouteDrawView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let onUse: (RunRoute) -> Void

    @State private var points: [RoutePoint] = []
    @State private var line: [RoutePoint] = []
    @State private var camera = MapCameraPosition.automatic
    @State private var walking: Task<Void, Never>?
    @State private var isWalking = false
    @State private var problem: String?
    @State private var waiting: RouteWaiting?

    var body: some View {
        NavigationStack {
            MapReader { map in
                Map(position: $camera) {
                    if line.count > 1 { MapPolyline(coordinates: line.map(\.coordinate)).stroke(.blue, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round)) }
                    ForEach(Array(points.enumerated()), id: \.offset) { index, point in
                        Annotation(index == 0 ? String(localized: "Start") : "", coordinate: point.coordinate) { StartDot() }
                    }
                    UserAnnotation()
                }
                .onTapGesture { place in
                    if let found = map.convert(place, from: .local) { add(RoutePoint(found.latitude, found.longitude)) }
                }
                .accessibilityLabel("Map to draw on")
            }
            .safeAreaInset(edge: .bottom) { panel }
            .navigationTitle("Draw a route")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
        .task {
            if let here = await WhereAmI.find(asking: false), points.isEmpty, let region = MKCoordinateRegion(around: [here.moved(1000), here.moved(-1000)]) { camera = .region(region) }
        }
        .onDisappear { walking?.cancel() }
        .asksToKeepRoutes($waiting)
    }

    private var panel: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let problem { Problem(problem) }
            if points.count < 2 {
                Text("Tap the map where you start, and then where you go.")
            } else {
                HStack(spacing: 8) {
                    board("\(oneDecimal(line.metres)) km", .largeTitle)
                    if isWalking { ProgressView() }
                }
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { changes }
                VStack(spacing: 8) { changes }
            }
            RouteAction(title: String(localized: "Use this route"), isOff: points.count < 2 || isWalking) {
                model.keepingRoute($waiting) {
                    onUse(.drawn(points))
                    dismiss()
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .capsTextSize()
        .background(.bar)
    }

    @ViewBuilder private var changes: some View {
        Button { undo() } label: { Text("Undo").frame(maxWidth: .infinity) }.buttonStyle(.bordered).controlSize(.large).disabled(points.isEmpty || isWalking)
        Button { if let start = points.first { add(start) } } label: { Text("Back to the start").frame(maxWidth: .infinity) }
            .buttonStyle(.bordered).controlSize(.large)
            .disabled(points.count < 2 || points.last == points.first || points.count >= RunRoute.maxCorners || isWalking)
    }

    private func add(_ point: RoutePoint) {
        guard !isWalking, point != points.last else { return }
        guard points.count < RunRoute.maxCorners else { return problem = String(localized: "A drawn route has at most \(RunRoute.maxCorners) points.") }
        points.append(point)
        walk(isNew: true)
    }

    private func undo() {
        points.removeLast()
        walk(isNew: false)
    }

    /// The whole line again: the parts that were asked before are still in memory.
    private func walk(isNew: Bool) {
        (problem, isWalking) = (nil, true)
        let asked = points
        walking = Task {
            do {
                let found = try await KliftKit.line(of: .drawn(asked), walks: Routing.walks)
                if Task.isCancelled { return }
                line = found
            } catch {
                if Task.isCancelled { return }
                problem = error.localizedDescription
                if isNew { points.removeLast() }
            }
            isWalking = false
        }
    }
}

private extension RoutePoint {
    /// So many metres north and east.
    func moved(_ metres: Double) -> RoutePoint { RoutePoint(latitude + metres / 111_320, longitude + metres / 111_320) }
}
