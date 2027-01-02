import Foundation

/// The next small step for a lift that was done before (klift ADR 0058). It is a suggestion like any other: nothing is
/// saved until a set is ticked or typed in (klift ADR 0021).
public struct NextStep: Codable, Equatable, Sendable {
    public enum Change: Codable, Equatable, Sendable { case up(Double), rep, down(Double) }
    struct Numbers: Codable, Equatable { let weight: String; let reps: String }
    struct Changed: Codable, Equatable { let last: Numbers; let next: Numbers }

    public let change: Change
    /// The sets that change, with last time's numbers to go back to.
    let sets: [UUID: Changed]

    /// "+2.5 kg", "+1 rep" or "−5 kg"
    public var text: String {
        switch change { case .up(let kg): "+\(shown(kg)) kg"; case .rep: tr("+1 rep"); case .down(let kg): "−\(shown(kg)) kg" }
    }
    public var isUp: Bool { if case .down = change { false } else { true } }

    /// The most a step may add to the weight before the reps go up first.
    static let smallStep = 0.05
    /// Reps on top of the planned ones before a big step in weight.
    static let extraReps = 2
    /// A set this hard is repeated first.
    static let hardest = 9.5
    /// So many sessions in a row with missed reps at one weight, and it goes down by about this part.
    static let misses = 3, less = 0.1
    /// Days without the lift after which it starts again from last time's numbers.
    static let longestBreak = 28
}

extension Exercise {
    /// Snatch, clean, jerk, their variations and pulls depend on technique, and are planned another way. Seconds have no step yet.
    var goesUp: Bool {
        !timed && !["Snatch", "Clean", "Clean & jerk", "Pull"].contains(category) && !(category == "Jerk" && !name.lowercased().hasSuffix("press"))
    }
}

extension LiftDraft {
    /// Changes the suggested sets to the next step. `history`: this lift in earlier sessions, the last one first.
    /// Only the sets at the heaviest weight change: warm-ups and lighter sets stay as they were.
    mutating func takeNextStep(_ history: [Entry], planned: [PlannedSets], on day: String) {
        guard let exercise, exercise.goesUp, let last = history.first, planned.allSatisfy({ $0.isWarmup || $0.weightKg == nil }) else { return }
        let top = last.topWork
        guard top > 0 else { return }
        let atThisWeight = history.prefix { $0.topWork == top }
        // What was asked: the plan says it. Without one it is what the first session at this weight started with
        let plan = planned.filter { !$0.isWarmup }.flatMap { Array(repeating: $0.reps, count: $0.sets) }
        let first = atThisWeight.last?.sets.first { !$0.isWarmup && $0.weightKg == top }?.reps ?? 0
        func asked(_ i: Int) -> Int { plan.isEmpty ? first : plan[min(i, plan.count - 1)] }
        /// The fewest reps more than asked in a set at this weight; negative when some were missed.
        func extra(_ entry: Entry) -> Int { entry.lanes.flatMap { $0.enumerated().filter { $0.element.weightKg == top }.map { $0.element.reps - asked($0.offset) } }.min() ?? 0 }

        let done = extra(last), step = exercise.step ?? 2.5
        let didAllSets = plan.isEmpty || last.lanes.allSatisfy { $0.count >= plan.count }
        let wasHard = last.sets.contains { !$0.isWarmup && $0.weightKg == top && $0.rpe ?? 0 >= NextStep.hardest }
        var weight = top, reps = max(0, done), change: NextStep.Change?
        if done < 0 {
            let missed = atThisWeight.prefix { extra($0) < 0 }.count, less = max(1, (top * NextStep.less / step).rounded()) * step
            guard missed % NextStep.misses == 0, top - less >= (exercise.isBarbell ? 20 : step) else { return }
            (weight, change) = (top - less, .down(less))
        } else if didAllSets, !wasHard, let now = calendarDate(day), last.performedOn >= calendarDay(now, addingDays: -NextStep.longestBreak) {
            if step <= top * NextStep.smallStep || done >= NextStep.extraReps { (weight, reps, change) = (top + step, 0, .up(step)) } else { (reps, change) = (done + 1, .rep) }
        } else if plan.isEmpty { return } // the same numbers are there already

        var place: [Side?: Int] = [:], changed: [UUID: NextStep.Changed] = [:]
        for i in sets.indices where !sets[i].isWarmup {
            let n = place[sets[i].side, default: 0]
            place[sets[i].side] = n + 1
            guard sets[i].isSuggested, parseNumber(sets[i].weight) == top else { continue }
            let lane = last.lanes.first { $0.first?.side == sets[i].side } ?? last.lanes[0]
            let did = lane[min(n, lane.count - 1)].reps
            let before = NextStep.Numbers(weight: sets[i].weight, reps: String(plan.isEmpty ? did : max(asked(n), did)))
            (sets[i].weight, sets[i].reps) = (plain(weight), String(asked(n) + reps))
            changed[sets[i].id] = .init(last: before, next: .init(weight: sets[i].weight, reps: sets[i].reps))
        }
        if let change, !changed.isEmpty { nextStep = NextStep(change: change, sets: changed) }
    }

