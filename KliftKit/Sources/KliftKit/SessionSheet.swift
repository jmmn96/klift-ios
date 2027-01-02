import Foundation

/// The lifts of the open session as they stand on this phone (klift ADR 0069): the session is one list of them. It is kept on the phone, so what is
/// typed or ticked and not sent yet survives everything. The server gets a lift later, from `Unsent`.
public struct SessionSheet: Codable, Equatable, Sendable {
    public struct Lift: Codable, Equatable, Identifiable, Sendable {
        /// Stays the same when the server gives the lift its own id.
        public let id: UUID
        public var draft: LiftDraft
        /// The set that was a new best when it was ticked, for the three lights.
        public var record: UUID?

        init(_ id: UUID, _ draft: LiftDraft) {
            (self.id, self.draft) = (id, draft)
            self.draft.liftId = id
        }

        /// Every set is ticked.
        public var isComplete: Bool { draft.next == nil }
    }

    public let sessionId: UUID
    public private(set) var lifts: [Lift] = []
    /// The lift last ticked or typed in.
    public private(set) var touched: UUID?
    public private(set) var touchedAt: Date?

    /// What is logged in the session, then what its plan still has. WODs stay in `Plan`.
    public init(_ session: TrainingSession, items: [PlanItem], in log: Log, unsent: [Unsent] = []) {
        sessionId = session.id
        lifts = log.entries(in: session.id).map { lift(of: $0, unsent) }
        for step in Plan(sessionId: session.id, items: items).steps(in: log) {
            if case .lift(let id, let lines) = step.item, let exercise = log.exercise(id) { lifts.append(Lift(UUID(), log.planned(exercise, lines: lines, in: session))) }
        }
    }

    /// An entry of the log as a lift. One that is still waiting to be sent is in the log with its own id: it keeps the draft that waits.
    private func lift(of entry: Entry, _ unsent: [Unsent]) -> Lift {
        if let waiting = unsent.first(where: { $0.id == entry.id })?.draft, waiting.entryId == nil { return Lift(entry.id, waiting) }
        return Lift(entry.id, LiftDraft(done: entry, in: sessionId))
    }

    public func lift(_ id: UUID) -> Lift? { lifts.first { $0.id == id } }

    /// Follows the log: what was deleted or logged elsewhere. A lift that is only here stays.
    public mutating func match(_ log: Log, unsent: [Unsent] = []) {
        let waiting = Set(unsent.compactMap { $0.draft == nil ? nil : $0.id }), entries = log.entries(in: sessionId)
        let local = waiting.union(lifts.map(\.id)), queuedEntries = Set(unsent.compactMap { $0.draft?.entryId })
        lifts.removeAll { lift in
            guard let id = lift.draft.entryId, !waiting.contains(lift.id), !queuedEntries.contains(id) else { return false }
            return !entries.contains { $0.id == id }
        }
        var taken = Set<UUID>()
        for i in lifts.indices {
            if let id = lifts[i].draft.entryId {
                taken.insert(id)
                // Changed on another device, and nothing here is waiting for the server: theirs
                let draft = lifts[i].draft
                if !waiting.contains(lifts[i].id), !queuedEntries.contains(id), !draft.needsSending, draft.problem == nil,
                   let entry = entries.first(where: { $0.id == id }), draft.differs(from: entry) {
                    lifts[i] = Lift(lifts[i].id, LiftDraft(done: entry, in: sessionId))
                }
            } else if let arrived = log.landed(lifts[i].draft, excluding: local) {
                taken.insert(arrived.id) // it was sent, and its answer got lost
            }
            taken.insert(lifts[i].id)
        }
        // Also what was sent and not confirmed, by the editor or before the app was closed
        for item in unsent where item.draft?.sessionId == sessionId {
            if let draft = item.draft, let arrived = log.landed(draft, excluding: local) { taken.insert(arrived.id) }
        }
        for entry in entries where !taken.contains(entry.id) { lifts.append(lift(of: entry, unsent)) }
    }

    // MARK: What you do with it

    /// The server has this lift now.
    public mutating func saved(_ id: UUID, as entry: Entry) {
        if let i = lifts.firstIndex(where: { $0.id == id }) { lifts[i].draft.saved(as: entry) }
    }

