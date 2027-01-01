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
        func week(_ number: Int) -> Week { Week(log, number, plans: plans, now: now) }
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

extension RunStats.Week {
    /// `plans` are the planned runs that are still to do.
    init(_ log: Log, _ number: Int, plans: [PlannedWorkout], now: Date) {
        let days = thisWeek(now, addingWeeks: number)
        self.init(monday: days[0], number: number, doneM: log.runs.filter { days.contains($0.performedOn) }.reduce(0) { $0 + $1.distanceM },
                  toDoM: plans.filter { days.contains($0.body.plannedOn) }.reduce(0) { $0 + ($1.body.distanceM ?? 0) })
    }
}

/// The weeks up to a race: what you ran, what is planned, and the race at the end (klift-ios #152).
public struct RaceRoad: Equatable, Sendable {
    /// The week of the race is the last one, without the race itself: that is `raceM`. The first one has a run in it, or is this week.
    public let weeks: [RunStats.Week]
    public let raceM: Int
    /// Weeks between the last two that are left out, because the race is far away.
    public let skipped: Int
    /// The most km in a week, with the race: the height of the drawing.
    public var mostM: Int { max(1, weeks.dropLast().map { $0.doneM + $0.toDoM }.max() ?? 0, (weeks.last.map { $0.doneM + $0.toDoM } ?? 0) + raceM) }

    /// As many bars as fit next to each other on the narrowest iPhone, and the weeks behind you that are in it at most.
    public static let most = 20, before = 8

    public init(to race: PlannedWorkout, _ log: Log, now: Date) {
        let plans = log.upcoming(now: now).filter { $0.body.kind == .run && $0.id != race.id }
        let left = max(0, daysBetween(thisWeek(now)[0], race.body.plannedOn) / 7) // the week of the race: 0 is this one
        let ahead = min(left, Self.most - 4) // three weeks behind you always fit
        let past = (1...min(Self.before, Self.most - 1 - ahead)).reversed().map { RunStats.Week(log, -$0, plans: plans, now: now) }
        let next = ((0..<ahead) + [left]).map { RunStats.Week(log, $0, plans: plans, now: now) }
        weeks = past.drop { $0.doneM == 0 } + next
        raceM = race.body.distanceM ?? 0
        skipped = left - ahead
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
