import Foundation

/// One month to look back on (klift ADR 0067). Only what you did: nothing planned, and no estimates.
public struct MonthReview: Equatable, Sendable {
    public struct Day: Equatable, Identifiable, Sendable {
        public let day: String
        public let isTrained: Bool
        /// Trained, as well as it can be known: it says how large the plate of the day is.
        public let minutes: Int
        public let hasRecord: Bool
        public var id: String { day }
    }
    /// "2026-12"
    public let month: String
    public let days: [Day]
    /// Empty places before the 1st: a week starts on Monday.
    public let blanks: Int
    public let isOver: Bool
    /// The days trained in the month before. Nil when nothing was logged before this month, or while this one still goes on: half a month says nothing next to a whole one.
    public let before: Int?
    /// Of what was timed.
    public let minutes: Int
    /// Weight times reps of the working sets, counted as in `Log.work(of:)` (klift ADR 0044).
    public let kilos: Double
    public let runM: Int
    /// Lifts that were a record when they were logged (klift ADR 0022).
    public let records: Int

    public var trainedDays: Int { days.count(where: \.isTrained) }

    /// 0 is this month, -1 last month.
    public init(_ log: Log, month offset: Int, now: Date) {
        let shown = TrainingMonth(log, month: offset, now: now), month = shown.month
        var bests: [Int: Bests] = [:], recordDays: [String: Int] = [:]
        for entry in log.entries.sorted(by: { ($0.performedOn, $0.createdAt) < ($1.performedOn, $1.createdAt) }) {
            if entry.performedOn.hasPrefix(month), bests[entry.exercise.id]?.record(in: entry.sets) != nil { recordDays[entry.performedOn, default: 0] += 1 }
            bests[entry.exercise.id, default: Bests()].add(entry.sets, on: entry.performedOn)
        }
        let plates = shown.weeks.flatMap { zip($0.days, log.plates(of: $0)) }.filter { shown.contains($0.0) }
        self.month = month
        days = plates.map { Day(day: $0.day, isTrained: $0.isTrained, minutes: $0.isTrained ? $1.minutes : 0, hasRecord: recordDays[$0.day] != nil) }
        blanks = shown.weeks.first?.days.count { !shown.contains($0) } ?? 0
        isOver = offset < 0
        let earlier = Set(log.trainedOn.filter { $0 < month })
        before = isOver && !earlier.isEmpty ? earlier.count { $0.hasPrefix(calendarDay(TrainingMonth.first(of: offset - 1, now: now)).prefix(7)) } : nil
        minutes = plates.reduce(0) { sum, item in
            let day = item.0
            return sum + day.sessions.compactMap(\.minutes).reduce(0, +) + (day.runs.reduce(0) { $0 + $1.durationS } + day.activities.filter(\.isTraining).reduce(0) { $0 + ($1.durationS ?? 0) }) / 60
        }
        kilos = log.entries.filter { $0.performedOn.hasPrefix(month) && !$0.exercise.timed }.flatMap(\.sets).filter { !$0.isWarmup }.reduce(0) { $0 + $1.weightKg * Double($1.reps) }
        runM = plates.reduce(0) { $0 + $1.0.runM }
        records = recordDays.values.reduce(0, +)
    }
}

extension Log {
    /// In the first week of a month: the month before, to look back on once. Nil when you didn't train then.
    public func monthToOffer(now: Date) -> String? {
        guard let day = Int(calendarDay(now).suffix(2)), day <= 7 else { return nil }
        let month = String(calendarDay(TrainingMonth.first(of: -1, now: now)).prefix(7))
        return trainedOn.contains { $0.hasPrefix(month) } ? month : nil
    }
}
