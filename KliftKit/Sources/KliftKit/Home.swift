import Foundation

/// A day of the week as a plate on the bar: the longer you trained, the larger (klift ADR 0067).
public struct WeekPlate: Codable, Equatable, Identifiable, Sendable {
    public enum State: String, Codable, Sendable { case rest, planned, done }
    public let day: String
    public let state: State
    /// Trained, or what is planned as well as it can be known. 0 on a rest day.
    public let minutes: Int
    public var id: String { day }

    /// How high it is, up to 1. Ten minutes can be seen too, and 100 minutes or more is a full plate.
    public var size: Double { state == .rest ? 0 : min(1, 0.21 + Double(minutes) * 0.0079) }

    public init(day: String, state: State, minutes: Int) { (self.day, self.state, self.minutes) = (day, state, minutes) }
}

/// How the best of a lift moved: real sets only, never an estimate (klift ADR 0005, 0044).
public struct LiftTrend: Equatable, Sendable {
    public struct Point: Equatable, Identifiable, Sendable {
        public let day: String
        public let kg: Double
        public var id: String { day }
    }
    public let exercise: Exercise
    public let gain: Double
    /// The best of at least this many reps: those of the heaviest set.
    public let reps: Int
    /// What was the best on each day the lift was done, oldest first. The first is what there was before these weeks.
    public let points: [Point]
}

extension Log {
    /// The week as plates, Monday first.
    public func plates(of week: TrainingWeek) -> [WeekPlate] {
        week.days.map { day in
            if day.isTrained {
                let gym = day.sessions.reduce(0) { $0 + minutes(of: $1) }
                return WeekPlate(day: day.day, state: .done, minutes: gym + day.runs.reduce(0) { $0 + $1.durationS } / 60 + day.activities.filter(\.isTraining).reduce(0) { $0 + ($1.durationS ?? 45 * 60) } / 60)
            }
            let planned = day.planned.filter { !$0.body.isStretching } // a plate is for training
            return WeekPlate(day: day.day, state: planned.isEmpty ? .rest : .planned, minutes: planned.reduce(0) { $0 + minutes(of: $1) })
        }
    }

    /// Of a session that wasn't timed: what so many sets usually take.
    private func minutes(of session: TrainingSession) -> Int {
        if let minutes = session.minutes, minutes > 0 { return minutes }
        return max(15, entries(in: session.id).reduce(0) { $0 + $1.sets.count { !$0.isWarmup } } * 4 + results(in: session.id).count * 20)
    }

    /// How long a plan will take, only to draw it: the same routine last time, or what is usual.
    func minutes(of plan: PlannedWorkout) -> Int {
        let body = plan.body
        switch body.kind {
        case .run: return (body.durationS ?? (body.distanceM ?? 6000) * 36 / 100) / 60 // six minutes a kilometre
        case .gym:
            guard let routine = routines.first(where: { $0.id == body.routineId }) else { return 50 }
            if let last = lastDone(routine)?.minutes, last > 0 { return last }
            return max(20, routine.items.reduce(0) { $0 + ($1.wodId != nil ? 20 : max(3, $1.sets.reduce(0) { $0 + ($1.isWarmup ? 0 : $1.sets) }) * 4) })
        case .crossfit: return 60
        case .other: return 45
        }
    }

    /// The minutes of the last session with this name. Nil when there is none that was timed.
    public func lastMinutes(named name: String) -> Int? {
        let name = Self.normal(name)
        return name.isEmpty ? nil : latestSessions.first { Self.normal($0.title) == name && $0.minutes ?? 0 > 0 }?.minutes
    }

    /// The lift whose best grew most in the last ten weeks, compared with what it was. Only one that you still do, and with three days at least: two points
    /// are no line. Nil when nothing grew.
    public func bestTrend(now: Date, weeks: Int = progressWeeks) -> LiftTrend? {
        let from = calendarDay(now, addingDays: -7 * weeks), lately = calendarDay(now, addingDays: -28)
        let done = Dictionary(grouping: entries.filter { $0.performedOn > from }, by: \.exercise.id)
        return done.compactMap { id, entries -> (share: Double, trend: LiftTrend)? in
            guard let exercise = exercise(id), let top = bests[id]?.heaviest, let change = recordChange(of: id, weeks: weeks, now: now), !change.isReps, change.gain > 0,
                  entries.contains(where: { $0.performedOn >= lately }) else { return nil }
            var best = top.weightKg - change.gain, points = [LiftTrend.Point(day: from, kg: best)]
            for (day, lifts) in Dictionary(grouping: entries, by: \.performedOn).sorted(by: { $0.key < $1.key }) {
                best = max(best, lifts.flatMap(\.sets).filter { !$0.isWarmup && $0.reps >= top.reps }.map(\.weightKg).max() ?? 0)
                points.append(.init(day: day, kg: best))
            }
            guard points.count > 3 else { return nil }
            return (change.gain / top.weightKg, LiftTrend(exercise: exercise, gain: change.gain, reps: top.reps, points: points))
        }
        .max { ($0.share, $1.trend.exercise.id) < ($1.share, $0.trend.exercise.id) }?.trend
    }
}

extension PlannedWorkout {
    /// Whole days from today: 0 is today.
    public func daysLeft(now: Date) -> Int { daysBetween(calendarDay(now), body.plannedOn) }
}

/// Calendar days, so it doesn't matter when the clock changes. 0 if one of them isn't a day.
public func daysBetween(_ from: String, _ to: String) -> Int {
    guard let from = calendarDate(from), let to = calendarDate(to) else { return 0 }
    return gregorian.dateComponents([.day], from: gregorian.startOfDay(for: from), to: gregorian.startOfDay(for: to)).day ?? 0
}

extension [PreviewLine] {
    /// The one with the large number: the first lift with a weight, or else the first with reps.
    public var main: PreviewLine? { first { $0.weight > 0 } ?? first { $0.reps > 0 } }

    public var names: String { map(\.name).listed }
}

extension Array where Element == String {
    /// "Deadlift, Pull-up and Row", or "Deadlift, Pull-up and 3 more". Each one once.
    public var listed: String {
        let all = reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        if all.count > 3 { return "\(all[0]), \(all[1]) and \(all.count - 2) more" }
        guard let last = all.last, all.count > 1 else { return all.first ?? "" }
        return all.dropLast().joined(separator: ", ") + " and " + last
    }
}

/// The parts of a run, to draw them: how long each is, and how hard.
public struct RunPart: Codable, Equatable, Sendable {
    public enum Effort: String, Codable, Sendable { case rest, easy, hard }
    public let metres: Int
    public let effort: Effort
}

extension PlannedBody {
    /// Every repeat is a part of its own. One part for a run without steps, and none without a distance.
    public var runParts: [RunPart] {
        guard kind == .run else { return [] }
        var parts: [RunPart] = [], blocks: [[RunStep]] = []
        for step in steps { if blocks.last?.first?.block == step.block { blocks[blocks.count - 1].append(step) } else { blocks.append([step]) } }
        for block in blocks {
            for _ in 0..<min(40, max(1, block.first?.repeats ?? 1)) {
                for step in block {
                    let metres = step.distanceM ?? (step.durationS ?? 0) * 1000 / 360
                    if metres > 0 { parts.append(RunPart(metres: metres, effort: step.kind == "recovery" ? .rest : ["warmup", "cooldown"].contains(step.kind) ? .easy : .hard)) }
                }
            }
        }
        if parts.isEmpty, let distanceM { parts = [RunPart(metres: distanceM, effort: [.tempo, .intervals, .race].contains(runKind ?? .easy) ? .hard : .easy)] }
        return parts
    }
}
