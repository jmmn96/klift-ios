import Foundation

/// How heavy the last day was for the legs.
public enum LegLoad: Int, CaseIterable, Identifiable, Comparable, Sendable {
    case none, light, medium, heavy
    public var id: Int { rawValue }
    public var name: String { switch self { case .none: tr("None"); case .light: tr("Light"); case .medium: tr("Medium"); case .heavy: tr("Heavy") } }
    public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
}

public enum Soreness: String, CaseIterable, Identifiable, Sendable {
    case none, some, very
    public var id: String { rawValue }
    public var name: String { switch self { case .none: tr("No"); case .some: tr("A bit"); case .very: tr("Very") } }
}

/// How you are this morning. It never leaves the phone (klift ADR 0038).
public struct CheckIn: Equatable, Sendable {
    /// Hours slept, and what is usual for you.
    public var sleep, usualSleep: Double?
    public var legs = LegLoad.none
    public var soreness = Soreness.none
    public var isTired = false
    public var hasPain = false
    public var isIll = false
    /// The time there is for a run today. Nil: enough.
    public var minutes: Int?

    public init() {}

    public var isShortNight: Bool { sleep.map { $0 < 6 || $0 <= (usualSleep ?? 0) - 1.5 } ?? false }
    public var isVeryShortNight: Bool { sleep.map { $0 < 5 } ?? false }
}

/// The runs of one day that you already checked in for, so Today doesn't ask twice (klift-ios #111). Not what you answered, and not what was decided:
/// that is not kept (klift ADR 0038). A run on another day is asked about again, also the same one after a move.
public struct CheckedIn: Codable, Equatable, Sendable {
    private var day = ""
    private var runs: Set<UUID> = []

    public init() {}

    public func has(_ workout: PlannedWorkout) -> Bool { day == workout.body.plannedOn && runs.contains(workout.id) }

    public mutating func add(_ workout: PlannedWorkout) {
        if day != workout.body.plannedOn { (day, runs) = (workout.body.plannedOn, []) }
        runs.insert(workout.id)
    }

    /// After Undo.
    public mutating func remove(_ workout: PlannedWorkout) { if has(workout) { runs.remove(workout.id) } }
}

/// What can happen to today's run. It never gets longer, faster or harder. `Log.nextRuns` has what follows from it for the runs after today.
public enum RunChange: Hashable, Sendable {
    case keep
    /// An easy run instead of a hard one, of this many metres.
    case easier(Int)
    case shorter(Int)
    case move(String)
    case rest
}

public struct Advice: Equatable, Sendable {
    public let change: RunChange
    /// Written by these rules, never by a model.
    public let why: [String]
    /// What else you can choose.
    public let others: [RunChange]
}

extension Log {
    /// How heavy the legs worked yesterday or today, against your own leg days of the six weeks before: heavy is a quarter more
    /// sets than the middle one, or a set at RPE 8.5 or more. With fewer than three of those days, 10 sets are heavy. A WOD is at least
    /// medium, also one for the arms: its score says little about how heavy it was.
    public func legLoad(now: Date) -> LegLoad {
        [-1, 0].map { legLoad(on: calendarDay(now, addingDays: $0)) }.max() ?? .none
    }

    func legLoad(on day: String) -> LegLoad {
        let known = Dictionary(exercises.map { ($0.id, $0) }) { first, _ in first }, legs = Set(MuscleGroup.legs.muscles.map(\.rawValue))
        func share(_ entry: Entry) -> Double {
            let exercise = known[entry.exercise.id] ?? entry.exercise
            return legs.isDisjoint(with: exercise.primaryMuscles) ? (legs.isDisjoint(with: exercise.secondaryMuscles) ? 0 : 0.5) : 1
        }
        func sets(_ day: String) -> Double {
            entries.filter { $0.performedOn == day }.reduce(0) { $0 + share($1) * $1.sets.reduce(0) { $0 + ($1.isWarmup ? 0 : $1.side == nil ? 1 : 0.5) } }
        }
        let wod: LegLoad = results.contains { $0.performedOn == day } ? .medium : .none, count = sets(day)
        guard count > 0 else { return wod }
        if entries.contains(where: { $0.performedOn == day && share($0) == 1 && $0.sets.contains { !$0.isWarmup && ($0.rpe ?? 0) >= 8.5 } }) { return .heavy }
        let from = calendarDate(day).map { calendarDay($0, addingDays: -42) } ?? day
        let usual = Set(entries.map(\.performedOn)).filter { $0 >= from && $0 < day }.map(sets).filter { $0 >= 1 }.sorted()
        let load: LegLoad
        if usual.count >= 3 {
            let middle = (usual[(usual.count - 1) / 2] + usual[usual.count / 2]) / 2
            load = count >= middle * 1.25 ? .heavy : count <= middle * 0.5 ? .light : .medium
        } else {
            load = count >= 10 ? .heavy : count >= 4 ? .medium : .light
        }
        return max(load, wod)
    }

