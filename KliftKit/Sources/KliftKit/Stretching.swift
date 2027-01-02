import Foundation

/// Stretching towards one goal (klift ADR 0068). Fixed rules make each session: the stage from what was measured, the seconds of a hold from how the last
/// sessions felt. Nothing is estimated, and no date is promised.
public enum StretchGoal: String, Codable, CaseIterable, Identifiable, Sendable {
    case toeTouch = "toe_touch", frontSplit = "front_split", middleSplit = "middle_split"

    public var id: String { rawValue }
    public var name: String { switch self { case .toeTouch: tr("Touch your toes"); case .frontSplit: tr("Front split"); case .middleSplit: tr("Middle split") } }
    public var about: String {
        switch self {
        case .toeTouch: tr("Fingertips to the floor, with straight legs")
        case .frontSplit: tr("One leg in front, one behind")
        case .middleSplit: tr("Legs out to both sides")
        }
    }
    /// The stretch whose picture shows the goal.
    public var picture: String { switch self { case .toeTouch: "fold"; case .frontSplit: "front_split"; case .middleSplit: "middle_split" } }
    /// What the cm are, and what 0 is.
    public var measuring: String {
        switch self {
        case .toeTouch: tr("Stand with straight legs and reach down slowly. Measure from your fingertips to the floor. 0 is touching it.")
        case .frontSplit: tr("Go down as far as you can hold. Measure from your hips to the floor. 0 is all the way down. Left is with your left leg in front.")
        case .middleSplit: tr("Go down as far as you can hold. Measure from your hips to the floor. 0 is all the way down.")
        }
    }
    /// Measured with each leg in front.
    public var hasSides: Bool { self == .frontSplit }

    /// The stretches of stage 1, 2 or 3.
    public func stretches(stage: Int) -> [String] {
        let stages = switch self {
        case .toeTouch: [["calf", "strap", "soft_fold"], ["calf", "heel_up", "fold"], ["down_dog", "seated_fold", "fold"]]
        case .frontSplit: [["lunge", "half_split", "strap"], ["lunge", "half_split", "split_blocks"], ["couch", "half_split", "front_split"]]
        case .middleSplit: [["butterfly", "side_lunge", "wall_straddle"], ["butterfly", "side_lunge", "straddle"], ["side_lunge", "straddle", "middle_split"]]
        }
        return stages[min(3, max(1, stage)) - 1]
    }

    /// The more there is to go, the earlier the stage.
    public func stage(toGo cm: Double) -> Int {
        let (far, near): (Double, Double) = switch self { case .toeTouch: (15, 5); case .frontSplit: (30, 12); case .middleSplit: (40, 15) }
        return cm > far ? 1 : cm > near ? 2 : 3
    }
}

public enum StretchFeel: String, Codable, CaseIterable, Identifiable, Sendable {
    case easy, good, tooMuch = "too_much"
    public var id: String { rawValue }
    public var name: String { switch self { case .easy: Language.current == .spanish ? "Fácil" : "Easy"; case .good: tr("Good"); case .tooMuch: tr("Too much") } }
}

public struct StretchPlan: Codable, Equatable, Sendable {
    public var goal: StretchGoal
    /// 1 = Monday.
    public var days: [Int]
    public var startedOn: String

    public init(goal: StretchGoal, days: [Int], startedOn: String) { (self.goal, self.days, self.startedOn) = (goal, days.sorted(), startedOn) }
}

/// How far there is to go, on one day.
public struct StretchCheck: Codable, Equatable, Identifiable, Sendable {
    public let goal: StretchGoal
    public let measuredOn: String
    public let cm, leftCm, rightCm: Double?
    public var id: String { "\(goal.rawValue) \(measuredOn)" }

    public init(goal: StretchGoal, measuredOn: String, cm: Double? = nil, leftCm: Double? = nil, rightCm: Double? = nil) {
        (self.goal, self.measuredOn, self.cm, self.leftCm, self.rightCm) = (goal, measuredOn, cm, leftCm, rightCm)
    }