    /// The lift an older version of the app was logging in its own screen comes into the list.
    public mutating func adopt(_ draft: LiftDraft, in log: Log) {
        guard let exercise = draft.exercise, draft.entryId == nil else { return }
        let lift = Lift(UUID(), draft)
        // It was tried, and arrived: that entry is this lift. Else it takes the place of the same lift still to do
        let arrived = log.landed(draft, excluding: [])
        if let i = lifts.firstIndex(where: { arrived != nil && $0.draft.entryId == arrived?.id })
            ?? lifts.firstIndex(where: { $0.draft.entryId == nil && $0.draft.exercise?.id == exercise.id && !$0.draft.sets.contains(where: \.isDone) }) {
            lifts[i] = lift
        } else {
            lifts.append(lift)
        }
        touched = lift.id
    }

    public mutating func edit(_ id: UUID, now: Date = .now, _ change: (inout LiftDraft) -> Void) {
        guard let i = lifts.firstIndex(where: { $0.id == id }) else { return }
        let before = lifts[i].draft
        change(&lifts[i].draft)
        if lifts[i].draft != before { (touched, touchedAt) = (id, now) }
    }

    @discardableResult
    public mutating func add(_ exercise: Exercise, in log: Log) -> UUID? {
        guard let session = log.session(sessionId) else { return nil }
        var draft = LiftDraft(sessionId: sessionId)
        log.pick(exercise, in: &draft, on: session.performedOn)
        let lift = Lift(UUID(), draft)
        lifts.append(lift)
        return lift.id
    }

    public mutating func change(_ exercise: Exercise, of id: UUID, in log: Log) {
        guard let session = log.session(sessionId), let i = lifts.firstIndex(where: { $0.id == id }) else { return }
        log.pick(exercise, in: &lifts[i].draft, on: session.performedOn)
        lifts[i].record = nil
    }

    public mutating func remove(_ id: UUID) {
        lifts.removeAll { $0.id == id }
        if touched == id { touched = nil }
    }

    /// One more, like the last. Nobody did it yet, so it is a suggestion until it is ticked or typed in.
    public mutating func addSet(to id: UUID, now: Date = .now) {
        edit(id, now: now) { draft in
            draft.addSet()
            if !draft.sets[draft.sets.count - 1].reps.isEmpty { draft.sets[draft.sets.count - 1].isSuggested = true }
        }
    }

    /// Ticks a set, or takes the tick away. A tick that is a new best lights the lamps at that set.
    public mutating func toggleDone(_ set: UUID, of id: UUID, in log: Log?, now: Date = .now) {
        edit(id, now: now) { $0.toggleDone(set) }
        guard let i = lifts.firstIndex(where: { $0.id == id }), let ticked = lifts[i].draft.sets.first(where: { $0.id == set }) else { return }
        if !ticked.isDone {
            if lifts[i].record == set { lifts[i].record = nil }
        } else if let log, isBest(ticked, of: lifts[i], in: log, now: now) {
            lifts[i].record = set
        }
    }

    /// Better than the log and than the sets done before it in this session. The same rules as after saving (klift ADR 0022).
    private func isBest(_ set: DraftSet, of lift: Lift, in log: Log, now: Date) -> Bool {
        guard let exercise = lift.draft.exercise, var before = log.bests[exercise.id], !before.isEmpty else { return false }
        let done = lifts.filter { $0.draft.exercise?.id == exercise.id }.flatMap(\.draft.sets).filter { $0.isDone && $0.id != set.id }
        before.add(done.map(\.asDone), on: calendarDay(now))
        return before.record(in: [set.asDone]) != nil
    }

    // MARK: Where you are

    /// The next set to do: in the lift you are at, else in the next one, else the first that was skipped.
    public var current: (lift: Lift, number: Int, set: DraftSet)? {
        let start = lifts.firstIndex { $0.id == touched } ?? 0
        for lift in lifts[start...] + lifts[..<start] {
            if let next = lift.draft.next { return (lift, next.number, next.set) }
        }
        return nil
    }

    /// The lift to go to when this one gets done.
    public func unfinished(after id: UUID) -> UUID? {
        guard let i = lifts.firstIndex(where: { $0.id == id }) else { return nil }
        return (lifts[(i + 1)...] + lifts[..<i]).first { !$0.isComplete }?.id
    }

    // MARK: One set at a time (klift ADR 0072)

