import Foundation

public enum PlannedKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case gym, wod = "crossfit", run, other // the word in the API stays: installed apps use it (klift ADR 0073)
    public var id: String { rawValue }
    /// For the screen.
    public var name: String { switch self { case .gym: tr("Gym"); case .wod: tr("WOD"); case .run: tr("Run"); case .other: tr("Other") } }
    /// The English title: what is stored, sent and compared (klift ADR 0077).
    public var apiTitle: String { switch self { case .gym: "Gym"; case .wod: "WOD"; case .run: "Run"; case .other: "Other" } }
    public init(from decoder: any Decoder) throws {
        self = PlannedKind(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .other
    }
}

/// A step of a planned run. Steps with the same block are repeated together.
public struct RunStep: Codable, Equatable, Sendable {
    public let block, repeats: Int
    public let kind: String
    public let distanceM, durationS: Int?
    /// Seconds per kilometre (klift ADR 0035).
    public let paceFastS, paceSlowS: Int?

    var length: String {
        let long = distanceM.map { $0 < 1000 ? "\($0) m" : kilometres($0) } ?? durationS.map(clock) ?? ""
        return paceText(paceFastS, paceSlowS).map { tr("\(long) at \($0)") } ?? long
    }
}

/// "5:48–6:21 /km", or nil without a pace.
func paceText(_ fast: Int?, _ slow: Int?) -> String? {
    guard let fast, let slow else { return nil }
    return fast == slow ? "\(clock(fast)) /km" : "\(clock(fast))–\(clock(slow)) /km"
}

/// Something on the schedule, as the server gets it.
public struct PlannedBody: Codable, Equatable, Sendable {
    public var plannedOn: String
    public var kind: PlannedKind
    public var title = ""
    public var notes = ""
    public var routineId: UUID?
    public var runKind: RunKind?
    public var distanceM, durationS: Int?
    public var paceFastS, paceSlowS: Int?
    public var source = "self"
    public var status = "planned"
    public var steps: [RunStep] = []
    /// The day of the weekly plan it takes the place of (klift ADR 0056).
    public var weeklyOn: String?
    /// A route to keep with a planned run. Nil = not sent, and the server keeps what it has. The server's answers don't have it.
    public var route: RunRoute?
    /// It has one: `API.route(ofPlanned:)`. Nil from a server that doesn't know routes. Never sent.
    public var hasRoute: Bool?

    public init(on day: String, _ kind: PlannedKind) { (plannedOn, self.kind) = (day, kind) }

    /// `name` in English: what to save when a plan's name becomes the title of a session or anything else that is stored.
    public var apiName: String {
        if !title.isEmpty { return title }
        guard kind == .run else { return kind.apiTitle }
        return [(runKind ?? .other).apiTitle, distanceM.map { "\(plain(Double($0) / 1000)) km" }].compactMap(\.self).joined(separator: " ")
    }

    /// Its title, or what it is.
    public var name: String {
        if !title.isEmpty {
            if source != "self" { return ServerText.planTitle(title) }
            // a stretching day, or an activity chosen in the schedule, is stored with its English name
            if kind == .other, let known = ActivityKind.allCases.first(where: { $0 != .other && $0.apiTitle == title }) { return known.name }
            return title
        }
        guard kind == .run else { return kind.name }
        return [(runKind ?? .other).name, distanceM.map(kilometres)].compactMap(\.self).joined(separator: " ")
    }

    /// The notes to show: Klift's own are translated.
    public var shownNotes: String { source == "self" ? notes : ServerText.planNote(notes) }

    /// The pace of the whole run. A run with steps has it in the steps.
    public var pace: String? { paceText(paceFastS, paceSlowS) }

    /// "Warm-up 1.5 km · 6 × (400 m at 4:34–4:45 /km, 200 m easy) · Cool-down 1 km"
    public var stepText: String {
        var blocks: [[RunStep]] = []
        for step in steps { if blocks.last?.first?.block == step.block { blocks[blocks.count - 1].append(step) } else { blocks.append([step]) } }
        return blocks.map { block in
            let parts = block.map { step in
                switch step.kind {
                case "warmup": tr("Warm-up \(step.length)")
                case "cooldown": tr("Cool-down \(step.length)")
                case "recovery": tr("\(step.length) easy")
                default: step.length
                }
            }.joined(separator: ", ")
            guard let times = block.first?.repeats, times > 1 else { return parts }
            return block.count > 1 ? "\(times) × (\(parts))" : "\(times) × \(parts)"
        }.joined(separator: " · ")
    }