    /// For the front split the side that has the most to go.
    public var toGo: Double { [cm, leftCm, rightCm].compactMap(\.self).max() ?? 0 }

    /// Each side that was measured; one without a side for the other goals.
    public var values: [StretchValue] {
        [(Side?.none, cm), (.left, leftCm), (.right, rightCm)].compactMap { side, cm in cm.map { StretchValue(side: side, cm: $0) } }
    }
}

public struct StretchValue: Equatable, Identifiable, Sendable {
    public let side: Side?
    public let cm: Double
    public var id: String { side?.rawValue ?? "" }
    public var sideName: String? { side.map { $0 == .left ? tr("Left") : tr("Right") } }
}

/// The goal and what was measured, as the server has them. A goal that this version doesn't know is left out: the log must still open.
public struct Stretching: Codable, Equatable, Sendable {
    public var plan: StretchPlan?
    /// All of them, oldest first.
    public var checks: [StretchCheck]

    public init(plan: StretchPlan? = nil, checks: [StretchCheck] = []) { (self.plan, self.checks) = (plan, checks) }

    private enum Key: CodingKey { case plan, checks }
    private struct Known: Decodable {
        let check: StretchCheck?
        init(from decoder: any Decoder) throws { check = try? StretchCheck(from: decoder) }
    }

    public init(from decoder: any Decoder) throws {
        let box = try decoder.container(keyedBy: Key.self)
        plan = try? box.decodeIfPresent(StretchPlan.self, forKey: .plan)
        checks = try box.decodeIfPresent([Known].self, forKey: .checks)?.compactMap(\.check) ?? []
    }
}

/// What a logged stretching activity was.
public struct StretchDone: Codable, Equatable, Sendable {
    /// Nil without a goal.
    public let goal: StretchGoal?
    public let stage: Int?
    public let holdS: Int
    /// Nil when it was stopped early, or you didn't say.
    public let feel: StretchFeel?

    public init(goal: StretchGoal?, stage: Int?, holdS: Int, feel: StretchFeel?) { (self.goal, self.stage, self.holdS, self.feel) = (goal, stage, holdS, feel) }

    private enum Key: CodingKey { case goal, stage, holdS, feel }

    /// A goal or a feel that this version doesn't know reads as none.
    public init(from decoder: any Decoder) throws {
        let box = try decoder.container(keyedBy: Key.self)
        goal = try? box.decodeIfPresent(StretchGoal.self, forKey: .goal)
        stage = try box.decodeIfPresent(Int.self, forKey: .stage)
        holdS = try box.decode(Int.self, forKey: .holdS)
        feel = try? box.decodeIfPresent(StretchFeel.self, forKey: .feel)
    }

    /// Every key, also without a value.
    public func encode(to encoder: any Encoder) throws {
        var box = encoder.container(keyedBy: Key.self)
        try box.encode(goal, forKey: .goal)
        try box.encode(stage, forKey: .stage)
        try box.encode(holdS, forKey: .holdS)
        try box.encode(feel, forKey: .feel)
    }
}

// MARK: - The stretches

public struct Stretch: Identifiable, Equatable, Sendable {
    public let id, name, how, works: String
    /// What follows "Left" or "Right". Nil when both are done at once.
    public let sided: String?

    private init(_ id: String, _ name: String, _ works: String, _ sided: String?, _ how: String) {
        (self.id, self.name, self.works, self.sided, self.how) = (id, name, works, sided, how)
    }

    /// "Left leg back"
    public func text(of side: Side?) -> String? {
        guard let side, let sided else { return nil }
        let left = side == .left
        return switch sided {
        case "leg back": left ? tr("Left leg back") : tr("Right leg back")
        case "leg up": left ? tr("Left leg up") : tr("Right leg up")
        case "leg in front": left ? tr("Left leg in front") : tr("Right leg in front")
        case "hand on the wall": left ? tr("Left hand on the wall") : tr("Right hand on the wall")
        case "leg bent": left ? tr("Left leg bent") : tr("Right leg bent")
        default: left ? tr("Left leg straight") : tr("Right leg straight")
        }
    }

