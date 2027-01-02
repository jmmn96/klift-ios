import Foundation

/// The runs of a week, day by day: done, planned, and planned but missed. To move them by hand (klift-ios #83).
public struct RunWeek: Equatable, Sendable {
    public struct Day: Identifiable, Equatable, Sendable {
        public let day: String
        public let runs: [Run]
        /// Still to do. On a day that is over, they were missed.
        public let plans: [PlannedWorkout]
        public var id: String { day }
        /// "Tempo", or "2 runs" when one word doesn't say it.
        public var label: String {
            let kinds = runs.map(\.kind) + plans.map { $0.body.runKind ?? .other }
            return kinds.count > 1 ? counted(kinds.count, .run) : kinds.first?.short ?? ""
        }
    }

    public let days: [Day]
    public let doneM: Int
    /// What can still be run: without what was missed.
    public let toDoM: Int

    /// 0 is this week. `moving` are plans on their way to another day: they are shown there before the server has them.
    public init(_ log: Log, week: Int = 0, now: Date, moving: [UUID: String] = [:]) {
        let today = calendarDay(now)
        let plans = log.planned.filter { $0.body.kind == .run && $0.body.status == "planned" && !log.isDone($0) }.map { plan in
            var plan = plan
            if let day = moving[plan.id] { plan.body.plannedOn = day }
            return plan
        }
        days = thisWeek(now, addingWeeks: week).map { day in
            Day(day: day, runs: log.latestRuns.filter { $0.performedOn == day }.reversed(), plans: plans.filter { $0.body.plannedOn == day })
        }
        doneM = days.reduce(0) { $0 + $1.runs.reduce(0) { $0 + $1.distanceM } }
        toDoM = days.filter { $0.day >= today }.reduce(0) { $0 + $1.plans.reduce(0) { $0 + ($1.body.distanceM ?? 0) } }
    }
}

extension RunWeek {
    /// The day with the most km is as high as the drawing, but a week of short runs isn't made to look like a big one.
    static let fullM = 10_000

    /// How high a run stands. The shortest one still has room for its number and your finger.
    public func height(_ metres: Int?, in room: Double, least: Double) -> Double {
        let most = days.map { $0.runs.reduce(0) { $0 + $1.distanceM } + $0.plans.reduce(0) { $0 + ($1.body.distanceM ?? 0) } }.max() ?? 0
        return max(least, room * Double(metres ?? 0) / Double(max(Self.fullM, most)))
    }

    /// The day to show before you choose one: today when there is a run on it, else the next planned run, else the last one you did.
    public func firstDay(now: Date) -> String? {
        let today = calendarDay(now), all = days.filter { !$0.runs.isEmpty || !$0.plans.isEmpty }
        return (all.first { $0.day == today } ?? all.first { $0.day > today && !$0.plans.isEmpty } ?? all.last { !$0.runs.isEmpty } ?? all.last)?.day
    }
}

extension RunKind {
    /// For a place with room for one word.
    public var short: String {
        switch self {
        case .easy: tr("Easy")
        case .long: tr("Long")
        case .tempo: tr("Tempo")
        case .intervals: tr("Intervals")
        case .race: tr("Race")
        case .other: tr("Run")
        }
    }
}

extension Log {
    /// Something that is still to do can go to today or later. Not to a day where it would count as done at once, because you trained the same there.
    public func canMove(_ workout: PlannedWorkout, to day: String, now: Date) -> Bool {
        guard day >= calendarDay(now), day != workout.body.plannedOn, workout.body.status == "planned" else { return false }
        var moved = workout
        moved.body.plannedOn = day
        return !isDone(moved)
    }

    /// The days of the coming week it can go to.
    public func daysToMove(_ workout: PlannedWorkout, now: Date) -> [String] {
        (0...7).map { calendarDay(now, addingDays: $0) }.filter { canMove(workout, to: $0, now: now) }
    }
}
