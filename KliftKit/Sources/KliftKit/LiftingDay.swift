import Foundation

/// Adding a lifting day in one step (klift-ios #127): where Klift offers it.
extension Log {
    /// Today or later, with no gym still to do and no lifts logged.
    public func canAddLifting(on day: String, now: Date) -> Bool {
        hasSchedule && day >= calendarDay(now) && !toDo(on: day).contains { $0.body.kind == .gym } && !entries.contains { $0.performedOn == day }
    }

    /// The day of the coming week to start with: a free one, else one with only an easy run. Stretching doesn't fill a day.
    public func nextDayForLifting(now: Date) -> String? {
        let days = (0..<7).map { calendarDay(now, addingDays: $0) }.filter { canAddLifting(on: $0, now: now) }
        return days.first { toDo(on: $0).allSatisfy(\.body.isStretching) }
            ?? days.first { toDo(on: $0).allSatisfy { $0.body.isStretching || $0.body.kind == .run && !$0.body.isBig } }
            ?? days.first
    }

    /// Today's first card is a run or stretching: lifting is offered under it.
    public func offersLiftingToday(_ due: DueMuscles, now: Date, wentOn: [UUID: Date] = [:]) -> Bool {
        guard case .planned(let plan) = firstCard(due, now: now, wentOn: wentOn), plan.body.kind == .run || plan.body.isStretching else { return false }
        return canAddLifting(on: calendarDay(now), now: now)
    }
}