    /// One that is gone, in a clock that was kept, is the first one.
    public static func of(_ id: String) -> Stretch { all.first { $0.id == id } ?? all[0] }

    /// By name or by what it works. All of them for no text.
    public static func matching(_ filter: String) -> [Stretch] {
        let query = activityKey(filter)
        if query.isEmpty { return all }
        let english = Language.$override.withValue(.english) { all }, spanish = Language.$override.withValue(.spanish) { all }
        return all.enumerated().filter { index, _ in
            [english[index], spanish[index]].contains { activityKey("\($0.name) \($0.works)").contains(query) }
        }.map(\.element)
    }

    /// In the app's language. Each list is made once, in the language it is for.
    public static var all: [Stretch] { Language.current == .spanish ? inSpanish : inEnglish }
    private static let inEnglish = list(), inSpanish = list()

    private static func list() -> [Stretch] { [
        .init("calf", tr("Calf stretch"), tr("Calves"), "leg back", tr("Hands on a wall, one foot back. Keep that heel down and the knee straight.")),
        .init("strap", tr("Leg up with a towel"), tr("Hamstrings"), "leg up", tr("Lie on your back with a towel around one foot. Raise that leg, straight, until it pulls. The other leg stays on the floor.")),
        .init("soft_fold", tr("Fold with soft knees"), tr("Hamstrings and back"), nil, tr("Stand and bend your knees a little. Let your upper body and your head hang.")),
        .init("heel_up", tr("Heel on a step"), tr("Hamstrings"), "leg up", tr("Put one heel on a step or a low chair, with that leg straight. Lean forward from your hips with a long back.")),
        .init("fold", tr("Standing fold"), tr("Hamstrings and calves"), nil, tr("Legs straight. Bend from your hips and reach for the floor. Sink a little on every breath out.")),
        .init("down_dog", tr("Downward dog"), tr("Calves and hamstrings"), nil, tr("Hands and feet on the floor, hips high. Push your heels towards the floor.")),
        .init("seated_fold", tr("Seated fold"), tr("Hamstrings and back"), nil, tr("Sit with both legs straight. Lean forward from your hips and reach for your feet.")),
        .init("lunge", tr("Kneeling lunge"), tr("Hip flexors"), "leg in front", tr("One knee on the floor, the other foot in front. Tighten your buttocks and push your hips forward.")),
        .init("half_split", tr("Half split"), tr("Hamstrings"), "leg in front", tr("On one knee, with the other leg straight in front of you. Lean forward from your hips with a long back.")),
        .init("split_blocks", tr("Split with support"), tr("Hamstrings and hip flexors"), "leg in front", tr("Slide your front heel forward and your back knee back. Carry your weight on your hands, on blocks or books.")),
        .init("couch", tr("Back foot on the wall"), tr("Hip flexors and quads"), "leg in front", tr("Kneel with your back shin up against a wall and the other foot in front. Bring your upper body up as far as you can.")),
        .init("front_split", tr("Front split"), tr("Hamstrings and hip flexors"), "leg in front", tr("One leg in front, one behind, hips facing forward. Go down slowly, with your hands on the floor.")),
        .init("butterfly", tr("Butterfly"), tr("Inner thighs"), nil, tr("Sit with the soles of your feet together. Let your knees sink. Don't push them down.")),
        .init("wall_straddle", tr("Legs open on the wall"), tr("Inner thighs"), nil, tr("Lie on your back with your legs up against a wall. Let them fall open to the sides.")),
        .init("side_lunge", tr("Side lunge"), tr("Inner thighs"), "leg straight", tr("Stand wide. Bend one knee and bring your hips over it. The other leg stays straight.")),
        .init("straddle", tr("Straddle"), tr("Inner thighs and hamstrings"), nil, tr("Sit with your legs wide. Put your hands in front of you and lean forward from your hips.")),
        .init("middle_split", tr("Middle split"), tr("Inner thighs"), nil, tr("Slide both feet out to the sides, with your weight on your hands. Go only as low as you can hold.")),
        .init("child", tr("Child's pose"), tr("Back and lats"), nil, tr("Kneel, sit back on your heels and reach your arms far in front of you.")),
        .init("chest", tr("Chest on the wall"), tr("Chest and shoulders"), "hand on the wall", tr("One hand on a wall behind you, at the height of your shoulder. Turn your chest away from it.")),
        .init("quad", tr("Standing quad stretch"), tr("Quads"), "leg bent", tr("Stand on one leg and pull the other heel to your buttock. Keep your knees together.")),
    ] }
}