    /// The first day later in its week for a run: no other run, and for a hard or long one no WOD and a day between it and the next
    /// hard or long run. Nil when there is none, or a race within five days.
    func freeDay(for workout: PlannedWorkout, now: Date) -> String? {
        let today = calendarDay(now), week = thisWeek(calendarDate(workout.body.plannedOn) ?? now), isBig = workout.body.isBig
        let others = planned.filter { $0.id != workout.id && $0.body.kind == .run && $0.body.status == "planned" }
        if others.contains(where: { $0.body.runKind == .race && $0.body.plannedOn >= today && $0.body.plannedOn <= calendarDay(now, addingDays: 5) }) { return nil }
        return week.enumerated().first { index, day in
            guard day > max(today, workout.body.plannedOn), !others.contains(where: { $0.body.plannedOn == day }) else { return false }
            guard isBig else { return true }
            guard profile?.wodDays.contains(index + 1) != true, let date = calendarDate(day) else { return false }
            let near = [calendarDay(date, addingDays: -1), calendarDay(date, addingDays: 1)]
            return !others.contains { $0.body.isBig && near.contains($0.body.plannedOn) }
        }?.element
    }

    /// Fixed rules (klift ADR 0038). Pain and illness always mean rest. Two big signs, or one before a hard or long run, change it.
    public func advice(for workout: PlannedWorkout, _ me: CheckIn, now: Date) -> Advice {
        let run = workout.body, metres = run.distanceM ?? 0, free = freeDay(for: workout, now: now)
        func part(_ share: Double) -> Int { max(min(metres, 1_500), Int(Double(metres) * share) / 100 * 100) }
        if me.hasPain { return Advice(change: .rest, why: [tr("You have pain. Don't run on it. If it stays, let someone look at it.")], others: free.map { [.move($0)] } ?? []) }
        if me.isIll { return Advice(change: .rest, why: [tr("You are ill. Rest until you feel well again.")], others: free.map { [.move($0)] } ?? []) }

        var why: [String] = [], signs = 0
        if me.soreness == .very { signs += 1; why.append(tr("Your legs are very sore.")) }
        if me.legs == .heavy { signs += run.isBig ? 1 : 0; why.append(tr("Your legs worked hard in the gym.")) }
        if me.isVeryShortNight { signs += 1; why.append(tr("You slept \(shown(((me.sleep ?? 0) * 10).rounded() / 10)) hours.")) }
        else if me.isShortNight, me.isTired || run.isHard { signs += run.isBig ? 1 : 0; why.append(tr("You slept less than you need.")) }
        else if me.isTired, me.soreness == .some || me.legs == .medium { signs += run.isBig ? 1 : 0; why.append(tr("You are tired, and your legs have worked.")) }

        var change = RunChange.keep
        if run.runKind == .race { why = signs > 0 ? why + [tr("It is race day: start slower than planned.")] : [] }
        else if signs >= 2 { change = free.map { .move($0) } ?? (run.isBig && me.soreness != .very && !me.isVeryShortNight ? lighter(run, part) : .rest) }
        else if signs == 1 { change = run.isBig ? (free.map { .move($0) } ?? lighter(run, part)) : .shorter(part(0.7)) }
        if signs == 0, run.runKind != .race { why = [] }

        // the time there is comes last: it can only make a run shorter
        if let minutes = me.minutes, run.runKind != .race {
            let fits = Int(Double(minutes * 60) / Double(run.easySlowS ?? 400) * 1000) / 100 * 100
            let now = switch change { case .keep: metres; case .easier(let m), .shorter(let m): m; case .move, .rest: 0 }
            if now > fits {
                why.append(tr("You have \(minutes) minutes."))
                change = fits < 1_500 ? (free.map { .move($0) } ?? .rest) : run.isHard ? .easier(fits) : .shorter(fits)
            }
        }
        let all: [RunChange] = [.keep] + (run.isHard ? [.easier(metres)] : []) + (metres >= 2_500 && !run.isHard ? [.shorter(part(0.7))] : []) + (free.map { [.move($0)] } ?? []) + [.rest]
        func sort(_ c: RunChange) -> Int { switch c { case .keep: 0; case .easier: 1; case .shorter: 2; case .move: 3; case .rest: 4 } }
        return Advice(change: change, why: why.isEmpty ? [tr("Nothing stands in the way.")] : why, others: all.filter { sort($0) != sort(change) })
    }

    private func lighter(_ run: PlannedBody, _ part: (Double) -> Int) -> RunChange { run.isHard ? .easier(run.distanceM ?? 0) : .shorter(part(0.7)) }
}

extension PlannedBody {
    var isHard: Bool { runKind == .tempo || runKind == .intervals }
    /// Hard or long: the runs that need fresh legs.
    var isBig: Bool { isHard || runKind == .long || runKind == .race }
    private var easyPace: (fast: Int, slow: Int)? {
        let step = steps.first { $0.paceFastS != nil } // a run with steps starts easy
        guard let fast = paceFastS ?? step?.paceFastS, let slow = paceSlowS ?? step?.paceSlowS else { return nil }
        return (fast, slow)
    }
    var easySlowS: Int? { easyPace?.slow }

    /// The run after the change, for the schedule.
    public func after(_ change: RunChange) -> PlannedBody {
        var run = self
        switch change {
        case .keep: break
        case .move(let day): run.plannedOn = day
        case .rest: run.status = "skipped"
        case .easier(let metres), .shorter(let metres):
            let easy = easyPace, isHard = isHard
            (run.title, run.steps, run.distanceM) = ("", [], min(metres, distanceM ?? metres))
            if isHard { run.runKind = .easy }
            (run.paceFastS, run.paceSlowS) = (easy?.fast, easy?.slow)
            run.notes = "Easy pace: you can talk the whole way." // data
        }
        return run
    }
}
