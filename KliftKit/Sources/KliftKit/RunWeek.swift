import Foundation

/// The runs of a week, day by day: done, planned, and planned but missed. To move them by hand (klift-ios #83).
public struct RunWeek: Equatable, Sendable {
    public struct Day: Identifiable, Equatable, Sendable {
        public let day: String
        public let runs: [Run]
        /// Still to do. On a day that is over, they were missed.
        public let plans: [PlannedWorkout]
        public var id: String { day }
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