/// A session without a goal: always the same.
public enum StretchRoutine: String, Codable, CaseIterable, Identifiable, Sendable {
    case wholeBody, legs, upper

    public var id: String { rawValue }
    public var name: String { switch self { case .wholeBody: tr("Whole body"); case .legs: tr("Legs"); case .upper: tr("Shoulders and back") } }
    /// The stretch whose picture shows it.
    public var picture: String { switch self { case .wholeBody: "child"; case .legs: "quad"; case .upper: "chest" } }
    public var note: String? { self == .legs ? tr("After a run or a leg day") : nil }
    public var stretches: [String] {
        switch self {
        case .wholeBody: ["child", "fold", "lunge", "butterfly", "chest", "quad"]
        case .legs: ["calf", "quad", "lunge", "strap"]
        case .upper: ["child", "chest", "soft_fold"]
        }
    }
}

// MARK: - A session, and its clock

public struct StretchSession: Codable, Equatable, Identifiable, Sendable {
    public struct Hold: Codable, Equatable, Sendable {
        public let stretch: String
        public let side: Side?
        public let round: Int
    }
    public static let rounds = 2
    /// The hold without a goal, and the first one of a goal.
    public static let firstHold = 30

    /// It becomes the id of the activity, so saving it twice stores it once.
    public let id: UUID
    public let goal: StretchGoal?
    public let routine: StretchRoutine?
    public let stage: Int?
    public let holdS: Int
    public let holds: [Hold]

    public init(_ goal: StretchGoal, stage: Int, holdS: Int, id: UUID = UUID()) {
        (self.id, self.goal, routine, self.stage, self.holdS) = (id, goal, nil, stage, holdS)
        holds = Self.holds(goal.stretches(stage: stage))
    }

    public init(_ routine: StretchRoutine, id: UUID = UUID()) {
        (self.id, goal, self.routine, stage, holdS) = (id, nil, routine, nil, Self.firstHold)
        holds = Self.holds(routine.stretches)
    }

    /// A stretch with all its rounds, then the next one. One side at a time: left, right, left, right.
    private static func holds(_ stretches: [String]) -> [Hold] {
        stretches.flatMap { id in
            (1...rounds).flatMap { round in (Stretch.of(id).sided == nil ? [Side?.none] : [.left, .right]).map { Hold(stretch: id, side: $0, round: round) } }
        }
    }

    public var name: String { goal?.name ?? routine?.name ?? tr("Stretching") }
    /// Each once, in order.
    public var stretches: [Stretch] { holds.map(\.stretch).reduce(into: [String]()) { if $0.last != $1 { $0.append($1) } }.map(Stretch.of) }
    /// The time to move there before a hold: more before another stretch.
    public func ready(before hold: Int) -> Int { hold == 0 || holds[hold - 1].stretch != holds[hold].stretch ? 10 : 5 }
    /// When the "get ready" of a hold starts. The end of the session for the number of holds.
    func start(of hold: Int) -> Int { (0..<hold).reduce(0) { $0 + ready(before: $1) + holdS } }
    public var seconds: Int { start(of: holds.count) }
    public var minutes: Int { (seconds + 59) / 60 }

    /// The line over the list that shows a session before it starts.
    public var summary: String { ["\(minutes) min", tr("\(stretches.count) stretches"), tr("\(holdS) s each"), tr("\(Self.rounds) rounds")].joined(separator: " · ") }

