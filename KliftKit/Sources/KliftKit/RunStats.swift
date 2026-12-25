import Foundation

/// The numbers of the Run tab (klift ADR 0053): real runs only, and next to them what is planned.
public struct RunStats: Equatable, Sendable {
    public struct Week: Identifiable, Equatable, Sendable {
        public let monday: String
        /// 0 is this week.
        public let number: Int
        public let doneM: Int
        /// Planned from today on and still to do.
        public let toDoM: Int
        public var id: String { monday }
    }

    /// Twelve weeks. With runs planned after this week, the last three of them are ahead.
    public let weeks: [Week]
    public let thisWeek: Week
    public let lastWeekM: Int
    /// A week on average, over the last four whole weeks. Nil when nothing was run in them.
    public let averageWeekM: Int?
    /// Seconds per kilometre, over the last 28 days.
    public let paceS: Int?
    /// The last twelve months.
    public let runs, metres, seconds: Int
    public let longest: Run?

    public static let count = 12, ahead = 3

    public init(_ log: Log, now: Date) {
        let today = calendarDay(now), plans = log.upcoming(now: now).filter { $0.body.kind == .run }
        func week(_ number: Int) -> Week {
            let days = KliftKit.thisWeek(now, addingWeeks: number)
            return Week(monday: days[0], number: number, doneM: log.runs.filter { days.contains($0.performedOn) }.reduce(0) { $0 + $1.distanceM },
                        toDoM: plans.filter { days.contains($0.body.plannedOn) }.reduce(0) { $0 + ($1.body.distanceM ?? 0) })
        }
        let sunday = KliftKit.thisWeek(now)[6], last = plans.contains { $0.body.plannedOn > sunday } ? Self.ahead : 0
        weeks = (last - Self.count + 1...last).map(week)
        thisWeek = week(0)
        let before = (1...4).map { week(-$0).doneM }, sum = before.reduce(0, +)
        lastWeekM = before[0]
        averageWeekM = sum > 0 ? sum / 4 : nil

        func since(_ days: Int) -> [Run] { let first = calendarDay(now, addingDays: 1 - days); return log.runs.filter { first <= $0.performedOn && $0.performedOn <= today } }
        let month = since(28), year = since(365), monthM = month.reduce(0) { $0 + $1.distanceM }
        paceS = monthM > 0 ? Int((Double(month.reduce(0) { $0 + $1.durationS }) * 1000 / Double(monthM)).rounded()) : nil
        (runs, metres, seconds) = (year.count, year.reduce(0) { $0 + $1.distanceM }, year.reduce(0) { $0 + $1.durationS })
        longest = year.max { ($0.distanceM, $1.performedOn) < ($1.distanceM, $0.performedOn) } // the first one keeps a tie
    }
}

extension Log {
    /// Runs by month, newest first: "2026-12".
    public var runsByMonth: [(month: String, runs: [Run])] {
        Dictionary(grouping: latestRuns) { String($0.performedOn.prefix(7)) }.map { ($0.key, $0.value) }.sorted { $0.month > $1.month }
    }

    /// Planned runs from today on, by week.
    public func plannedRunWeeks(now: Date) -> [(monday: String, runs: [PlannedWorkout])] {
        Dictionary(grouping: upcoming(now: now).filter { $0.body.kind == .run }) { monday(of: $0.body.plannedOn) }.map { ($0.key, $0.value) }.sorted { $0.monday < $1.monday }
    }
}
