import Foundation

/// What the first screen starts with (klift ADR 0037): one thing to do now.
public enum FirstCard: Sendable {
    /// A session is open: go on with it.
    case open(TrainingSession)
    /// A session is open, but nothing was logged for hours: ask if it is over (klift ADR 0042).
    case forgotten(TrainingSession, Forgotten)
    /// Planned for today and still to do, a gym session or a run.
    case planned(PlannedWorkout)
    /// Nothing planned and nothing done today: Klift's suggestion.
    case suggestion(DueMuscles.Suggestion)
    /// Trained today, and nothing is left to do. Newest first.
    case done([TrainingSession], [Run], [Activity])
    /// Nothing to suggest yet.
    case empty
}

extension Log {
    /// An open session, then the plan in the order of the schedule. A suggestion is only for a day without a plan and without training.
    /// `wentOn`: when you said that you are still training. `touched`: by session, when a set was last ticked or typed in on this phone.
    public func firstCard(_ due: DueMuscles, now: Date, wentOn: [UUID: Date] = [:], touched: [UUID: Date] = [:]) -> FirstCard {
        let today = calendarDay(now)
        if let open = latestSessions.first(where: { $0.isOpen(at: now) }) {
            return forgotten(open, now: now, wentOn: wentOn[open.id], touched: touched[open.id]).map { .forgotten(open, $0) } ?? .open(open)
        }
        if let next = toDoToday(now: now).first {
            // A gym day without a routine: something that works what is due says more than "Gym"
            if next.isWeekly, next.body.kind == .gym, next.body.routineId == nil, let suggestion = due.suggestion { return .suggestion(suggestion) }
            // Only stretching is left and you didn't train yet. Without a gym week that says nothing about lifting: the suggestion comes first
            if next.body.isStretching, !hasGymWeek, !hasTrained(on: today), let suggestion = due.suggestion { return .suggestion(suggestion) }
            return .planned(next)
        }
        let sessions = training(on: today), ran = latestRuns.filter { $0.performedOn == today }
        let others = latestActivities.filter { $0.performedOn == today && $0.isTraining }
        if !sessions.isEmpty || !ran.isEmpty || !others.isEmpty { return .done(sessions, ran, others) }
        return due.suggestion.map(FirstCard.suggestion) ?? .empty
    }

    /// The sessions of a day with something in them: one without anything is not training.
    private func training(on day: String) -> [TrainingSession] {
        latestSessions.filter { $0.performedOn == day && (!entries(in: $0.id).isEmpty || !results(in: $0.id).isEmpty) }
    }

    private func hasTrained(on day: String) -> Bool {
        !training(on: day).isEmpty || runs.contains { $0.performedOn == day } || activities.contains { $0.performedOn == day && $0.isTraining }
    }

    /// Today's schedule that is still to do. With "Weights only" there are only gym days.
    public func toDoToday(now: Date) -> [PlannedWorkout] { hasSchedule ? toDo(on: calendarDay(now)) : [] }
}

/// One line of a session before it starts: a lift with its sets, or a WOD.
public struct PreviewLine: Identifiable, Equatable, Sendable {
    public let id: Int
    public let name: String
    /// Nil for a WOD.
    public let exercise: Exercise?
    /// Working sets.
    public let sets: Int
    /// The heaviest working set. 0 kg without weight.
    public let weight: Double
    public let reps: Int
    /// "+2.5 kg", when it isn't the same as last time.
    public var step: NextStep?
    /// The day of the lift that the step is counted from.
    public var lastDay: String?

    /// "145 kg × 5" or "8 reps". Empty for a WOD, and for a lift you never did.
    public var top: String { reps == 0 ? "" : exercise?.text(weight, reps) ?? "" }
}

extension Log {
    /// What a plan will fill in, with the next step from last time (klift ADR 0024, 0058).
    public func preview(_ items: [PlanItem], now: Date = .now) -> [PreviewLine] {
        items.enumerated().compactMap { index, item in
            switch item {
            case .wod(let id): return wod(id).map { PreviewLine(id: index, name: $0.name, exercise: nil, sets: 0, weight: 0, reps: 0) }
            case .lift(let id, let lines):
                guard let exercise = exercise(id) else { return nil }
                var draft = LiftDraft(sessionId: UUID())
                pick(exercise, planned: lines, in: &draft, on: calendarDay(now))
                let work = draft.sets.filter { !$0.isWarmup }.compactMap { set in parseNumber(set.reps).map { (weight: parseNumber(set.weight) ?? 0, reps: Int($0)) } }
                let top = work.max { ($0.weight, $0.reps) < ($1.weight, $1.reps) }
                return PreviewLine(id: index, name: exercise.shownName, exercise: exercise, sets: work.count, weight: top?.weight ?? 0, reps: top?.reps ?? 0, step: draft.stepToShow,
                                   lastDay: (draft.basedOn.flatMap { id in entries.first { $0.id == id } } ?? lastTime(id))?.performedOn)
            }
        }
    }

    /// The items of a suggestion, as starting it would plan them.
    public func plan(of suggestion: DueMuscles.Suggestion) -> [PlanItem] {
        switch suggestion.source {
        case .session(let session): planToRepeat(session.id)
        case .routine(let routine): plan(of: routine)
        }
    }

    /// Working sets done in a session, and how many there will be with what its plan still has.
    public func progress(of session: TrainingSession, steps: [Plan.Step]) -> (done: Int, planned: Int) {
        let done = entries(in: session.id).reduce(0) { $0 + $1.sets.count { !$0.isWarmup } }
        return (done, steps.reduce(done) { sum, step in
            guard case .lift(let id, let lines) = step.item, let exercise = exercise(id) else { return sum }
            return sum + plannedSets(exercise, lines: lines, in: session).count { !$0.isWarmup }
        })
    }
}