    /// One stretch of that list.
    public struct Row: Identifiable, Equatable, Sendable {
        public let stretch: Stretch
        /// Nil when both sides are done at once.
        public let sides: String?
        /// "2 × 30 s"
        public let time: String
        public var id: String { stretch.id }
    }

    public var rows: [Row] {
        stretches.map { Row(stretch: $0, sides: $0.sided == nil ? nil : tr("Left and right"), time: "\(Self.rounds) × \(holdS) s") }
    }
}

/// Where a session is. It holds times and no counter, so nothing depends on how often the screen is drawn, and a pause over midnight loses nothing.
public struct StretchClock: Codable, Equatable, Sendable {
    public enum Phase: Equatable, Sendable {
        /// Which hold, and whole seconds to go.
        case ready(Int, left: Int)
        case hold(Int, left: Int)
        case done
    }

    public let session: StretchSession
    /// The place in the session before the last start, and the time really spent before it.
    private var elapsed: TimeInterval = 0, spent: TimeInterval = 0
    /// The holds that were held to their end.
    private var finished: Set<Int> = []
    /// Nil when it is paused.
    public private(set) var startedAt: Date?

    public init(_ session: StretchSession, now: Date) { (self.session, startedAt) = (session, now) }

    public var isPaused: Bool { startedAt == nil }

    /// Since the last start, and never past the end.
    private func ran(at now: Date) -> TimeInterval { startedAt.map { max(0, min(now.timeIntervalSince($0), Double(session.seconds) - elapsed)) } ?? 0 }
    private func place(at now: Date) -> TimeInterval { ((elapsed + ran(at: now)) * 1000).rounded() / 1000 }
    /// The holds that end between the last start and now.
    private func passed(at now: Date) -> [Int] {
        let now = place(at: now)
        return session.holds.indices.filter { let end = Double(session.start(of: $0 + 1)); return end > elapsed && end <= now }
    }

    /// How far the session is, 0 to 1.
    public func part(at now: Date) -> Double { min(1, place(at: now) / Double(max(1, session.seconds))) }

    public func phase(at now: Date) -> Phase {
        let place = place(at: now)
        guard let i = session.holds.indices.first(where: { place < Double(session.start(of: $0 + 1)) }) else { return .done }
        let hold = Double(session.start(of: i) + session.ready(before: i))
        return place < hold ? .ready(i, left: Int((hold - place).rounded(.up))) : .hold(i, left: Int((Double(session.start(of: i + 1)) - place).rounded(.up)))
    }

    /// The hold it is at, or getting ready for. Nil when it is done.
    private func current(at now: Date) -> Int? {
        switch phase(at: now) {
        case .ready(let i, _), .hold(let i, _): i
        case .done: nil
        }
    }

    /// How many holds are over. Skipped ones don't count.
    public func held(at now: Date) -> Int { finished.union(passed(at: now)).count }
    /// The time really spent.
    public func seconds(at now: Date) -> Int { Int((spent + ran(at: now)).rounded()) }

    private mutating func settle(at now: Date) {
        let ran = ran(at: now)
        finished.formUnion(passed(at: now))
        (spent, elapsed) = (spent + ran, elapsed + ran)
        if startedAt != nil { startedAt = now }
    }

    public mutating func pause(at now: Date) {
        settle(at: now)
        startedAt = nil
    }

    public mutating func resume(at now: Date) { if startedAt == nil { startedAt = now } }

    /// At the start of each hold: what is kept on the phone then has all that came before, and a closed app loses one hold at most.
    public mutating func keep(at now: Date) { settle(at: now) }

    /// For a clock that was kept while it ran, when the app was closed: how long it went on is not known.
    public mutating func stop() { startedAt = nil }

    /// To the "get ready" of the next hold.
    public mutating func skip(at now: Date) {
        settle(at: now)
        if let i = current(at: now) { elapsed = Double(session.start(of: i + 1)) }
    }