    /// The lift to open with: the one you are at while it has sets to do, else where the next set is. All done: the one you were at.
    public var opening: UUID? {
        let at = touched.flatMap(lift)
        if let at, !at.isComplete { return at.id }
        return current?.lift.id ?? at?.id ?? lifts.last?.id
    }

    /// The lift on screen. The view holds on to one, so that a finished lift stays until you go on; one that is gone is let go.
    public func shown(_ held: UUID?) -> Lift? { held.flatMap(lift) ?? opening.flatMap(lift) }

    /// What comes after a finished lift: a lift with sets to do, then a WOD of the plan.
    public func next(after id: UUID?, wods: [Int] = []) -> NextUp {
        if let lift = id.flatMap(unfinished(after:)) ?? lifts.first(where: { $0.id != id && !$0.isComplete })?.id { return .lift(lift) }
        return wods.first.map(NextUp.wod) ?? .finish
    }

    /// One step back from a set: the set before it, and from the first one the lift before. Without a set it is the lift before.
    public func back(from set: UUID?, of id: UUID) -> SessionStep? { step(-1, from: set, of: id) }

    /// One step on, done or not. Nil at the end of the session.
    public func forward(from set: UUID?, of id: UUID) -> SessionStep? { step(1, from: set, of: id) }

    private func step(_ by: Int, from set: UUID?, of id: UUID) -> SessionStep? {
        guard let at = lifts.firstIndex(where: { $0.id == id }) else { return nil }
        let sets = lifts[at].draft.sets
        if let i = sets.firstIndex(where: { $0.id == set }), sets.indices.contains(i + by) { return .set(sets[i + by].id, number: i + by + 1) }
        guard lifts.indices.contains(at + by) else { return nil }
        return .lift(lifts[at + by].id, name: lifts[at + by].draft.exercise?.shownName ?? "")
    }

    /// The whole session at a glance: the lifts, then the WODs, those with a result first. `results` and `wods` are their names.
    public func marks(results: [String] = [], wods: [String] = []) -> [SessionMark] {
        lifts.map { SessionMark(id: $0.id.uuidString, name: $0.draft.exercise?.shownName ?? "", lift: $0.id, sets: $0.draft.sets.map(\.isDone)) }
            + results.enumerated().map { SessionMark(id: "result \($0.offset)", name: $0.element, lift: nil, sets: [true]) }
            + wods.enumerated().map { SessionMark(id: "wod \($0.offset)", name: $0.element, lift: nil, sets: [false]) }
    }

    /// The lifts the server should get now: done, or left for another one, or on the server already. `queued` are on their way.
    public func toSend(all: Bool = false, queued: Set<UUID> = []) -> [Lift] {
        lifts.filter { lift in
            lift.draft.needsSending && (all || lift.draft.entryId != nil || queued.contains(lift.id) || lift.isComplete
                || lift.id != touched && lift.draft.sets.contains(where: \.isDone))
        }
    }

    /// Working sets.
    public var progress: (done: Int, planned: Int) {
        let work = lifts.flatMap(\.draft.sets).filter { !$0.isWarmup }
        return (work.count(where: \.isDone), work.count)
    }

    public var setsNotDone: Int { lifts.flatMap(\.draft.sets).count { !$0.isDone } }

    /// It has to be put right before the session can be finished.
    public var firstProblem: Lift? { lifts.first { $0.draft.problem != nil } }

    /// What the lock screen shows. Nil when every set is done.
    public func status(rest: (Exercise) -> Int) -> LiftStatus? {
        guard let lift = current?.lift, let exercise = lift.draft.exercise else { return nil }
        return lift.draft.status(rest: rest(exercise))
    }
}

public enum NextUp: Equatable, Sendable {
    case lift(UUID), wod(Int), finish
}

/// Where a step back or on leads in the one-set view: another set of the same lift, or another lift.
public enum SessionStep: Equatable, Sendable {
    case set(UUID, number: Int), lift(UUID, name: String)
}

/// One lift or WOD at the top of the one-set view, with a line for each set.
public struct SessionMark: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    /// The lift it opens. Nil for a WOD.
    public let lift: UUID?
    /// One for each set: is it done?
    public let sets: [Bool]
}

extension DraftSet {
    var asDone: LiftSet { LiftSet(weightKg: parseNumber(weight) ?? 0, reps: Int((parseNumber(reps) ?? 0).rounded()), rpe: nil, side: side, isWarmup: isWarmup) }
}
