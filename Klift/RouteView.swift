import KliftKit
import MapKit
import SwiftUI
import UniformTypeIdentifiers

/// The chip on a planned run under the week.
struct RouteChip: View {
    @Environment(AppModel.self) private var model
    let workout: PlannedWorkout

    var body: some View {
        if model.log?.knowsRoutes == true {
            Button(workout.routeTitle, systemImage: "map") { model.routing = workout }.buttonStyle(ChipButton()).disabled(model.isBusy)
        }
    }
}

/// The same in a "…" menu.
struct RouteMenuItem: View {
    @Environment(AppModel.self) private var model
    let workout: PlannedWorkout

    var body: some View {
        if workout.body.kind == .run, model.log?.knowsRoutes == true {
            Button(workout.routeTitle, systemImage: "map") { model.routing = workout }
        }
    }
}

private extension PlannedWorkout {
    var routeTitle: String { body.hasRoute == true ? String(localized: "See the route") : body.metresToSuggest != nil ? String(localized: "Suggest a route") : String(localized: "Add a route") }
}

/// A GPX file you chose, as a route. The message says what is wrong with one that can't be used.
func gpxRoute(_ file: URL) throws -> RunRoute {
    let isGuarded = file.startAccessingSecurityScopedResource()
    defer { if isGuarded { file.stopAccessingSecurityScopedResource() } }
    return .gpx(try GPXFile.read(try Data(contentsOf: file, options: .mappedIfSafe)))
}

let gpxTypes = [UTType(filenameExtension: "gpx"), .xml].compactMap(\.self)

/// The route of a planned run: the one it has, or a loop that starts and ends where you are (klift ADR 0078).
struct RouteView: View {
    private enum Screen: Equatable {
        case loading, kept, suggest, choosing, file, none
    }

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var textSize
    let workout: PlannedWorkout

    @State private var screen = Screen.loading
    /// The route that is kept, or the one of a file, and its line.
    @State private var route: RunRoute?
    @State private var shown: [RoutePoint] = []
    @State private var here: RoutePoint?
    /// Where the suggested loop starts when it isn't where you are.
    @State private var elsewhere: RoutePoint?
    @State private var loop: Loop?
    @State private var number = 0
    @State private var isLooking = false
    @State private var isSlow = false
    @State private var isNone = false
    @State private var problem: String?
    @State private var search: Task<Void, Never>?
    @State private var camera = MapCameraPosition.automatic
    @State private var middle: RoutePoint?
    @State private var cannotFind = false
    /// The map under the pin shows too much to mean a place: nothing is asked from a field the pin happens to be on.
    @State private var isTooWide = false
    @State private var isDrawing = false
    @State private var isImporting = false
    @State private var waiting: RouteWaiting?

    private var metres: Int? { workout.body.metresToSuggest }