    /// To the "get ready" of this hold, or within its first 3 seconds to the one before.
    public mutating func back(at now: Date) {
        settle(at: now)
        let i = current(at: now) ?? session.holds.count - 1
        let isJustThere = elapsed - Double(session.start(of: i)) < 3
        elapsed = Double(session.start(of: isJustThere && i > 0 ? i - 1 : i))
    }
}

// MARK: - The rules

extension Log {
    public var knowsStretching: Bool { stretching != nil }
    public var stretchPlan: StretchPlan? { stretching?.plan }

    /// Oldest first.
    public func checks(of goal: StretchGoal) -> [StretchCheck] { (stretching?.checks ?? []).filter { $0.goal == goal }.sorted { $0.measuredOn < $1.measuredOn } }

    /// From the best of the last two checks, so one stiff day doesn't put you back.
    public func stretchStage(of goal: StretchGoal) -> Int { checks(of: goal).suffix(2).map(\.toGo).min().map(goal.stage) ?? 1 }

    private typealias Answered = (day: String, seconds: Int, feel: StretchFeel)

    /// The sessions of this goal and stage with an answer, newest first.
    private func answered(_ goal: StretchGoal, _ stage: Int) -> [Answered] {
        latestActivities.compactMap { activity in
            guard activity.kind == .stretching, let done = activity.stretch, done.goal == goal, done.stage == stage, let feel = done.feel else { return nil }
            return (activity.performedOn, done.holdS, feel)
        }
    }

    /// The seconds of a hold after these sessions, newest first. After three weeks away it starts again.
    private static func hold(after history: [Answered], on today: String) -> Int {
        guard let last = history.first, daysBetween(last.day, today) <= 21 else { return StretchSession.firstHold }
        let more = min(60, last.seconds + 10)
        return switch last.feel {
        case .tooMuch: max(20, last.seconds - 10)
        case .easy: more
        case .good: history.count > 1 && history[1].feel == .good && history[1].seconds == last.seconds ? more : last.seconds
        }
    }

    /// The seconds of a hold now, and how that differs from the last session.
    public func nextHold(goal: StretchGoal, stage: Int, now: Date) -> (seconds: Int, change: Int) {
        let history = answered(goal, stage), today = calendarDay(now)
        let seconds = Self.hold(after: history, on: today)
        return (seconds, history.first.flatMap { daysBetween($0.day, today) <= 21 ? seconds - $0.seconds : nil } ?? 0)
    }

    /// What an answer to this session does to the next one. Nil without a goal.
    public func holdChange(after feel: StretchFeel, in session: StretchSession, now: Date) -> Int? {
        guard let goal = session.goal, let stage = session.stage else { return nil }
        let today = calendarDay(now)
        return Self.hold(after: [(today, session.holdS, feel)] + answered(goal, stage), on: today) - session.holdS
    }

    /// The session of a goal as it is today.
    public func stretchSession(_ goal: StretchGoal, now: Date) -> StretchSession {
        let stage = stretchStage(of: goal)
        return StretchSession(goal, stage: stage, holdS: nextHold(goal: goal, stage: stage, now: now).seconds)
    }

    /// What "Start" on a stretching day does: the session of the goal, or the whole body without one.
    public func stretchToStart(now: Date) -> StretchSession { stretchPlan.map { stretchSession($0.goal, now: now) } ?? StretchSession(.wholeBody) }

    /// Long holds just before lifting make you weaker for a while: better after it.
    public func stretchLater(now: Date) -> Bool {
        sessions.contains { $0.isOpen(at: now) } || toDoToday(now: now).contains { [.gym, .wod].contains($0.body.kind) }
    }

    /// The first three gym days, or else Monday, Wednesday and Friday.
    public var proposedStretchDays: [Int] {
        let gym = (profile?.gymDays ?? []).sorted().prefix(3)
        return gym.isEmpty ? [1, 3, 5] : Array(gym)
    }

