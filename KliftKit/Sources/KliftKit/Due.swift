import Foundation

/// Which muscles had little work lately, and what you already have that works them (klift ADR 0031).
public struct DueMuscles: Sendable {
    public struct Suggestion: Sendable {
        public enum Source: Equatable, Sendable { case session(TrainingSession), routine(Routine) }
        public let source: Source
        /// The due muscles it works, most first.
        public let works: [Muscle]
        public var name: String { switch source { case .session(let session): session.name; case .routine(let routine): routine.name } }
    }

    /// The last 7 days.
    public let week: MuscleWork
    /// At most three, the least worked first. Only muscles trained in the last six weeks: one you never train is a choice.
    public let muscles: [Muscle]
    public let suggestion: Suggestion?

    public init(_ log: Log, now: Date) {
        week = MuscleWork(log, days: 7, until: now)
        let lately = MuscleWork(log, days: 42, until: now), sets = week.sets
        // Ties: the one that usually gets more work comes first.
        muscles = Array(Muscle.allCases.filter { lately.sets[$0] != nil && sets[$0] ?? 0 < MuscleWork.weeklyTarget / 2 }
            .sorted { (sets[$0] ?? 0, -(lately.sets[$0] ?? 0), $0.rawValue) < (sets[$1] ?? 0, -(lately.sets[$1] ?? 0), $1.rawValue) }.prefix(3))

        let due = muscles
        func works(_ done: [WorkedMuscles]) -> [(muscle: Muscle, points: Double)] {
            return due.map { muscle in
                (muscle, done.reduce(0) { $0 + ($1.primaryMuscles.contains(muscle.rawValue) ? 1 : $1.secondaryMuscles.contains(muscle.rawValue) ? 0.5 : 0) })
            }.filter { $0.points > 0 }.sorted { $0.points > $1.points }
        }
        let sessions = log.repeatable(at: now, limit: .max).map { ($0.name, Suggestion.Source.session($0), Set(log.entries(in: $0.id).map(\.exercise.id)).compactMap(log.exercise).map(\.muscles)) } // starting it again plans its lifts only
        let routines = log.routines.map { ($0.name, Suggestion.Source.routine($0), Set($0.items.compactMap(\.exerciseId)).compactMap(log.exercise).map(\.muscles) + Set($0.items.compactMap(\.wodId)).compactMap(log.wod).map(\.muscles)) }
        var best: (rank: (Int, Double), suggestion: Suggestion)?
        for (_, source, muscles) in routines + sessions { // sessions come oldest first: on a tie, the one done longest ago
            // More of the due muscles first, then how much it works them
            let found = works(muscles), rank = (found.count, found.reduce(0) { $0 + $1.points })
            if rank > best?.rank ?? (0, 0) { best = (rank, Suggestion(source: source, works: found.map(\.muscle))) }
        }
        suggestion = best?.suggestion
    }
}

extension Log {
    /// Sets a week for one muscle, oldest first: this last 7 days, the 7 before, and so on.
    public func weeks(of muscle: Muscle, count: Int = 8, now: Date) -> [(end: String, sets: Double)] {
        (0..<count).reversed().map { back in
            let end = gregorian.date(byAdding: .day, value: -7 * back, to: now) ?? now
            return (calendarDay(end), MuscleWork(self, days: 7, until: end).sets[muscle] ?? 0)
        }
    }

    /// Exercises that mainly work this muscle, the ones you use most first.
    public func exercises(for muscle: Muscle) -> [Exercise] {
        let uses = Dictionary(entries.map { ($0.exercise.id, 1) }, uniquingKeysWith: +)
        return exercises.filter { $0.primaryMuscles.contains(muscle.rawValue) }
            .sorted { (-(uses[$0.id] ?? 0), $0.name) < (-(uses[$1.id] ?? 0), $1.name) }
    }

    /// What a routine plans, in order.
    public func plan(of routine: Routine) -> [PlanItem] {
        routine.items.compactMap { item in
            if let id = item.exerciseId { .lift(exercise: id, lines: item.sets) } else { item.wodId.map(PlanItem.wod) }
        }
    }
}

/// "Chest", "Chest and triceps", "Chest, side delts and triceps"
public func list(_ muscles: [Muscle]) -> String {
    let names = muscles.enumerated().map { $0.offset == 0 ? $0.element.name : $0.element.name.lowercased() }
    guard let last = names.last, names.count > 1 else { return names.first ?? "" }
    return names.dropLast().joined(separator: ", ") + " and " + last
}
