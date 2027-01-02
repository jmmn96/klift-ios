import KliftKit
import SwiftUI

/// What the run editor has open for the route, and what it says about it.
struct RouteEditing {
    enum Step: Identifiable {
        case draw, large([RoutePoint])
        var id: Int { if case .draw = self { 0 } else { 1 } }
    }
    var step: Step?
    var isImporting = false
    var note: String?
    var waiting: RouteWaiting?
}

/// "Route" in the form of a run: the one it has, or the ways to give it one.
struct RunRouteSection: View {
    @Environment(AppModel.self) private var model
    let draft: RunDraft
    @Binding var editing: RouteEditing
    /// The route of a saved run, which isn't in the draft.
    @State private var kept: RunRoute?
    @State private var line: [RoutePoint] = []
    @State private var isReading = false

    private var run: Run? { draft.runId.flatMap { id in model.log?.run(id) } }
    private var hasKept: Bool { draft.route == nil && run?.hasRoute == true }
    private var route: RunRoute? { draft.route.map { $0.points.isEmpty ? nil : $0 } ?? (hasKept ? kept : nil) }

    var body: some View {
        if model.log?.knowsRoutes == true {
            Section(titled: String(localized: "Route")) {
                if route != nil || hasKept {
                    if line.count > 1 {
                        Button { editing.step = .large(line) } label: { RouteMap(line: line, isLive: false).frame(height: 160).clipShape(.rect(cornerRadius: 10)).allowsHitTesting(false) }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Map of the route")
                            .accessibilityHint("Opens it large")
                    }
                    Button("Take it off", role: .destructive) {
                        (editing.note, line) = (nil, [])
                        model.runDraft?.route = run?.hasRoute == true ? .takenOff : nil
                    }
                } else {
                    Menu {
                        Button("From a GPX file", systemImage: "doc") { add { editing.isImporting = true } }
                        Button("Draw it", systemImage: "hand.draw") { add { editing.step = .draw } }
                        if run?.source == "health", Health.isAvailable { Button("From Apple Health", systemImage: "heart") { add { Task { await readHealth() } } } }
                    } label: {
                        // over the width of the row: a menu only opens where its label is
                        Label("Add a route", systemImage: "map").frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
                    }
                    .disabled(isReading)
                }
                if isReading { ProgressView() }
                if let note = editing.note { Text(note).foregroundStyle(Color.quiet) }
            }
            .task(id: draft.plannedId) { await model.bringRoute() }
            .task(id: draft.runId) {
                guard hasKept, let id = draft.runId else { return }
                do { kept = try await model.route(ofRun: id) } catch { editing.note = String(localized: "The route couldn't be loaded.") }
            }
            .task(id: route) {
                guard let route else { return line = [] }
                do { line = try await KliftKit.line(of: route, walks: Routing.walks) } catch {
                    if !Task.isCancelled { editing.note = String(localized: "The route couldn't be shown: \(error.localizedDescription)") }
                }
            }
        }
    }

    /// The keyboard goes first: it would come back over the route, or over why there is none.
    private func add(_ way: () -> Void) {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        way()
    }

    private func readHealth() async {
        (editing.note, isReading) = (nil, true)
        defer { isReading = false }
        do {
            try await Health.ask(routes: true)
        } catch {
            return editing.note = String(localized: "Apple Health can't be used: \(error.localizedDescription)")
        }
        guard let found = await model.healthRoute(run?.externalId) else { return editing.note = String(localized: "Apple Health has no route for this run.") }
        model.keepingRoute($editing.waiting) { model.runDraft?.route = found }
    }
}

extension View {
    /// On the whole editor and not on a row of the form, which iOS may make again.
    func routeSheets(_ editing: Binding<RouteEditing>) -> some View { modifier(RouteSheets(editing: editing)) }
}

private struct RouteSheets: ViewModifier {
    @Environment(AppModel.self) private var model
    @Binding var editing: RouteEditing

    func body(content: Content) -> some View {
        content
            .sheet(item: $editing.step) { step in
                switch step {
                case .draw: RouteDrawView { model.runDraft?.route = $0 }
                case .large(let line): LargeRouteView(line: line)
                }
            }
            .fileImporter(isPresented: $editing.isImporting, allowedContentTypes: gpxTypes) { result in
                editing.note = nil
                do {
                    let read = try gpxRoute(try result.get())
                    model.keepingRoute($editing.waiting) { model.runDraft?.route = read }
                } catch {
                    editing.note = error.localizedDescription
                }
            }
            .asksToKeepRoutes($editing.waiting)
    }
}

private struct LargeRouteView: View {
    @Environment(\.dismiss) private var dismiss
    let line: [RoutePoint]

    var body: some View {
        NavigationStack {
            RouteMap(line: line, showsMe: WhereAmI.isAllowed)
                .navigationTitle("\(oneDecimal(line.metres)) km")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

/// In Settings, under the other switches of Apple Health.
struct RouteSwitch: View {
    @Environment(AppModel.self) private var model
    @State private var waiting: RouteWaiting?

    var body: some View {
        if model.log?.knowsRoutes == true, model.log?.showsRuns == true {
            Toggle("Routes of your runs", isOn: Binding { model.readsRoutes } set: { on in
                if on { model.keepingRoute($waiting) { Task { await model.setReadsRoutes(true) } } } else { Task { await model.setReadsRoutes(false) } }
            })
            .disabled(model.isReadingHealth || !model.readsHealth)
            .asksToKeepRoutes($waiting)
        }
    }
}