    /// The stretching day of the plan on one date (klift ADR 0068). A row for that day takes its place; another activity doesn't.
    func stretchWeekly(on day: String) -> [PlannedWorkout] {
        guard let plan = stretchPlan, day >= plan.startedOn, let weekday = weekday(of: day), plan.days.contains(weekday),
              !planned.contains(where: { $0.body.isStretching && ($0.body.weeklyOn ?? $0.body.plannedOn) == day }) else { return [] }
        var body = PlannedBody(on: day, .other)
        (body.title, body.weeklyOn) = (ActivityKind.stretching.apiTitle, day)
        return [PlannedWorkout(id: PlannedWorkout.weeklyId(day, .other), body: body)]
    }

    /// Today's plans besides the one on the first card. While a session is going on only runs: the gym plan is what you are doing.
    public func alsoToday(_ due: DueMuscles, now: Date, wentOn: [UUID: Date] = [:]) -> [PlannedWorkout] {
        let toDo = toDoToday(now: now)
        switch firstCard(due, now: now, wentOn: wentOn) {
        case .open: return toDo.filter { $0.body.kind == .run }
        case .planned(let plan): return toDo.filter { $0.id != plan.id }
        // It takes the place of a gym day without a routine. Stretching stays
        case .suggestion: return toDo.first?.body.isStretching == false ? Array(toDo.dropFirst()) : toDo
        case .forgotten, .done, .empty: return toDo
        }
    }

    public mutating func put(_ plan: StretchPlan) { stretching?.plan = plan }
    public mutating func removeStretchPlan() { stretching?.plan = nil }

    public mutating func put(_ check: StretchCheck) {
        removeCheck(check)
        stretching?.checks.append(check)
        stretching?.checks.sort { $0.measuredOn < $1.measuredOn }
    }

    public mutating func removeCheck(_ check: StretchCheck) { stretching?.checks.removeAll { $0.id == check.id } }
}

extension PlannedBody {
    /// A stretching day: of the plan, or one you added.
    public var isStretching: Bool { kind == .other && Log.normal(title) == Log.normal(ActivityKind.stretching.apiTitle) }
}

/// Where you are with a goal.
public struct StretchProgress: Sendable {
    public enum Advice: Equatable, Sendable {
        case missed(done: Int, planned: Int)
        case addDay(days: Int)

        public var text: String {
            switch self {
            case .missed(let done, let planned): tr("You did \(done) of the \(planned) planned sessions. That is most likely why it stands still.")
            case .addDay(let days): tr("It stands still with \(days) days a week. One day more can help.")
            }
        }
    }
    public struct Point: Equatable, Identifiable, Sendable {
        public let day: String
        public let cm: Double
        public var id: String { day }
    }

    public let goal: StretchGoal
    public let latest, first: StretchCheck?
    /// Of the latest check. Empty without one.
    public let toGo: [StretchValue]
    /// How much closer than the first time, per side. Nil with one check. Below 0 is further away.
    public let closer: [StretchValue]?
    public let stage: Int
    public let isReached: Bool
    public let points: [Point]
    public let wantsCheck: Bool
    public let advice: Advice?

    /// Nil without a plan.
    public init?(_ log: Log, now: Date) {
        guard let plan = log.stretchPlan else { return nil }
        self.init(log, goal: plan.goal, now: now)
    }

    /// Also for what was measured for a goal that is stopped.
    public init(_ log: Log, goal: StretchGoal, now: Date) {
        let checks = log.checks(of: goal), values = checks.last?.values ?? []
        self.goal = goal
        (latest, first, toGo) = (checks.last, checks.first, values)
        let changes = values.compactMap { value in
            checks.dropLast().lazy.compactMap { check in check.values.first { $0.side == value.side } }.first
                .map { StretchValue(side: value.side, cm: (($0.cm - value.cm) * 10).rounded() / 10) }
        }
        closer = changes.isEmpty ? nil : changes
        stage = log.stretchStage(of: goal)
        isReached = checks.last?.toGo == 0
        points = checks.map { Point(day: $0.measuredOn, cm: $0.toGo) }
        wantsCheck = checks.last.map { daysBetween($0.measuredOn, calendarDay(now)) >= 14 } ?? true
        advice = Self.advice(log, checks, goal)
    }

