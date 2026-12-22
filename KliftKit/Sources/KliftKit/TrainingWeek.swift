import Foundation

public enum MuscleGroup: String, CaseIterable, Identifiable, Sendable {
    case legs, back, chest, shoulders, arms, core

    public var id: String { rawValue }
    public var name: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }
    public var muscles: [Muscle] {
        switch self {
        case .legs: [.quads, .hamstrings, .glutes, .adductors, .calves]
        case .back: [.lats, .upperBack, .lowerBack, .traps]
        case .chest: [.chest]
        case .shoulders: [.frontDelts, .sideDelts, .rearDelts]
        case .arms: [.biceps, .triceps, .forearms]
        case .core: [.abs, .obliques]
        }
    }
}

/// One week of training, Monday to Sunday.
public struct TrainingWeek: Sendable {
    public struct Day: Identifiable, Sendable {
        public let day: String
        public let sessions: [TrainingSession]
        /// The groups hit that day, most sets first.
        public let groups: [MuscleGroup]
        /// Working sets and WOD results.
        public let sets: Int
        public let wods: Int
        public var id: String { day }
        public var isTrained: Bool { !sessions.isEmpty }

        /// How full the day is, for the calendar: 0 for rest, then 1 to 3. Ten sets or a WOD are one step more.
        public var level: Int { isTrained ? min(3, 1 + sets / 10 + wods) : 0 }
    }

    public struct Group: Identifiable, Sendable {
        public let group: MuscleGroup
        /// A set counts once for the group, also when it works two of its muscles: 1 if one is primary, else ½.
        public let sets: Double
        public let days: Int
        public var id: String { group.id }
    }

    public let days: [Day]
    /// The groups that were hit, most sets first.
    public let groups: [Group]
    public let work: MuscleWork
    public let sets: Int
    public let wods: Int
    public let sessions: Int
    /// Of the sessions that were started and finished.
    public let minutes: Int

    public var trainedDays: Int { days.count(where: \.isTrained) }
    public var missed: [MuscleGroup] { MuscleGroup.allCases.filter { group in !groups.contains { $0.group == group } } }

    /// 0 is this week, -1 last week.
    public init(_ log: Log, week: Int = 0, now: Date) {
        let dates = thisWeek(now, addingWeeks: week), known = Dictionary(log.exercises.map { ($0.id, $0) }) { first, _ in first }
        let entries = log.entries.filter { dates.contains($0.performedOn) }, sessions = log.latestSessions.filter { dates.contains($0.performedOn) }
        var perDay: [String: [MuscleGroup: Double]] = [:]
        for entry in entries {
            let exercise = known[entry.exercise.id] ?? entry.exercise
            let count = entry.sets.reduce(0.0) { $0 + ($1.isWarmup ? 0 : $1.side == nil ? 1 : 0.5) }
            guard count > 0 else { continue }
            for group in MuscleGroup.allCases {
                let keys = Set(group.muscles.map(\.rawValue))
                let share = keys.isDisjoint(with: exercise.primaryMuscles) ? (keys.isDisjoint(with: exercise.secondaryMuscles) ? 0 : 0.5) : 1
                if share > 0 { perDay[entry.performedOn, default: [:]][group, default: 0] += count * share }
            }
        }
        func ranked(_ sets: [MuscleGroup: Double]) -> [MuscleGroup] {
            MuscleGroup.allCases.filter { sets[$0] != nil }.enumerated().sorted { (-sets[$0.element]!, $0.offset) < (-sets[$1.element]!, $1.offset) }.map(\.element)
        }
        days = dates.map { day in
            Day(day: day, sessions: sessions.filter { $0.performedOn == day }.reversed(), groups: ranked(perDay[day] ?? [:]),
                sets: entries.filter { $0.performedOn == day }.reduce(0) { $0 + $1.sets.count { !$0.isWarmup } }, wods: log.results.count { $0.performedOn == day })
        }
        let total = perDay.values.reduce(into: [:]) { $0.merge($1, uniquingKeysWith: +) }
        groups = ranked(total).map { group in Group(group: group, sets: total[group]!, days: perDay.values.count { $0[group] != nil }) }
        work = MuscleWork(log, from: dates[0], to: dates[6], days: 7)
        sets = entries.reduce(0) { $0 + $1.sets.count { !$0.isWarmup } }
        wods = log.results.count { dates.contains($0.performedOn) }
        self.sessions = sessions.count
        minutes = sessions.compactMap(\.minutes).reduce(0, +)
    }
}

extension Log {
    /// Training days of the last weeks, oldest first, up to and including `week`.
    public func trainedDays(weeks: Int = 8, upTo week: Int = 0, now: Date) -> [(week: Int, monday: String, days: Int)] {
        let trained = Set(sessions.map(\.performedOn))
        return ((week - weeks + 1)...week).map { number in
            let dates = thisWeek(now, addingWeeks: number)
            return (number, dates[0], dates.count(where: trained.contains))
        }
    }

    /// The oldest week there is anything in, as a number: 0 is this week.
    public func firstWeek(now: Date) -> Int {
        guard let first = sessions.map(\.performedOn).min(), let date = calendarDate(first), let monday = calendarDate(thisWeek(now)[0]) else { return 0 }
        let days = gregorian.dateComponents([.day], from: monday, to: date).day ?? 0
        return min(0, Int((Double(days) / 7).rounded(.down)))
    }
}
