import Foundation

/// What race times your runs point to, next to your goal (klift ADR 0074). The server works it out. An estimate, never a record (klift ADR 0005).
public struct RacePredictions: Decodable, Equatable, Sendable {
    public struct Time: Decodable, Equatable, Identifiable, Sendable {
        public let race: RunGoal
        public let timeS, paceS, fastS, slowS: Int
        public var id: String { race.rawValue }
        public var pace: String { "\(clock(paceS)) /km" }
        public var range: String { tr("\(clock(fastS)) to \(clock(slowS))") }
    }

    public struct Goal: Decodable, Equatable, Sendable {
        public let race: RunGoal
        public let raceOn: String?
        /// The time you chose, and its pace. Nil when you chose none.
        public let timeS, paceS: Int?
        /// "ahead", "close" or "too_fast". Nil without a time or a prediction.
        public let verdict: String?
    }

    public struct Week: Decodable, Equatable, Sendable {
        public let until: String
        /// Nil when the six weeks before had too few runs.
        public let timeS: Int?
    }

    /// A week of the chart. Weeks with a gap between them are in different parts, so that no line joins them.
    public struct Point: Equatable, Identifiable, Sendable {
        public let day: String
        public let timeS, part: Int
        public var id: String { day }
    }

    /// "race" or "runs". Nil = too few runs for a prediction.
    public let basedOn: String?
    public let raceId: UUID?
    public let runs: Int
    public let races: [Time]
    public let goal: Goal?
    public let trendRace: RunGoal
    public let trend: [Week]

    public func time(for race: RunGoal) -> Time? { races.first { $0.race == race } }

    /// How far the prediction is from your goal. Nil when one of the two is missing.
    public var comparison: String? {
        guard let goal, let chosen = goal.timeS, let chosenPace = goal.paceS, let predicted = time(for: goal.race), let verdict = goal.verdict else { return nil }
        let gap = abs(chosen - predicted.timeS), pace = abs(chosenPace - predicted.paceS), each = pace > 0 ? clock(pace) : nil, togo = clock(gap)
        if gap == 0 { return tr("Your runs point to exactly your goal.") }
        switch verdict {
        case "ahead":
            return each.map { tr("Your runs point to \(togo) faster than your goal, \($0) per km.") } ?? tr("Your runs point to \(togo) faster than your goal.")
        case "too_fast":
            return each.map { tr("\(togo) to go, \($0) per km. That is a lot for now.") } ?? tr("\(togo) to go. That is a lot for now.")
        default:
            return each.map { tr("\(togo) to go, \($0) per km. Within reach.") } ?? tr("\(togo) to go. Within reach.")
        }
    }

    public var points: [Point] {
        var part = 0, found: [Point] = []
        for week in trend { if let time = week.timeS { found.append(Point(day: week.until, timeS: time, part: part)) } else { part += 1 } }
        return found
    }
}

/// How you felt in a run (klift ADR 0074).
public enum RunFeel: Int, Codable, CaseIterable, Identifiable, Sendable {
    case veryWeak = 1, weak, normal, strong, veryStrong
    public var id: Int { rawValue }
    public var name: String {
        switch self {
        case .veryWeak: tr("Very weak")
        case .weak: tr("Weak")
        case .normal: tr("Normal")
        case .strong: tr("Strong")
        case .veryStrong: tr("Very strong")
        }
    }
}

/// What a number means for a run, in words.
public func effortText(_ rpe: Int) -> String {
    switch rpe {
    case ...2: tr("Very easy")
    case 3...4: tr("Easy, you could talk")
    case 5...6: tr("Moderate")
    case 7...8: tr("Hard")
    case 9: tr("Very hard")
    default: tr("All you had")
    }
}

extension Run {
    public var felt: RunFeel? { feel.flatMap(RunFeel.init) }

    /// The same run with your answers, to the metre: a draft would round its distance. Nil leaves what there was.
    func rated(rpe: Int?, feel: RunFeel?) -> RunBody {
        RunBody(performedOn: performedOn, startedAt: startedAt, distanceM: distanceM, durationS: durationS, kind: kind, ascentM: ascentM, avgHr: avgHr,
                rpe: rpe.map(Double.init) ?? self.rpe, feel: feel?.rawValue ?? self.feel, title: title ?? "", notes: notes)
    }
}

extension Log {
    /// Your newest run, when it came from a watch in the last three days and you said nothing about it yet. Only the newest: older ones are forgotten by now.
    public func runToRate(now: Date, skipped: String) -> Run? {
        guard let run = latestRuns.first(where: { $0.performedOn <= calendarDay(now) }), run.source != "manual", run.rpe == nil, run.feel == nil,
              run.performedOn >= calendarDay(now, addingDays: -2), run.id.uuidString != skipped else { return nil }
        return run
    }
}