    /// Another distance or kind makes it another run: Klift's title, steps and, for another kind, its pace no longer fit.
    public mutating func change(distance metres: Int?, _ kind: RunKind) {
        guard metres != distanceM || kind != runKind else { return }
        hasRoute = hasRoute.map { _ in false } // the server drops a route that no longer fits
        if kind != runKind { (paceFastS, paceSlowS) = (nil, nil) }
        (distanceM, runKind, title, steps) = (metres, kind, source == "self" ? title : "", [])
    }

    /// Another routine brings its name, unless you gave this day a name of its own.
    public mutating func choose(_ routine: Routine?, in log: Log) {
        let old = log.routines.first { $0.id == routineId }
        if title.trimmed.isEmpty || title == old?.name { title = routine?.name ?? "" }
        routineId = routine?.id
    }

    /// Another kind, in a plan that was `saved` like this. When it was a run that Klift planned, Klift's title and notes don't fit a gym day: they go, and what you
    /// wrote stays. It is your plan from then on, or the next run plan would delete it. Going back to the run brings back what was there.
    public mutating func change(to new: PlannedKind, saved: PlannedBody, in log: Log) {
        defer { kind = new }
        guard saved.kind == .run, saved.source != "self", (kind == .run) != (new == .run) else { return }
        if new == .run {
            choose(nil, in: log)
            source = saved.source
            if title.isEmpty, (distanceM, runKind) == (saved.distanceM, saved.runKind), steps == saved.steps { title = saved.title }
            if notes.isEmpty { notes = saved.notes }
        } else {
            source = "self"
            if title == saved.title { title = "" }
            if notes == saved.notes { notes = "" }
        }
    }

    /// Without what only one of the phone and the server has, to compare the two.
    var withoutRoute: PlannedBody {
        var body = self
        (body.route, body.hasRoute) = (nil, nil)
        return body
    }

    /// Only what fits its kind goes to the server.
    func checked() throws -> PlannedBody {
        var body = self
        (body.title, body.notes) = (title.trimmed, notes.trimmed)
        body.hasRoute = nil // the server's to say
        if kind != .run {
            (body.runKind, body.distanceM, body.durationS, body.steps) = (nil, nil, nil, [])
            (body.paceFastS, body.paceSlowS) = (nil, nil)
            body.route = nil
        }
        if kind != .gym { body.routineId = nil }
        if kind != .gym, kind != .wod, !body.isStretching { body.weeklyOn = nil }
        if let distanceM = body.distanceM, !(1...500_000).contains(distanceM) { throw DraftProblem(message: tr("Check the distance")) }
        return body
    }
}

public struct PlannedWorkout: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public var body: PlannedBody

    private enum Key: CodingKey { case id }
    public init(from decoder: any Decoder) throws {
        id = try decoder.container(keyedBy: Key.self).decode(UUID.self, forKey: .id)
        body = try PlannedBody(from: decoder)
    }
    public func encode(to encoder: any Encoder) throws {
        try body.encode(to: encoder)
        var container = encoder.container(keyedBy: Key.self)
        try container.encode(id, forKey: .id)
    }
}

/// How much help you want. `coach` is the AI level, which the app does not offer yet.
public enum HelpLevel: String, Codable, CaseIterable, Identifiable, Sendable {
    case lifts, journal, runs, coach
    public var id: String { rawValue }
    public static let offered: [HelpLevel] = [.lifts, .journal, .runs]
    public init(from decoder: any Decoder) throws {
        self = HelpLevel(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .runs
    }
}

public enum RunGoal: String, Codable, CaseIterable, Identifiable, Sendable {
    case none, fitness, five = "5k", ten = "10k", half, marathon
    public var id: String { rawValue }
    public var name: String {
        switch self {
        case .none: tr("No goal")
        case .fitness: tr("Get fitter")
        case .five: tr("5 km")
        case .ten: tr("10 km")
        case .half: tr("Half marathon")
        case .marathon: tr("Marathon")
        }
    }
    public var isRace: Bool { metres != nil }
    public var metres: Double? {
        switch self {
        case .none, .fitness: nil
        case .five: 5_000
        case .ten: 10_000
        case .half: 21_097.5
        case .marathon: 42_195
        }
    }

