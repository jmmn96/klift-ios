import Foundation

/// "3 sets of 5 at 100 kg". Without a weight, it comes from last time (klift ADR 0024).
public struct PlannedSets: Codable, Equatable, Sendable {
    public var sets: Int
    public var reps: Int
    public var weightKg: Double?
    public var isWarmup: Bool

    public var text: String {
        "\(sets) × \(reps)" + (weightKg.map { " at \(plain($0)) kg" } ?? "") + (isWarmup ? " warm-up" : "")
    }
}

extension [PlannedSets] {
    /// The same rules as `planSets` in `web/routine.js`. A line without a weight takes it from last time: the first
    /// working set from the first working set, and so on; past the end, from the last one. Warm-ups the same way.
    /// A working set only when it had about as many reps: no more than 2 fewer.
    /// One-sided lifts get a left and a right set, unless last time was logged without sides.
    func sets(for exercise: Exercise, lastTime: [LiftSet]) -> [DraftSet] {
        let hasSides = exercise.unilateral && (lastTime.isEmpty || lastTime.contains { $0.side != nil })
        var seen = [true: 0, false: 0], result: [DraftSet] = []
        for line in self {
            let from = lastTime.filter { $0.isWarmup == line.isWarmup && (!hasSides || $0.side != .right) }
            for _ in 0..<line.sets {
                let n = seen[line.isWarmup]!
                seen[line.isWarmup] = n + 1
                let last = from.isEmpty ? nil : from[Swift.min(n, from.count - 1)]
                // 120 kg × 3 says nothing about 10 reps: then the weight stays empty (klift ADR 0047)
                let follows = last.map { line.isWarmup || $0.reps >= line.reps - 2 } ?? false
                let weight = line.weightKg ?? (follows ? last!.weightKg : 0)
                for side in hasSides ? [Side.left, .right] : [nil] {
                    var set = DraftSet(LiftSet(weightKg: weight, reps: line.reps, rpe: nil, side: side, isWarmup: line.isWarmup))
                    set.isSuggested = true
                    result.append(set)
                }
            }
        }
        return result
    }
}

public enum PlanItem: Codable, Equatable, Sendable {
    case lift(exercise: Int, lines: [PlannedSets]) // no lines: the sets from last time
    case wod(Int)
}

/// What is still to do in a session started from a routine or by Repeat. It stays on this phone and is
/// never saved as training (klift ADR 0021).
public struct Plan: Codable, Equatable, Sendable {
    public struct Step: Equatable, Sendable, Identifiable { public let id: Int; public let item: PlanItem }

    public let sessionId: UUID
    public private(set) var items: [PlanItem]

    public init(sessionId: UUID, items: [PlanItem]) { (self.sessionId, self.items) = (sessionId, items) }

    public mutating func skip(_ step: Step) {
        if items.indices.contains(step.id), items[step.id] == step.item { items.remove(at: step.id) }
    }

    /// An item is done when the session has its lift or WOD. Twice in the plan needs it twice.
    public func steps(in log: Log) -> [Step] {
        var lifts = Dictionary(log.entries(in: sessionId).map { ($0.exercise.id, 1) }, uniquingKeysWith: +)
        var wods = Dictionary(log.results(in: sessionId).compactMap { $0.wodId.map { ($0, 1) } }, uniquingKeysWith: +)
        return items.enumerated().compactMap { index, item in
            switch item {
            case .lift(let id, _):
                if let n = lifts[id], n > 0 { lifts[id] = n - 1; return nil }
                guard log.exercise(id) != nil else { return nil }
            case .wod(let id):
                if let n = wods[id], n > 0 { wods[id] = n - 1; return nil }
                guard log.wod(id) != nil else { return nil }
            }
            return Step(id: index, item: item)
        }
    }
}

extension Log {
    /// The sets that logging this planned lift would fill in. Nothing here is done yet.
    public func plannedSets(_ exercise: Exercise, lines: [PlannedSets], in session: TrainingSession) -> [(weight: Double, reps: Int, isWarmup: Bool)] {
        var draft = LiftDraft(sessionId: session.id)
        draft.pick(exercise, lastTime: lastTime(exercise.id, before: session), planned: lines)
        return draft.sets.compactMap { set in parseNumber(set.reps).map { (parseNumber(set.weight) ?? 0, Int($0), set.isWarmup) } }
    }

    /// The lifts of a session, each once, in order: what Repeat plans.
    public func planToRepeat(_ session: UUID) -> [PlanItem] {
        var seen = Set<Int>()
        return entries(in: session).map(\.exercise.id).filter { seen.insert($0).inserted && exercise($0) != nil }
            .map { .lift(exercise: $0, lines: []) }
    }

    /// Named sessions of the last six weeks, the one done longest ago first: the likely next ones.
    public func repeatable(at now: Date, limit: Int = 2) -> [TrainingSession] {
        let from = calendarDay(now, addingDays: -42)
        var seen = Set(routines.map { Self.normal($0.name) })
        return latestSessions.filter { session in
            let name = Self.normal(session.title)
            return session.performedOn >= from && !name.isEmpty && !planToRepeat(session.id).isEmpty && seen.insert(name).inserted
        }.suffix(limit).reversed()
    }
}
