import Foundation

/// A planned run after today that changes with today's run.
public struct NextRun: Identifiable, Equatable, Sendable {
    public let before: PlannedWorkout
    public let after: PlannedBody
    public var id: UUID { before.id }

    /// "Long run 17 km" on its day goes to another day, gets easy, or gets shorter.
    public var change: RunChange {
        if after.plannedOn != before.body.plannedOn { return .move(after.plannedOn) }
        return after.runKind != before.body.runKind ? .easier(after.distanceM ?? 0) : .shorter(after.distanceM ?? 0)
    }
}

/// What a check-in that shortens or skips today's run does to the runs after it (klift ADR 0077). Fixed rules, on the phone: why it changed is never sent.
///
/// - After a bad night, or when you are tired, very sore, ill or in pain, a hard run tomorrow goes to a free day later that week, or becomes an easy run.
/// - The plan grows from what you run, and not from what it said. The limits are those of the planner (`app/planner.py`): no run more than 10% longer than the longest
///   before it, 7% from 10 km on, in the whole plan; and next week not more than 10% above the biggest before it. The weeks after that stay: one missed run says
///   little about them. Only the growth that came from what you now miss goes away, never more.
/// - What you miss is never added to another run. Nothing gets longer, faster or harder, and nothing goes to an earlier day.
/// - Only runs that Klift planned change. A race never does, and a hard run keeps its distance.
extension Log {
    /// The weeks and runs that count as "what you run now", as on the server.
    private static let weeksBack = 4
    /// The most an easy run gets shorter for the sake of its week, the same as when the check-in shortens one.
    private static let leastShare = 0.7
    private static let leastM = 2_000

    public func nextRuns(after change: RunChange, of workout: PlannedWorkout, _ me: CheckIn, now: Date) -> [NextRun] {
        switch change {
        case .keep, .move: return []
        case .easier, .shorter, .rest: break
        }
        let today = calendarDay(now)
        let before = planned.filter { $0.id != workout.id && $0.body.kind == .run && $0.body.status == "planned" && $0.body.plannedOn > today }
            .sorted { ($0.body.plannedOn, $0.id.uuidString) < ($1.body.plannedOn, $1.id.uuidString) }
        var after = before.map(\.body)
        restFirst(&after, before, me, now: now)
        if workout.body.runKind != .race {
            let asPlanned = workout.body.distanceM ?? 0
            growFromWhatYouRun(&after, before, today: (asPlanned, change == .rest ? 0 : min(asPlanned, workout.body.after(change).distanceM ?? 0)), now: now)
        }
        return zip(before, after).filter { $0.body != $1 }.map { NextRun(before: $0, after: $1) }
    }

    /// One more night before the hard run.
    private func restFirst(_ after: inout [PlannedBody], _ before: [PlannedWorkout], _ me: CheckIn, now: Date) {
        guard me.isTired || me.isShortNight || me.isVeryShortNight || me.soreness == .very || me.hasPain || me.isIll else { return }
        let tomorrow = calendarDay(now, addingDays: 1)
        for (i, run) in before.enumerated() where run.body.plannedOn == tomorrow && run.body.isHard && run.body.isKlifts {
            after[i] = run.body.after(freeDay(for: run, now: now).map { .move($0) } ?? .easier(run.body.distanceM ?? 0))
        }
    }