    /// The step, for as long as a set that isn't done still has it.
    public var stepToShow: NextStep? { sets.contains(where: hasStep) ? nextStep : nil }

    /// Last time's numbers again, for the sets that aren't done or typed in.
    public mutating func useLastTime() {
        for i in sets.indices where hasStep(sets[i]) {
            if let last = nextStep?.sets[sets[i].id]?.last { (sets[i].weight, sets[i].reps) = (last.weight, last.reps) }
        }
        nextStep = nil
    }

    /// Does this set still have the numbers of the next step? Warm-ups and lighter sets never do.
    public func hasStep(_ set: DraftSet) -> Bool {
        set.isSuggested && !set.isDone && nextStep?.sets[set.id]?.next == .init(weight: set.weight, reps: set.reps)
    }
}

private extension [PlannedSets] {
    /// The reps of the heaviest planned set. Nil when a weight is typed in: then nothing comes from last time.
    var asked: Int? {
        let work = filter { !$0.isWarmup }
        return work.allSatisfy { $0.weightKg == nil } ? work.map(\.reps).min() : nil
    }
}

private extension LiftDraft {
    mutating func clearWeights() {
        for i in sets.indices where sets[i].isSuggested && !sets[i].isWarmup { sets[i].weight = "" }
    }
}

private extension Entry {
    /// The reps of the working sets at the heaviest weight. Empty without weight.
    var topReps: [Int] { topWork > 0 ? sets.filter { !$0.isWarmup && $0.weightKg == topWork }.map(\.reps) : [] }
    var topWork: Double { sets.filter { !$0.isWarmup }.map(\.weightKg).max() ?? 0 }
    /// The working sets of each side, in order. One list when it was logged without sides.
    var lanes: [[LiftSet]] {
        let work = sets.filter { !$0.isWarmup }
        return [Side?.none, .left, .right].map { side in work.filter { $0.side == side } }.filter { !$0.isEmpty }
    }
}

extension Log {
    /// This lift in earlier sessions, the last one first: up to the day of this session, or all of them.
    func history(_ exercise: Int, before session: TrainingSession?) -> [Entry] {
        entries.filter { $0.exercise.id == exercise && (session == nil || $0.sessionId != session?.id && $0.performedOn <= session!.performedOn) }
            .sorted { ($0.performedOn, $0.createdAt) > ($1.performedOn, $1.createdAt) }
    }

    /// Picks an exercise in the draft and fills in its next step. Everything that shows or logs a planned lift uses this, so
    /// they all have the same numbers.
    public func pick(_ exercise: Exercise, planned: [PlannedSets] = [], in draft: inout LiftDraft, on day: String) {
        let all = history(exercise.id, before: session(draft.sessionId)), alike = like(planned, all, exercise, on: day), history = alike ?? all
        draft.pick(exercise, lastTime: history.first, planned: planned)
        if alike == nil, let last = history.first, Self.isTooLight(last, for: planned, exercise) { draft.clearWeights() } else { draft.takeNextStep(history, planned: planned, on: day) }
    }

    /// The sessions with about as many reps as the plan asks for, when the last of them is from the last six weeks (klift ADR 0065): 10 reps on Monday
    /// say little about 5 on Thursday. Nil when there are none.
    private func like(_ planned: [PlannedSets], _ history: [Entry], _ exercise: Exercise, on day: String) -> [Entry]? {
        guard let asked = planned.asked, !exercise.timed, let now = calendarDate(day) else { return nil }
        let alike = history.filter { $0.topReps.contains { (asked - 2...asked + 3).contains($0) } }
        return alike.first.flatMap { $0.performedOn >= calendarDay(now, addingDays: -42) ? alike : nil }
    }

    /// A heavy set (7 reps at most) after a session with many more: that weight would be far too light, and only you know the right one.
    private static func isTooLight(_ last: Entry, for planned: [PlannedSets], _ exercise: Exercise) -> Bool {
        guard let asked = planned.asked, asked <= RoutineGroup.heavyReps, !exercise.timed, let fewest = last.topReps.min() else { return false }
        return fewest > asked + 3
    }

    /// The lift the numbers of this draft come from: for a plan not always the last one.
    public func source(of draft: LiftDraft, before session: TrainingSession) -> Entry? {
        draft.basedOn.flatMap { id in entries.first { $0.id == id } } ?? draft.exercise.flatMap { lastTime($0.id, before: session) }
    }
}
