import Foundation

/// What is done on a gym day, every week (klift ADR 0056). Which days are gym days is in `TrainingProfile.gymDays`.
public struct GymDay: Codable, Equatable, Identifiable, Sendable {
    /// 1 = Monday.
    public let weekday: Int
    public var routineId: UUID?
    /// "klift" when Klift made the routine.
    public var source: String
    /// Since when it is like this: Klift's routines are for four weeks.
    public var startsOn: String
    public var id: Int { weekday }

    public init(weekday: Int, routineId: UUID? = nil, source: String = "self", startsOn: String) {
        (self.weekday, self.routineId, self.source, self.startsOn) = (weekday, routineId, source, startsOn)
    }
}

extension PlannedWorkout {
    init(id: UUID, body: PlannedBody) { (self.id, self.body) = (id, body) }

    /// A day of the weekly plan as it is, which the server has no row for. It gets one when you change, move, skip or finish it.
    public var isWeekly: Bool { body.weeklyOn.map { id == Self.weeklyId($0, body.kind) } ?? false }

    /// The same for the same day, so a list keeps its place.
    static func weeklyId(_ day: String, _ kind: PlannedKind) -> UUID {
        UUID(uuidString: "00000000-0000-4000-8\(kind == .gym ? "001" : kind == .crossfit ? "002" : "003")-0000\(day.filter(\.isNumber))") ?? UUID()
    }
}

/// 1 = Monday.
public func weekday(of day: String) -> Int? { calendarDate(day).map { (gregorian.component(.weekday, from: $0) + 5) % 7 + 1 } }

extension Log {
    /// Days that repeat every week. A server that doesn't know them could not keep a change of one date.
    public var hasGymWeek: Bool { gymWeek != nil && profile.map { !$0.gymDays.isEmpty || !$0.crossfitDays.isEmpty } ?? false }

    /// Something repeats every week: gym days, or a stretching goal.
    var repeatsWeekly: Bool { hasGymWeek || stretchPlan != nil }

    /// There is something to show on days ahead, also for who only lifts.
    public var hasSchedule: Bool { showsRuns || repeatsWeekly }

    /// The gym days with what is done on them, Monday first.
    public var gymDays: [GymDay] {
        (profile?.gymDays ?? []).sorted().map { day in gymWeek?.first { $0.weekday == day } ?? GymDay(weekday: day, startsOn: "") }
    }

    /// Nil when the routine isn't there any more.
    public func routine(of day: GymDay) -> Routine? { day.routineId.flatMap { id in routines.first { $0.id == id } } }

    /// What the weekly plan says for one day. A row for that day takes its place: a date that was changed, moved, skipped or done, or a
    /// gym session you planned there yourself. Stretching comes last.
    func weekly(on day: String) -> [PlannedWorkout] { gymWeekly(on: day) + stretchWeekly(on: day) }

    private func gymWeekly(on day: String) -> [PlannedWorkout] {
        guard hasGymWeek, let profile, let weekday = weekday(of: day) else { return [] }
        return [(PlannedKind.gym, profile.gymDays), (.crossfit, profile.crossfitDays)].compactMap { kind, days in
            guard days.contains(weekday), !planned.contains(where: { $0.body.kind == kind && ($0.body.weeklyOn ?? $0.body.plannedOn) == day }) else { return nil }
            var body = PlannedBody(on: day, kind)
            body.weeklyOn = day
            if kind == .gym, let routine = gymDays.first(where: { $0.weekday == weekday }).flatMap(routine) { (body.routineId, body.title) = (routine.id, routine.name) }
            return PlannedWorkout(id: PlannedWorkout.weeklyId(day, kind), body: body)
        }
    }

    /// The days of the weekly plan that you skipped on this date. They can come back.
    public func skipped(on day: String) -> [PlannedWorkout] { planned.filter { $0.body.weeklyOn == day && $0.body.status == "skipped" } }

    /// The next gym session after today, with its day.
    public func nextGym(now: Date) -> PlannedWorkout? { upcoming(now: now).first { $0.body.kind == .gym && $0.body.plannedOn > calendarDay(now) } }

    /// The routines Klift made are four weeks old: time for other exercises.
    public func wantsNewGymWeek(now: Date) -> Bool {
        let before = calendarDay(now, addingDays: -28)
        return !routineGroups.isEmpty && gymDays.contains { $0.source == "klift" && routine(of: $0) != nil && $0.startsOn <= before }
    }

    public mutating func put(_ answer: GymWeekAnswer) { (profile, gymWeek, routines) = (answer.profile, answer.gymWeek, answer.routines) }
}

/// All gym days, as the server gets them: a day that isn't here is no gym day any more.
public struct GymWeekBody: Encodable, Sendable {
    struct NewRoutine: Encodable { let id: UUID; let name: String; let items: [RoutineDraft.PlannedItem] }
    struct Day: Encodable { let weekday: Int; let routineId: UUID?; let routine: NewRoutine?; let source, startsOn: String }
    let days: [Day]

    /// Routines you have.
    public init(_ days: [GymDay]) { self.days = days.map { Day(weekday: $0.weekday, routineId: $0.routineId, routine: nil, source: $0.source, startsOn: $0.startsOn) } }

    /// Routines Klift made. They have an id already, so sending them again never makes a second one.
    public init(_ week: GymWeekPlan, in log: Log, from day: String) throws {
        days = try week.days.map { planned in
            let made = planned.made
            let routine = try made.map { choice in
                let body = try RoutineDraft(choice.routine).body(in: log)
                return NewRoutine(id: choice.id, name: planned.name, items: body.items)
            }
            return Day(weekday: planned.weekday, routineId: nil, routine: routine, source: made == nil ? "self" : "klift", startsOn: day)
        }
    }
}

public struct GymWeekAnswer: Decodable, Sendable {
    let profile: TrainingProfile
    let gymWeek: [GymDay]
    let routines: [Routine]
}

extension API {
    public func save(_ week: GymWeekBody) async throws -> GymWeekAnswer { try await put("gym-week", week) }
}
