import Foundation
import KliftKit

/// What the screens of a route ask the server and Apple Health (klift ADR 0078).
extension AppModel {
    func route(ofPlanned id: UUID) async throws -> RunRoute? { try await api.route(ofPlanned: id) }
    func route(ofRun id: UUID) async throws -> RunRoute? { try await api.route(of: id) }

    /// Keeps a route with a planned run, or takes it off with `RunRoute.takenOff`.
    func keep(_ route: RunRoute, for workout: PlannedWorkout) async -> Bool {
        var plan = log?.planned.first { $0.id == workout.id }?.body ?? workout.body
        plan.route = route
        return await save(plan, id: workout.id)
    }

    /// The route that a change of a planned run makes the server drop, so that Undo can send it back.
    func routeLost(_ workout: PlannedWorkout, changedTo plan: PlannedBody) async -> RunRoute? {
        let before = workout.body
        guard before.hasRoute == true, plan.distanceM != before.distanceM || plan.runKind != before.runKind else { return nil }
        return try? await api.route(ofPlanned: workout.id)
    }

    /// The run being typed is a planned run with a route that is not in the form yet.
    var awaitsRoute: Bool {
        guard let draft = runDraft, draft.runId == nil, draft.route == nil, !draft.hasBrought, let id = draft.plannedId else { return false }
        return log?.planned.first { $0.id == id }?.body.hasRoute == true
    }

    /// Fetches it: when the form opens, and again at Save if that failed.
    func bringRoute() async {
        guard awaitsRoute, log?.needsToAgreeToRoutes == false, let id = runDraft?.plannedId else { return }
        guard let route = try? await api.route(ofPlanned: id), awaitsRoute, runDraft?.plannedId == id else { return }
        runDraft?.bring(route)
    }

    /// The line of a run in Apple Health. Nil when it has none, or it can't be read: then nothing is wrong.
    func healthRoute(_ externalId: String?) async -> RunRoute? {
        guard let id = externalId.flatMap(UUID.init), let line = try? await Health.route(of: id), line.count >= 2 else { return nil }
        return .health(line)
    }

    /// With the version of the notice that the log gave. When the server refuses, the log is loaded again: the notice changed.
    func agreeToRoutes() async -> Bool {
        guard let version = log?.consent?.version else { return false }
        if await run({ self.put(try await self.api.agree(version: version)) }) { return true }
        let refusal = problem
        await load()
        problem = refusal
        return false
    }
}
