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
    /// The lifts of a session, each once, in order: what Repeat plans.
    public func planToRepeat(_ session: UUID) -> [PlanItem] {
        var seen = Set<Int>()
        return entries(in: session).map(\.exercise.id).filter { seen.insert($0).inserted && exercise($0) != nil }
            .map { .lift(exercise: $0, lines: []) }
    }

    /// Named sessions of the last six weeks, the one done longest ago first: the likely next ones.
    public func repeatable(at now: Date) -> [TrainingSession] {
        let from = calendarDay(now, addingDays: -42)
        var seen = Set(routines.map { Self.normal($0.name) })
        return latestSessions.filter { session in
            let name = Self.normal(session.title)
            return session.performedOn >= from && !name.isEmpty && !planToRepeat(session.id).isEmpty && seen.insert(name).inserted
        }.suffix(2).reversed()
    }
}
