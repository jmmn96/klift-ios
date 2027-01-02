import Foundation

/// A month as the calendar shows it: whole weeks, Monday to Sunday, so the first and last can hold days of the months next to it (klift ADR 0037).
public struct TrainingMonth: Sendable {
    /// "2026-12"
    public let month: String
    public let weeks: [TrainingWeek]
    /// 0 is this week, -1 last week: the number of each of `weeks`.
    public let numbers: [Int]

    public func contains(_ day: TrainingWeek.Day) -> Bool { day.day.hasPrefix(month) }
    /// Days of this month you trained on.
    public var trainedDays: Int { weeks.flatMap(\.days).count { contains($0) && $0.isTrained } }

    /// 0 is this month, -1 last month.
    public init(_ log: Log, month offset: Int = 0, now: Date) {
        let first = Self.first(of: offset, now: now), last = calendarDay(gregorian.date(byAdding: .day, value: -1, to: Self.first(of: offset + 1, now: now)) ?? now)
        month = String(calendarDay(first).prefix(7))
        numbers = Array(Self.week(of: calendarDay(first), now: now)...Self.week(of: last, now: now))
        weeks = numbers.map { TrainingWeek(log, week: $0, now: now) }
    }

    /// The first day of a month, at noon.
    public static func first(of offset: Int, now: Date) -> Date {
        let today = calendarDate(calendarDay(now)) ?? now, parts = gregorian.dateComponents([.year, .month], from: today)
        let first = gregorian.date(from: DateComponents(year: parts.year, month: parts.month, day: 1, hour: 12)) ?? today
        return gregorian.date(byAdding: .month, value: offset, to: first) ?? first
    }

    /// Which month a day is in: 0 is this month.
    public static func offset(of day: String, now: Date) -> Int {
        guard let date = calendarDate(day) else { return 0 }
        let there = gregorian.dateComponents([.year, .month], from: date), here = gregorian.dateComponents([.year, .month], from: first(of: 0, now: now))
        return ((there.year ?? 0) - (here.year ?? 0)) * 12 + (there.month ?? 0) - (here.month ?? 0)
    }

    /// Which week a day is in: 0 is this week.
    static func week(of day: String, now: Date) -> Int {
        guard let date = calendarDate(day), let monday = calendarDate(thisWeek(now)[0]) else { return 0 }
        return Int((Double(gregorian.dateComponents([.day], from: monday, to: date).day ?? 0) / 7).rounded(.down))
    }
}

extension Log {
    /// The months there is something in: from the first training to the last plan, and at least this month.
    public func months(now: Date) -> ClosedRange<Int> {
        func offset(_ day: String?) -> Int { day.map { TrainingMonth.offset(of: $0, now: now) } ?? 0 }
        let ahead = hasSchedule ? planned.filter { $0.body.status == "planned" }.map(\.body.plannedOn).max() : nil
        return min(0, offset(loggedOn.min()))...max(0, offset(ahead), repeatsWeekly ? offset(calendarDay(now, addingDays: Self.weeksAhead * 7)) : 0)
    }

    /// How far ahead a list goes with what repeats every week.
    static let weeksAhead = 4

    /// What is planned from today on and still to do, the first day first, with four weeks of what repeats every week. With "Weights only" there are
    /// no runs in it.
    public func upcoming(now: Date, limit: Int = .max) -> [PlannedWorkout] {
        guard hasSchedule else { return [] }
        let today = calendarDay(now), all = planned + (0..<Self.weeksAhead * 7).flatMap { weekly(on: calendarDay(now, addingDays: $0)) }
        let ahead = all.filter { $0.body.plannedOn >= today && $0.body.status == "planned" && !isDone($0) && (showsRuns || $0.body.kind != .run) }
        let days = Dictionary(grouping: ahead, by: \.body.plannedOn)
        return Array(days.keys.sorted().flatMap { inOrder(days[$0]!) }.prefix(limit))
    }

    /// What a session was, in one line: its heaviest lifts first in the order they were done, then its WODs. "Snatch 72.5 kg, Back squat 115 kg, Fran 4:32"
    public func headline(of session: UUID, lifts most: Int = 3) -> String {
        var tops: [(name: String, text: String, exercise: Int, weight: Double)] = []
        for entry in entries(in: session) {
            let weight = entry.topWeight, reps = entry.sets.filter { !$0.isWarmup }.map(\.reps).max() ?? 0
            let text = weight > 0 ? "\(shown(weight)) kg" : reps > 0 ? entry.exercise.count(reps) : ""
            if let i = tops.firstIndex(where: { $0.exercise == entry.exercise.id }) { if weight > tops[i].weight { tops[i] = (entry.exercise.shownName, text, entry.exercise.id, weight) } } // the same lift twice
            else { tops.append((entry.exercise.shownName, text, entry.exercise.id, weight)) }
        }
        let lifts = tops.prefix(most).map { [$0.name, $0.text].filter { !$0.isEmpty }.joined(separator: " ") }, wods = results(in: session).map { [$0.title, ServerText.score($0.score)].filter { !$0.isEmpty }.joined(separator: " ") }
        return (lifts + (tops.count > most ? [tr("\(tops.count - most) more")] : []) + wods).joined(separator: ", ")
    }
}