    /// The race at an even pace, and the pace of a race time. Both in seconds; the pace is per kilometre.
    public func time(atPace pace: Int) -> Int? { metres.map { Int((Double(pace) * $0 / 1000).rounded()) } }
    public func pace(forTime seconds: Int) -> Int? { metres.map { Int((Double(seconds) * 1000 / $0).rounded()) } }
    public init(from decoder: any Decoder) throws {
        self = RunGoal(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .none
    }
}

/// The answers to the first questions. PUT replaces them all, so what the app doesn't ask (goal time, watch) is sent back as it was.
public struct TrainingProfile: Codable, Equatable, Sendable {
    public var level: HelpLevel
    public var gymDays: [Int] = [] // 1 = Monday
    public var wodDays: [Int] = []
    public var runsPerWeek = 0
    public var weeklyRunM, longestRunM: Int?
    public var goal = RunGoal.none
    public var goalOn: String?
    public var goalTimeS: Int?
    public var watch = "none"
    /// Nil from a server that doesn't know them, and then they are not sent either (klift ADR 0046).
    public var otherDays: [OtherDay]?

    public init(level: HelpLevel) { self.level = level }

    /// The names of the API, in camel case. `wodDays` has another one there, which installed apps use (klift ADR 0073).
    private enum CodingKeys: String, CodingKey {
        case level, gymDays, wodDays = "crossfitDays", runsPerWeek, weeklyRunM, longestRunM, goal, goalOn, goalTimeS, watch, otherDays
    }
}

/// The paces of the next plan, what they come from, and if the goal time is within reach. The estimate is for planning only: it is
/// never a record (klift ADR 0005, 0035).
public struct GoalCheck: Decodable, Equatable, Sendable {
    public struct Range: Decodable, Equatable, Sendable {
        public let fastS, slowS: Int
        public var text: String { paceText(fastS, slowS) ?? "" }
    }
    public struct Paces: Decodable, Equatable, Sendable { public let easy, tempo, intervals, race: Range? }
    public let basedOn: String?
    public let goalTimeS, estimateS: Int?
    public let tooFast: Bool
    public let paces: Paces
    /// What week 1 starts from: your runs of the last four weeks, or your answers. Nil from an older server.
    public let weeklyM, longestM: Int?
    public let fromLog: Bool?

    /// The estimate in whole minutes, rounded up: a time to suggest.
    public var suggestedS: Int? { estimateS.map { ($0 + 59) / 60 * 60 } }
}

/// The race is far beyond the training: the longest run is under 60% of it.
public struct RaceGap: Equatable, Sendable { public let longest, race: Int }

extension Log {
    public var showsRuns: Bool { profile.map { $0.level != .lifts } ?? false }
    public var plansRuns: Bool { profile.map { $0.level == .runs || $0.level == .coach } ?? false }

    public mutating func put(_ workout: PlannedWorkout) {
        if let i = planned.firstIndex(where: { $0.id == workout.id }) { planned[i] = workout } else { planned.append(workout) }
    }

    public mutating func removePlanned(_ id: UUID) { planned.removeAll { $0.id == id } }

    /// An accepted plan takes the place of what Klift planned from `day` on and is still to do, as on the server.
    public mutating func accept(_ new: [PlannedWorkout], from day: String) {
        planned.removeAll { $0.body.plannedOn >= day && $0.body.source != "self" && $0.body.status == "planned" && $0.body.weeklyOn == nil }
        planned += new
    }

    /// Marked as done, or simply done: a run, a lift, a WOD or the same activity that day.
    public func isDone(_ workout: PlannedWorkout) -> Bool {
        let body = workout.body
        if body.status != "planned" { return body.status == "done" }
        switch body.kind {
        case .run: return runs.contains { $0.performedOn == body.plannedOn }
        case .gym: return entries.contains { $0.performedOn == body.plannedOn }
        case .wod: return results.contains { $0.performedOn == body.plannedOn }
        case .other: return activities.contains { $0.performedOn == body.plannedOn && Self.normal($0.apiName) == Self.normal(body.title) }
        }
    }

