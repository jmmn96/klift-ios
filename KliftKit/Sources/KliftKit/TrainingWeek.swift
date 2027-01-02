import Foundation

public enum MuscleGroup: String, CaseIterable, Identifiable, Sendable {
    case legs, back, chest, shoulders, arms, core

    public var id: String { rawValue }
    public var name: String {
        switch self {
        case .legs: tr("Legs")
        case .back: tr("Back")
        case .chest: tr("Chest")
        case .shoulders: tr("Shoulders")
        case .arms: tr("Arms")
        case .core: tr("Core")
        }
    }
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
        public let runs: [Run]
        public let activities: [Activity]
        /// On the schedule and still to do. It never counts as training.
        public let planned: [PlannedWorkout]
        public var id: String { day }
        public var isTrained: Bool { !sessions.isEmpty || !runs.isEmpty || activities.contains(where: \.isTraining) }
        /// Something to list: training, or only stretching.
        public var hasLog: Bool { isTrained || !activities.isEmpty }
        public var runM: Int { runs.reduce(0) { $0 + $1.distanceM } }
    }

    public struct Group: Identifiable, Sendable {
        public let group: MuscleGroup
        /// A set counts once for the group, also when it works two of its muscles: 1 if one is primary, else ½.
        public let sets: Double
        public let days: Int
        public var id: String { group.id }
        /// How full its bar is. The same scale as the body and the list of muscles, so a quiet week looks quiet (klift ADR 0061).
        public var share: Double { min(1, sets / MuscleWork.weeklyTarget) }
    }

    public let days: [Day]
    /// The groups that were hit, most sets first.
    public let groups: [Group]
    public let work: MuscleWork
    public let sets: Int
    public let wods: Int
    public let sessions: Int
    public let runs: Int
    public let runM: Int
    public let activities: Int
    /// Times stretched.
    public let stretches: Int
    /// Of the sessions that were started and finished, of the runs, and of the activities with a time.
    public let minutes: Int

    public var trainedDays: Int { days.count(where: \.isTrained) }
    public var missed: [MuscleGroup] { MuscleGroup.allCases.filter { group in !groups.contains { $0.group == group } } }

    /// 0 is this week, -1 last week.
    public init(_ log: Log, week: Int = 0, now: Date) {
        let dates = thisWeek(now, addingWeeks: week), today = calendarDay(now)
        let entries = log.entries.filter { dates.contains($0.performedOn) }, sessions = log.latestSessions.filter { dates.contains($0.performedOn) }
        var perDay: [String: [MuscleGroup: Double]] = [:]
        for item in log.work(entries, log.results.filter { dates.contains($0.performedOn) }, log.runs.filter { dates.contains($0.performedOn) }) {
            for group in MuscleGroup.allCases {
                let keys = Set(group.muscles.map(\.rawValue))
                let share = keys.isDisjoint(with: item.muscles.primaryMuscles) ? (keys.isDisjoint(with: item.muscles.secondaryMuscles) ? 0 : 0.5) : 1
                if share > 0 { perDay[item.day, default: [:]][group, default: 0] += item.sets * share }
            }
        }
        func ranked(_ sets: [MuscleGroup: Double]) -> [MuscleGroup] {
            MuscleGroup.allCases.filter { sets[$0] != nil }.enumerated().sorted { (-sets[$0.element]!, $0.offset) < (-sets[$1.element]!, $1.offset) }.map(\.element)
        }
        days = dates.map { day in
            Day(day: day, sessions: sessions.filter { $0.performedOn == day }.reversed(), groups: ranked(perDay[day] ?? [:]),
                sets: entries.filter { $0.performedOn == day }.reduce(0) { $0 + $1.sets.count { !$0.isWarmup } }, wods: log.results.count { $0.performedOn == day },
                runs: log.latestRuns.filter { $0.performedOn == day }.reversed(),
                activities: log.latestActivities.filter { $0.performedOn == day }.reversed(), planned: log.toDo(on: day).filter { day >= today || !$0.isWeekly })
        }
        let total = perDay.values.reduce(into: [:]) { $0.merge($1, uniquingKeysWith: +) }
        groups = ranked(total).map { group in Group(group: group, sets: total[group]!, days: perDay.values.count { $0[group] != nil }) }
        work = MuscleWork(log, from: dates[0], to: dates[6], days: 7)
        sets = entries.reduce(0) { $0 + $1.sets.count { !$0.isWarmup } }
        wods = log.results.count { dates.contains($0.performedOn) }
        self.sessions = sessions.count
        let ran = log.runs.filter { dates.contains($0.performedOn) }
        (runs, runM) = (ran.count, ran.reduce(0) { $0 + $1.distanceM })
        let all = log.activities.filter { dates.contains($0.performedOn) }, others = all.filter(\.isTraining)
        (activities, stretches) = (others.count, all.count - others.count)
        minutes = sessions.compactMap(\.minutes).reduce(0, +) + ran.reduce(0) { $0 + $1.durationS } / 60 + others.reduce(0) { $0 + ($1.durationS ?? 0) } / 60
    }
}

extension Log {
    /// The oldest week there is anything in, as a number: 0 is this week.
    public func firstWeek(now: Date) -> Int {
        guard let first = loggedOn.min(), let date = calendarDate(first), let monday = calendarDate(thisWeek(now)[0]) else { return 0 }
        let days = gregorian.dateComponents([.day], from: monday, to: date).day ?? 0
        return min(0, Int((Double(days) / 7).rounded(.down)))
    }
}

extension Log {
    /// The last week there is anything planned in, as a number, and at least four weeks ahead: 0 is this week.
    public func lastWeek(now: Date) -> Int {
        guard let last = planned.map(\.body.plannedOn).max(), let date = calendarDate(last), let monday = calendarDate(thisWeek(now)[0]) else { return 4 }
        return max(4, (gregorian.dateComponents([.day], from: monday, to: date).day ?? 0) / 7)
    }
}

extension String {
    /// "rear delts and biceps" → "Rear delts and biceps"
    public var firstUppercased: String { prefix(1).uppercased() + dropFirst() }
}