    var body: some View {
        NavigationStack {
            content
                .safeAreaInset(edge: .bottom) { buttons.padding(.horizontal, 16).padding(.vertical, 8).capsTextSize().frame(maxWidth: .infinity).background(.bar) }
                .navigationTitle("Route")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
                    ToolbarItem(placement: .primaryAction) {
                        Menu("Other ways", systemImage: "ellipsis") {
                            Button("Draw it", systemImage: "hand.draw") { stop(); isDrawing = true }
                            Button("From a GPX file", systemImage: "doc") { stop(); isImporting = true }
                        }
                    }
                }
        }
        .task { await open() }
        .onDisappear { search?.cancel() }
        .onAppear { model.problem = nil }
        .sheet(isPresented: $isDrawing) {
            RouteDrawView { drawn in
                Task { if await model.keep(drawn, for: workout) { dismiss() } }
            }
        }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: gpxTypes) { result in
            do {
                let read = try gpxRoute(try result.get())
                (route, shown, screen, problem) = (read, read.points, .file, nil)
            } catch {
                problem = error.localizedDescription
            }
        }
        .asksToKeepRoutes($waiting)
    }

    // MARK: What is shown

    @ViewBuilder private var content: some View {
        if textSize.isAccessibilitySize {
            ScrollView {
                VStack(spacing: 0) {
                    map.frame(height: 260)
                    words
                }
            }
        } else {
            VStack(spacing: 0) {
                map.frame(maxHeight: .infinity)
                words
            }
        }
    }

    @ViewBuilder private var map: some View {
        switch screen {
        case .choosing:
            Map(position: $camera) { UserAnnotation() }
                .onMapCameraChange {
                    middle = RoutePoint($0.region.center.latitude, $0.region.center.longitude)
                    isTooWide = $0.region.span.latitudeDelta > 0.1
                }
                .overlay {
                    // the tip of the pin is in the middle of the map
                    Image(systemName: "mappin").font(.system(size: 40, weight: .bold)).foregroundStyle(.blue).offset(y: -20).allowsHitTesting(false).accessibilityHidden(true)
                }
                .accessibilityLabel("Move the map under the pin to where you want to start")
        case .suggest:
            // until there is a loop, the place it starts from: not a map of the whole country
            RouteMap(line: loop?.line ?? [elsewhere ?? here].compactMap(\.self), showsMe: WhereAmI.isAllowed)
        default:
            RouteMap(line: shown, showsMe: WhereAmI.isAllowed)
        }
    }

    private var toStart: String { isTooWide ? String(localized: "Zoom in to where you want to start.") : String(localized: "Move the map to where you want to start.") } // two keys

    private var words: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let problem = problem ?? model.problem { Problem(problem) }
            switch screen {
            case .loading:
                if problem == nil { HStack(spacing: 8) { ProgressView(); Text("Getting the route") } }
            case .kept, .file:
                if shown.count > 1 { board("\(oneDecimal(shown.metres)) km", .largeTitle) }
                if let here, let far = route?.startsFar(from: here) {
                    Text("This route starts \(oneDecimal(far)) km from here").fontWeight(.semibold)
                    if metres != nil { Button { suggest() } label: { Text("Suggest one from here").tappable() }.buttonStyle(.borderless) }
                }
            case .suggest:
                suggestion
            case .choosing:
                if cannotFind {
                    Text("Klift can't see where you are. \(toStart)")
                    if let settings = URL(string: UIApplication.openSettingsURLString) { Link(destination: settings) { Text("Open Settings").tappable() } }
                } else {
                    Text(toStart)
                }
            case .none:
                Text("Draw the route, or take one from a GPX file.")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
    }

    @ViewBuilder private var suggestion: some View {
        if isLooking {
            HStack(spacing: 8) {
                ProgressView()
                Text("Looking for a loop of about \(kilometres(metres ?? 0))")
            }
            if isSlow { Text("Still looking. Apple Maps allows only so many questions a minute.").foregroundStyle(Color.quiet) }
        } else if isNone {
            Text("No good loop of about \(kilometres(metres ?? 0)) from here. Draw one, or start somewhere else.")
        } else if let loop {
            board("\(oneDecimal(loop.metres)) km", .largeTitle)
            Text(elsewhere == nil ? "Starts and ends where you are" : "Starts and ends where you chose")
        }
        Note { Text("Look at the way before you go: the map doesn't know if it is lit, busy or closed.").font(.footnote) }
    }

    // MARK: The buttons, which stay where they are

    @ViewBuilder private var buttons: some View {
        switch screen {
        case .loading:
            if problem != nil { pair(String(localized: "Try again"), isOff: false) { Task { await open() } } second: { other(String(localized: "Take it off")) { takeOff() } } }
        case .kept:
            pair(nil, isOff: false) {} second: {
                other(String(localized: "Take it off")) { takeOff() }
                other(String(localized: "Another route")) { if metres != nil { suggest() } else { (screen, route, shown) = (.none, nil, []) } }
            }
        case .file:
            pair(String(localized: "Use this route"), isOff: false) { if let route { use(route) } } second: { EmptyView() }
        case .suggest:
            VStack(spacing: 4) {
                pair(String(localized: "Use this route"), isOff: loop == nil || isLooking) { if let loop { use(.suggested(loop.corners)) } }
                    second: { other(String(localized: "Another route")) { look() }.disabled(isLooking) }
                starts
            }
        case .choosing:
            pair(String(localized: "Start here"), isOff: middle == nil || isTooWide) {
                (elsewhere, loop, screen, number) = (middle, nil, .suggest, 0)
                look()
            } second: { EmptyView() }
        case .none:
            pair(String(localized: "Draw it"), isOff: false) { isDrawing = true } second: { other(String(localized: "From a GPX file")) { isImporting = true } }
        }
    }

    /// Where the loop starts: at a place you choose, and back to where you are. With very large text the second keeps its room, so nothing moves.
    @ViewBuilder private var starts: some View {
        let other = Button { choose(cannotFind: false) } label: { Text("Start somewhere else").tappable() }.buttonStyle(.borderless)
        let mine = Button {
            (elsewhere, loop, number) = (nil, nil, 0)
            look()
        } label: { Text("Start where you are").tappable() }
        .buttonStyle(.borderless)
        if textSize.isAccessibilitySize {
            VStack(spacing: 4) {
                other
                mine.opacity(elsewhere == nil ? 0 : 1).disabled(elsewhere == nil).accessibilityHidden(elsewhere == nil)
            }
        } else {
            HStack(spacing: 24) {
                other
                if elsewhere != nil { mine }
            }
        }
    }

    /// The red button and what is next to it; under each other with very large text.
    private func pair(_ main: String?, isOff: Bool, _ action: @escaping () -> Void, @ViewBuilder second: () -> some View) -> some View {
        let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            if let main {
                RouteAction(title: main, isOff: isOff || model.isBusy, action: action)
            }
            second()
        }
    }

    private func other(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).frame(maxWidth: .infinity) }.buttonStyle(.bordered).controlSize(.large).disabled(model.isBusy)
    }

    // MARK: What happens

    private func open() async {
        problem = nil
        guard workout.body.hasRoute == true else {
            if metres != nil { suggest() } else { screen = .none }
            return
        }
        screen = .loading
        do {
            guard let kept = try await model.route(ofPlanned: workout.id) else {
                if metres != nil { suggest() } else { screen = .none }
                return
            }
            let line = try await KliftKit.line(of: kept, walks: Routing.walks)
            (route, shown, screen) = (kept, line, .kept)
            // only if you allowed it before: this screen doesn't ask
            here = await WhereAmI.find(asking: false)
        } catch is CancellationError {
        } catch {
            problem = error.localizedDescription
        }
    }

    private func suggest() {
        (screen, route, shown, problem) = (.suggest, nil, [], nil)
        look()
    }

    private func stop() {
        search?.cancel()
        (isLooking, isSlow) = (false, false)
    }

    private func choose(cannotFind: Bool) {
        stop()
        let from = elsewhere ?? loop?.corners.first ?? here
        camera = from.flatMap { MKCoordinateRegion(around: [$0]) }.map(MapCameraPosition.region) ?? .automatic
        (self.cannotFind, middle, screen, problem) = (cannotFind, nil, .choosing, nil)
        isTooWide = from == nil
    }

    /// The next loop, from the pin or from where you are now.
    private func look() {
        guard let metres else { return }
        search?.cancel()
        (isLooking, isSlow, isNone, problem) = (true, false, false, nil)
        search = Task {
            let start: RoutePoint
            if let elsewhere {
                start = elsewhere
            } else {
                let found = await WhereAmI.find(asking: true)
                if Task.isCancelled { return }
                guard let found else { return choose(cannotFind: true) }
                (here, start, cannotFind) = (found, found, false)
            }
            let slow = Task {
                try? await Task.sleep(for: .seconds(20))
                if !Task.isCancelled { isSlow = true }
            }
            defer { slow.cancel() }
            do {
                let found = try await LoopFinder(walks: Routing.walks).loop(from: start, metres: metres, try: number)
                if Task.isCancelled { return }
                number = found?.next ?? number + LoopFinder.headings
                (loop, isNone) = (found, found == nil)
            } catch {
                if Task.isCancelled { return }
                problem = error.localizedDescription
            }
            (isLooking, isSlow) = (false, false)
        }
    }

    private func use(_ route: RunRoute) {
        model.keepingRoute($waiting) { Task { if await model.keep(route, for: workout) { dismiss() } } }
    }

    private func takeOff() {
        Task { if await model.keep(.takenOff, for: workout) { dismiss() } }
    }
}

private extension View {
    /// The label of a button that is only words: as high as a finger.
    func tappable() -> some View { frame(minHeight: 44).contentShape(.rect) }
}
