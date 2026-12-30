import Foundation

/// What the main button does when every set of a lift is done (klift ADR 0067).
public enum AfterLift: Equatable, Sendable {
    /// Save it and open what the plan has next.
    case next(Plan.Step)
    /// It was the last of the plan: save it and finish the session.
    case finish
    /// No plan, or a lift you added yourself after it: save it, and the session waits.
    case back
}

/// One lift or WOD of the session as marks at the top, one for each set.
public struct SessionMark: Identifiable, Equatable, Sendable {
    public let id: Int
    public let name: String
    public let done: Int
    public let total: Int
    /// The lift you are logging. Its marks open its sets.
    public let isCurrent: Bool
}

extension Log {
    /// After the lift being logged, which is not in the log yet.
    public func after(_ draft: LiftDraft, plan: Plan?) -> AfterLift {
        guard draft.entryId == nil, let plan, plan.sessionId == draft.sessionId, !plan.items.isEmpty else { return .back }
        var steps = plan.steps(in: self)
        guard let own = steps.firstIndex(where: { $0.isLift(draft.exercise?.id) }) else { return steps.first.map(AfterLift.next) ?? .back }
        steps.remove(at: own)
        return steps.first.map(AfterLift.next) ?? .finish
    }

    /// What is done, then the lift in hand, then what is still to do. Warm-ups have a mark too: they are sets you do.
    public func marks(for draft: LiftDraft, plan: Plan?) -> [SessionMark] {
        guard let session = session(draft.sessionId) else { return [] }
        var steps = plan?.sessionId == session.id ? plan?.steps(in: self) ?? [] : []
        if let own = steps.firstIndex(where: { $0.isLift(draft.exercise?.id) }) { steps.remove(at: own) }
        var all = entries(in: session.id).filter { $0.id != draft.entryId }.map { ($0.exercise.name, $0.sets.count, $0.sets.count, false) }
        all += results(in: session.id).map { ($0.title, 1, 1, false) }
        all.append((draft.exercise?.name ?? "", draft.sets.count(where: \.isDone), draft.sets.count, true))
        for step in steps {
            switch step.item {
            case .lift(let id, let lines): if let exercise = exercise(id) { all.append((exercise.name, 0, max(1, plannedSets(exercise, lines: lines, in: session).count), false)) }
            case .wod(let id): if let wod = wod(id) { all.append((wod.name, 0, 1, false)) }
            }
        }
        return all.enumerated().map { SessionMark(id: $0.offset, name: $0.element.0, done: $0.element.1, total: $0.element.2, isCurrent: $0.element.3) }
    }

    /// Is the set just done a new record, better than the log and than the sets before it? The same rules as after saving (klift ADR 0022).
    public func isRecord(lastSetOf draft: LiftDraft) -> Bool {
        guard draft.entryId == nil, let exercise = draft.exercise, var before = bests[exercise.id], !before.isEmpty else { return false }
        let done = draft.sets.filter(\.isDone).map(\.asDone)
        guard let last = done.last else { return false }
        before.add(Array(done.dropLast()), on: calendarDay(.now))
        return before.record(in: [last]) != nil
    }

    /// Is any set that was done here a new record?
    public func isRecord(_ draft: LiftDraft) -> Bool {
        guard draft.entryId == nil, let exercise = draft.exercise, let before = bests[exercise.id] else { return false }
        return before.record(in: draft.sets.filter(\.isDone).map(\.asDone)) != nil
    }
}

extension Plan.Step {
    func isLift(_ exercise: Int?) -> Bool { if case .lift(let id, _) = item { id == exercise } else { false } }
}

extension DraftSet {
    fileprivate var asDone: LiftSet { LiftSet(weightKg: parseNumber(weight) ?? 0, reps: Int((parseNumber(reps) ?? 0).rounded()), rpe: nil, side: side, isWarmup: isWarmup) }
}