    /// When it stands still for four weeks or more: too few sessions, or too few days.
    private static func advice(_ log: Log, _ checks: [StretchCheck], _ goal: StretchGoal) -> Advice? {
        guard let plan = log.stretchPlan, plan.goal == goal, let newest = checks.last, newest.toGo > 0,
              let older = checks.last(where: { daysBetween($0.measuredOn, newest.measuredOn) >= 28 }),
              older.toGo - newest.toGo < 2, older.measuredOn >= plan.startedOn, // before this plan there was nothing to miss
              let from = calendarDate(older.measuredOn) else { return nil }
        let days = (1...daysBetween(older.measuredOn, newest.measuredOn)).map { calendarDay(from, addingDays: $0) }
        let planned = days.count { weekday(of: $0).map(plan.days.contains) == true }
        let stretched = Set(log.activities.filter { $0.kind == .stretching }.map(\.performedOn)
            + log.planned.filter { $0.body.isStretching && $0.body.status == "done" }.map(\.body.plannedOn))
        let done = min(planned, days.count(where: stretched.contains))
        if done * 10 < planned * 7 { return .missed(done: done, planned: planned) }
        return plan.days.count < 5 ? .addDay(days: plan.days.count) : nil
    }
}

// MARK: - Measuring

/// What is typed while measuring.
public struct StretchCheckDraft: Equatable, Sendable {
    public let goal: StretchGoal
    public var cm = "", left = "", right = ""

    public init(_ goal: StretchGoal) { self.goal = goal }

    public var isEmpty: Bool { (goal.hasSides ? left + right : cm).trimmed.isEmpty }

    public func check(on day: String) throws -> StretchCheck {
        func number(_ text: String) throws -> Double? {
            if text.trimmed.isEmpty { return nil }
            guard let value = parseNumber(text), (0...150).contains(value) else { throw DraftProblem(message: tr("Between 0 and 150 cm")) }
            return (value * 10).rounded() / 10
        }
        if isEmpty { throw DraftProblem(message: tr("Fill in how many cm")) }
        return goal.hasSides ? StretchCheck(goal: goal, measuredOn: day, leftCm: try number(left), rightCm: try number(right))
            : StretchCheck(goal: goal, measuredOn: day, cm: try number(cm))
    }
}

// MARK: - The server

extension API {
    public func save(_ plan: StretchPlan) async throws -> StretchPlan { try await put("stretching/plan", plan) }
    public func deleteStretchPlan() async throws { try await remove("stretching/plan") }

    /// Makes that day's check or replaces it.
    public func save(_ check: StretchCheck) async throws -> StretchCheck {
        struct Body: Encodable {
            let cm, leftCm, rightCm: Double?
            enum Key: CodingKey { case cm, leftCm, rightCm }
            func encode(to encoder: any Encoder) throws {
                var box = encoder.container(keyedBy: Key.self)
                try box.encode(cm, forKey: .cm)
                try box.encode(leftCm, forKey: .leftCm)
                try box.encode(rightCm, forKey: .rightCm)
            }
        }
        return try await put("stretching/checks/\(check.goal.rawValue)/\(check.measuredOn)", Body(cm: check.cm, leftCm: check.leftCm, rightCm: check.rightCm))
    }

    public func deleteCheck(_ check: StretchCheck) async throws { try await remove("stretching/checks/\(check.goal.rawValue)/\(check.measuredOn)") }

    /// What was done of a session, as an activity of today. Its id is the session's, so sending it again is safe.
    public func save(_ clock: StretchClock, feel: StretchFeel?, now: Date) async throws -> Activity {
        let session = clock.session
        let body = ActivityDraft.Body(performedOn: calendarDay(now), kind: .stretching, title: "", durationS: max(1, clock.seconds(at: now)), rpe: nil, notes: "",
                                      stretch: StretchDone(goal: session.goal, stage: session.stage, holdS: session.holdS, feel: feel))
        return try await put("activities/\(session.id.uuidString.lowercased())", body)
    }
}