    /// Goes through the plan twice at once: as it was, and with what you really run. A run gets shorter by what it can't grow any more.
    private func growFromWhatYouRun(_ after: inout [PlannedBody], _ before: [PlannedWorkout], today: (old: Int, new: Int), now: Date) {
        let day = calendarDay(now), since = thisWeek(now, addingWeeks: -Self.weeksBack)[0]
        // what was run, and runs marked as done that are not in the log
        let marked = planned.filter { plan in
            plan.body.kind == .run && plan.body.status == "done" && plan.body.plannedOn >= since && plan.body.plannedOn <= day && !runs.contains { $0.performedOn == plan.body.plannedOn }
        }
        let done = runs.filter { $0.performedOn >= since && $0.performedOn <= day }.map { (day: $0.performedOn, metres: $0.distanceM) } + marked.map { (day: $0.body.plannedOn, metres: $0.body.distanceM ?? 0) }
        // until the log goes back three weeks your own answers count, as on the server
        let isNew = !runs.contains { $0.performedOn <= calendarDay(now, addingDays: -21) }

        let longestRun = max(done.map(\.metres).max() ?? 0, isNew ? profile?.longestRunM ?? 0 : 0)
        var longest = (old: max(longestRun, today.old), new: max(longestRun, today.new))
        for i in before.indices where before[i].body.runKind != .race {
            let metres = before[i].body.distanceM ?? 0, over = Self.over(metres, Self.longest(after: longest.old), Self.longest(after: longest.new))
            if over > 0, before[i].body.isKlifts, !before[i].body.isHard { after[i] = after[i].cut(to: Self.rounded(metres - over)) }
            longest = (max(longest.old, metres), max(longest.new, after[i].distanceM ?? 0))
        }

        // Next week. What is still too much comes from its easy runs: the long and the hard run matter most
        let thisOne = thisWeek(now)[0], next = thisWeek(now, addingWeeks: 1)[0]
        func indices(_ week: String) -> [Int] { before.indices.filter { KliftKit.monday(of: before[$0].body.plannedOn) == week && before[$0].body.runKind != .race } }
        func metres(_ runs: [Int], _ plan: [PlannedBody]) -> Int { runs.reduce(0) { $0 + (plan[$1].distanceM ?? 0) } }
        let weeks = Dictionary(grouping: done) { KliftKit.monday(of: $0.day) }.mapValues { $0.reduce(0) { $0 + $1.metres } }
        let usual = max(weeks.filter { $0.key < thisOne }.values.max() ?? 0, isNew ? profile?.weeklyRunM ?? 0 : 0)
        let rest = (weeks[thisOne] ?? 0) + metres(indices(thisOne), after) // of this week, without today's run
        let inNext = indices(next), asPlanned = metres(inNext, before.map(\.body))
        var left = metres(inNext, after) - asPlanned + Self.over(asPlanned, max(usual, rest + today.old) * 110 / 100, max(usual, rest + today.new) * 110 / 100)
        let easy = inNext.filter { before[$0].body.runKind == .easy && before[$0].body.isKlifts }.sorted { (after[$0].distanceM ?? 0, $0) < (after[$1].distanceM ?? 0, $1) }
        for (n, i) in easy.enumerated() where left >= 500 { // the steps of the planner: less than that says nothing
            let metres = after[i].distanceM ?? 0, least = max(min(metres, Self.leastM), Self.rounded(Int(Double(before[i].body.distanceM ?? 0) * Self.leastShare)))
            after[i] = after[i].cut(to: max(least, Self.rounded(metres - left / (easy.count - n))))
            left -= metres - (after[i].distanceM ?? 0)
        }
    }

    /// The longest run after one of this many metres.
    private static func longest(after metres: Int) -> Int { metres * (metres >= 10_000 ? 107 : 110) / 100 }

    /// How much of it was only possible with the old limit.
    private static func over(_ metres: Int, _ old: Int, _ new: Int) -> Int { max(0, min(metres, old) - new) }

    /// Down to 500 m, and to 100 m under 5 km, as the planner does.
    private static func rounded(_ metres: Int) -> Int { let step = metres >= 5_000 ? 500 : 100; return max(0, metres) / step * step }
}

extension PlannedBody {
    /// Klift planned it, so Klift may change it.
    var isKlifts: Bool { source != "self" }

    /// The same run, but shorter. A long run that ends at race pace loses it from the easy part before that.
    func cut(to metres: Int) -> PlannedBody {
        guard let old = distanceM, metres > 0, metres < old else { return self }
        var run = self
        if let first = steps.first {
            guard let length = first.distanceM, first.repeats == 1, length > old - metres else { return after(.shorter(metres)) }
            run.steps[0] = RunStep(block: first.block, repeats: 1, kind: first.kind, distanceM: length - (old - metres), durationS: nil, paceFastS: first.paceFastS, paceSlowS: first.paceSlowS)
        }
        run.distanceM = metres
        run.title = title.replacingOccurrences(of: kilometres(old), with: kilometres(metres))
        return run
    }
}
