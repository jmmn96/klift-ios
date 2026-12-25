import Foundation

/// How a record moved: real lifts only (klift ADR 0005 and 0044).
public struct RecordChange: Equatable, Sendable {
    /// In kg, or in reps for a lift without weight. 0 when the record is still the same.
    public let gain: Double
    public let isReps: Bool
    /// In seconds, for a lift that is counted in them.
    public var isSeconds = false
}

/// The work of one lift: weight times reps, added up over its working sets. More work is not the same as a better record (klift ADR 0044).
public struct LiftWork: Equatable, Sendable {
    public struct Week: Equatable, Sendable, Identifiable {
        /// The last of its seven days.
        public let end: String
        public let kg: Double
        public var id: String { end }
    }
    /// Oldest first. The last one ends today, so every week has seven days.
    public let weeks: [Week]

    /// The newer half of the weeks, and the older half.
    public var lately: Double { weeks.suffix(weeks.count / 2).reduce(0) { $0 + $1.kg } }
    public var before: Double { weeks.prefix(weeks.count / 2).reduce(0) { $0 + $1.kg } }
    /// 11 is 11% more than before, -20 is 20% less. Nil when there is nothing to compare with.
    public var percent: Int? { before > 0 && lately > 0 ? Int(((lately / before - 1) * 100).rounded()) : nil }
}

extension Log {
    /// The weeks that Progress looks back.
    public static let progressWeeks = 10

    /// The heaviest set of all, against the best of at least as many reps that many weeks ago. Nil without a record, or when there was nothing yet
    /// to compare it with. A lift without weight compares its reps.
    public func recordChange(of exercise: Int, weeks: Int = progressWeeks, now: Date) -> RecordChange? {
        guard let bests = bests[exercise] else { return nil }
        let until = calendarDay(now, addingDays: -7 * weeks)
        var old = Bests()
        for entry in entries where entry.exercise.id == exercise && entry.performedOn <= until { old.add(entry.sets, on: entry.performedOn) }
        if let top = bests.heaviest { return old.best(atLeast: top.reps).map { RecordChange(gain: max(0, top.weightKg - $0.weightKg), isReps: false) } }
        guard let reps = bests.bestRepsBodyweight, let before = old.bestRepsBodyweight else { return nil }
        return RecordChange(gain: Double(max(0, reps - before)), isReps: true, isSeconds: self.exercise(exercise)?.timed == true)
    }

    /// Weight as it is logged: per hand for dumbbells. A lift without weight has none, and neither has one in seconds: kg × seconds says nothing.
    public func work(of exercise: Int, weeks: Int = progressWeeks, now: Date) -> LiftWork {
        let mine = self.exercise(exercise)?.timed == true ? [] : entries.filter { $0.exercise.id == exercise }
        return LiftWork(weeks: (0..<weeks).reversed().map { back in
            let end = calendarDay(now, addingDays: -7 * back), start = calendarDay(now, addingDays: -7 * back - 6)
            let sets = mine.filter { start <= $0.performedOn && $0.performedOn <= end }.flatMap(\.sets).filter { !$0.isWarmup }
            return .init(end: end, kg: sets.reduce(0) { $0 + $1.weightKg * Double($1.reps) })
        })
    }

    /// Metres run in each calendar week, oldest first. The last one is this week, which is still going.
    public func runWeeks(_ count: Int = 8, now: Date) -> [(monday: String, metres: Int)] {
        (0..<count).reversed().map { back in
            let days = thisWeek(now, addingWeeks: -back)
            return (days[0], runs.filter { days.contains($0.performedOn) }.reduce(0) { $0 + $1.distanceM })
        }
    }
}