    /// Still to do on that day, with what repeats every week.
    public func toDo(on day: String) -> [PlannedWorkout] {
        inOrder((planned + weekly(on: day)).filter { $0.body.plannedOn == day && $0.body.status == "planned" && !isDone($0) && isShown($0) })
    }

    /// The order of one day: stretching goes after everything else, so that it isn't done before lifting.
    func inOrder(_ day: [PlannedWorkout]) -> [PlannedWorkout] {
        let day = legsFirst(day)
        return day.filter { !$0.body.isStretching } + day.filter(\.body.isStretching)
    }

    /// Lifting for the legs goes before an easy run on the same day: they get stronger that way, and the run doesn't suffer. A long or hard run needs
    /// fresh legs and stays first (klift ADR 0064).
    func legsFirst(_ day: [PlannedWorkout]) -> [PlannedWorkout] {
        guard let run = day.firstIndex(where: { $0.body.kind == .run }), !day.contains(where: { $0.body.kind == .run && $0.body.isBig }) else { return day }
        let legs = day[run...].filter(isForLegs)
        return legs.isEmpty ? day : day[..<run] + legs + day[run...].filter { !isForLegs($0) }
    }

    /// From this many working sets on a routine is for the legs, the same as `LEG_DAY_SETS` on the server.
    private static let legDaySets = 4.0

    /// A gym session with a routine that works the legs. Half a set when they only help, and 3 sets for a WOD or a lift without planned sets.
    func isForLegs(_ workout: PlannedWorkout) -> Bool {
        guard workout.body.kind == .gym, let routine = routines.first(where: { $0.id == workout.body.routineId }) else { return false }
        let legs = MuscleGroup.legs.muscles
        let sets: Double = routine.items.reduce(0) { sum, item in
            guard let muscles = item.exerciseId.flatMap(exercise)?.muscles ?? item.wodId.flatMap(wod)?.muscles else { return sum }
            let share = legs.contains(where: muscles.isPrimary) ? 1.0 : legs.contains(where: muscles.isSecondary) ? 0.5 : 0
            let planned = item.sets.reduce(0) { $0 + ($1.isWarmup ? 0 : $1.sets) }
            return sum + share * Double(planned > 0 ? planned : 3)
        }
        return sets >= Self.legDaySets
    }

    /// Someone with "Weights only" has gym days, but no runs.
    private func isShown(_ workout: PlannedWorkout) -> Bool { profile?.level != .lifts || workout.body.kind != .run }

    /// The first day after today with something on it.
    public func nextPlanned(now: Date) -> (day: String, workouts: [PlannedWorkout])? {
        let today = calendarDay(now), weekly = repeatsWeekly ? (1..<Self.weeksAhead * 7).map { calendarDay(now, addingDays: $0) } : []
        for day in Set(planned.map(\.body.plannedOn).filter { $0 > today } + weekly).sorted() {
            let workouts = toDo(on: day)
            if !workouts.isEmpty { return (day, workouts) }
        }
        return nil
    }

    /// Klift's plan reaches past today.
    public func hasRunPlan(now: Date) -> Bool {
        planned.contains { $0.body.source != "self" && $0.body.status == "planned" && $0.body.plannedOn > calendarDay(now) }
    }

    /// Nil when there is no race in the plan, or it is within reach. A long run you did in the last four weeks counts too, so a plan
    /// for the last week before a race doesn't warn someone who is ready. Before any run is logged, your own answer counts.
    public func raceGap(in plan: [PlannedBody], now: Date) -> RaceGap? {
        guard let race = plan.first(where: { $0.runKind == .race })?.distanceM else { return nil }
        let since = calendarDay(now, addingDays: -28)
        let done = runs.filter { $0.performedOn >= since }.map(\.distanceM).max() ?? (runs.isEmpty ? profile?.longestRunM : nil) ?? 0
        let longest = max(done, plan.filter { $0.runKind != .race }.compactMap(\.distanceM).max() ?? 0)
        return longest * 100 < race * 60 ? RaceGap(longest: longest, race: race) : nil
    }
}

/// The Monday of the week a day is in.
public func monday(of day: String) -> String { calendarDate(day).map { thisWeek($0)[0] } ?? day }
