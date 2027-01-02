import Foundation
import Security

/// What the widgets show (klift ADR 0067). The app leaves it for them in `GlanceStore`: names, numbers and days, and nothing else. A widget has no tokens and
/// no log, and never uses the network. It holds two weeks, so that the widgets move on at midnight without the app.
public struct Glance: Codable, Equatable, Sendable {
    /// What stands next to the number. Without one, and without the parts of a run, that is the week: the bar in their hands means that it is done.
    public enum Figure: String, Codable, Sendable { case floor, hang, pull, stand }

    /// One exercise or WOD of a routine.
    public struct Line: Codable, Equatable, Sendable {
        public let name: String
        /// Working sets. 0 for a WOD.
        public let sets: Int
        /// "142.5 kg × 5" or "8 reps". Empty for a WOD, and for a lift without either.
        public let top: String
        public init(name: String, sets: Int, top: String) { (self.name, self.sets, self.top) = (name, sets, top) }
    }

    public struct Day: Codable, Equatable, Sendable {
        public let day: String
        /// "Pull day"
        public var title: String
        /// "142.5", and "kg × 5" under it. Empty when there is no number to show.
        public var number = ""
        public var unit = ""
        /// "Deadlift, 3 sets"
        public var detail = ""
        public var figure: Figure?
        /// A run, as blocks.
        public var parts: [RunPart] = []
        /// The names of what else is planned that day. Not optional, as `isPlan`: a glance from an older version doesn't open, and the widget asks for Klift.
        public var also: [String] = []
        /// Planned, going on or done: a line in the plan. Not a suggestion, and not a free day.
        public var isPlan = false
        /// The exercises of a saved routine, in its order.
        public var lines: [Line] = []

        public init(day: String, title: String, number: String = "", unit: String = "", detail: String = "", figure: Figure? = nil, parts: [RunPart] = [],
                    also: [String] = [], isPlan: Bool = false, lines: [Line] = []) {
            (self.day, self.title, self.number, self.unit, self.detail, self.figure, self.parts) = (day, title, number, unit, detail, figure, parts)
            (self.also, self.isPlan, self.lines) = (also, isPlan, lines)
        }
    }

    public struct Race: Codable, Equatable, Sendable {
        public let name: String
        public let day: String
        /// 0 on the day itself. Nil when it is over.
        public func daysLeft(on today: String) -> Int? { day >= today ? daysBetween(today, day) : nil }
    }

    public let colour: YourColour
    /// Today and the thirteen days after it, so that a widget that wasn't renewed for six days can still look seven days ahead.
    public let days: [Day]
    /// This week and the next one, Monday first.
    public let weeks: [[WeekPlate]]
    public let race: Race?

    public init(colour: YourColour, days: [Day], weeks: [[WeekPlate]], race: Race?) { (self.colour, self.days, self.weeks, self.race) = (colour, days, weeks, race) }

    public init(_ log: Log, me: Me, now: Date, wentOn: [UUID: Date] = [:]) {
        let ahead = log.upcoming(now: now)
        colour = me.colour
        days = (0..<14).map { number in
            let day = calendarDay(now, addingDays: number)
            if number == 0 { return Self.today(log, day, now, wentOn, ahead) }
            let plans = log.hasSchedule ? log.toDo(on: day) : []
            guard let first = plans.first else { return Self.free(day, ahead) }
            var planned = Self.plan(first, log, on: day)
            (planned.also, planned.isPlan) = (plans.dropFirst().map(\.body.name), true)
            return planned
        }
        weeks = [0, 1].map { log.plates(of: TrainingWeek(log, week: $0, now: now)) }
        race = log.nextRace(now: now).map { Race(name: $0.body.raceName, day: $0.body.plannedOn) }
    }

    /// What is planned from today to six days later. Nil when the app wasn't opened for a week: then what it knew says nothing any more.
    public func ahead(on today: String) -> [Day]? { isFresh(on: today) ? days.filter { $0.isPlan && (0..<7).contains(daysBetween(today, $0.day)) } : nil }

    /// The day after today, planned or not. Nil as `ahead`.
    public func tomorrow(after today: String) -> Day? { isFresh(on: today) ? days.first { daysBetween(today, $0.day) == 1 } : nil }

    private func isFresh(on today: String) -> Bool { days.first.map { (0..<7).contains(daysBetween($0.day, today)) } ?? false }

    /// The week a day is in. What was planned before that day and not done has no plate: the app may know more, a widget can't.
    public func plates(on today: String) -> [WeekPlate]? {
        weeks.first { $0.contains { $0.day == today } }?.map { $0.state == .planned && $0.day < today ? WeekPlate(day: $0.day, state: .rest, minutes: 0) : $0 }
    }

    // MARK: The days

    /// The same thing as the first card of Today.
    private static func today(_ log: Log, _ day: String, _ now: Date, _ wentOn: [UUID: Date], _ ahead: [PlannedWorkout]) -> Day {
        switch log.firstCard(DueMuscles(log, now: now), now: now, wentOn: wentOn) {
        case .open(let session), .forgotten(let session, _):
            let sets = log.entries(in: session.id).reduce(0) { $0 + $1.sets.count { !$0.isWarmup } }
            return Day(day: day, title: session.name, number: sets > 0 ? String(sets) : "", unit: sets > 0 ? sets == 1 ? tr("set done") : tr("sets done") : "", detail: tr("Going on now"), figure: .pull, isPlan: true)
        case .planned(let plan):
            var planned = self.plan(plan, log, on: day)
            (planned.also, planned.isPlan) = (log.toDoToday(now: now).filter { $0.id != plan.id }.map(\.body.name), true)
            return planned
        case .suggestion(let suggestion):
            let plans = log.toDoToday(now: now), suggested = lift(suggestion.name, log.plan(of: suggestion), log, on: day)
            guard let first = plans.first else { return suggested }
            // The suggestion fills in a gym day without a routine. Stretching is planned as it is
            var planned = first.body.isStretching ? self.plan(first, log, on: day) : suggested
            (planned.also, planned.isPlan) = (plans.dropFirst().map(\.body.name), true)
            return planned
        case .done(let sessions, let runs, let others):
            let name = sessions.first?.name ?? runs.first?.name ?? others.first?.name ?? tr("Training")
            var done = Day(day: day, title: tr("\(name) done"), figure: .stand, isPlan: true)
            let sets = sessions.first.map { log.entries(in: $0.id) }?.flatMap { entry in entry.sets.filter { !$0.isWarmup && $0.weightKg > 0 }.map { (entry.exercise, $0) } } ?? []
            if let (exercise, set) = sets.max(by: { ($0.1.weightKg, $0.1.reps) < ($1.1.weightKg, $1.1.reps) }) {
                (done.number, done.unit, done.detail) = (shown(set.weightKg), "kg × \(exercise.times(set.reps))", exercise.shownName)
            } else if sessions.isEmpty, let run = runs.first { (done.number, done.unit) = (shown((Double(run.distanceM) / 100).rounded() / 10), "km") }
            return done
        case .empty: return Day(day: day, title: tr("Start a session"), figure: .floor)
        }
    }

    private static func plan(_ plan: PlannedWorkout, _ log: Log, on day: String) -> Day {
        let body = plan.body
        switch body.kind {
        case .run:
            return Day(day: day, title: body.title.isEmpty ? body.runKind?.name ?? tr("Run") : body.name, number: body.distanceM.map { shown(Double($0) / 1000) } ?? "", unit: body.distanceM == nil ? "" : "km",
                       detail: body.pace ?? "", parts: body.runParts)
        case .gym:
            guard let routine = log.routines.first(where: { $0.id == body.routineId }) else { return Day(day: day, title: body.name, figure: .floor) }
            return lift(body.name, log.plan(of: routine), log, on: day, isRoutine: true)
        case .wod: return Day(day: day, title: body.name, figure: .hang)
        case .other: return Day(day: day, title: body.name)
        }
    }

    private static func lift(_ name: String, _ items: [PlanItem], _ log: Log, on day: String, isRoutine: Bool = false) -> Day {
        let preview = log.preview(items, now: calendarDate(day) ?? .now), lines = isRoutine ? preview.map { Line(name: $0.name, sets: $0.sets, top: $0.top) } : []
        guard let main = preview.main, let exercise = main.exercise else { return Day(day: day, title: name, figure: items.isEmpty ? .floor : .hang, lines: lines) }
        return Day(day: day, title: name, number: main.weight > 0 ? shown(main.weight) : String(main.reps), unit: main.weight > 0 ? "kg × \(exercise.times(main.reps))" : exercise.countName,
                   detail: "\(main.name), \(counted(main.sets, .set))", figure: exercise.hangs ? .hang : .floor, lines: lines)
    }

    private static func free(_ day: String, _ ahead: [PlannedWorkout]) -> Day {
        let next = ahead.first { $0.body.plannedOn > day }.flatMap { plan in
            let isSoon = daysBetween(day, plan.body.plannedOn) < 7
            return calendarDate(plan.body.plannedOn).map { date in
                let when = date.formatted(isSoon ? .dateTime.weekday(.wide) : .dateTime.day().month(.wide))
                return tr("Next: \(plan.body.name), \(when)")
            }
        }
        return Day(day: day, title: tr("Nothing planned"), detail: next ?? "")
    }

    /// For the gallery of widgets, before there is anything of your own.
    public static func example(_ now: Date) -> Glance {
        let states: [(WeekPlate.State, Int)] = [(.done, 65), (.rest, 0), (.done, 45), (.planned, 60), (.rest, 0), (.planned, 40), (.rest, 0)]
        let week = zip(thisWeek(now), states).map { WeekPlate(day: $0, state: $1.0, minutes: $1.1) }
        func day(_ number: Int) -> String { calendarDay(now, addingDays: number) }
        let days = [Day(day: day(0), title: tr("Pull day"), number: shown(142.5), unit: "kg × 5", detail: "\(shownExerciseName("Deadlift")), \(counted(3, .set))", figure: .floor, isPlan: true),
                    Day(day: day(1), title: tr("Easy run"), number: "8", unit: "km", parts: [RunPart(metres: 8000, effort: .easy)], isPlan: true),
                    Day(day: day(3), title: tr("Push day"), number: "80", unit: "kg × 5", detail: "\(shownExerciseName("Bench press")), \(counted(4, .set))", figure: .floor, isPlan: true),
                    Day(day: day(5), title: tr("Long run"), number: "16", unit: "km", parts: [RunPart(metres: 16_000, effort: .easy)], isPlan: true)]
        return Glance(colour: .blue, days: days, weeks: [week], race: Race(name: tr("Half marathon"), day: day(66)))
    }
}

/// Where the app leaves the glance for its widgets: a group in the Keychain that only holds this. The tokens are in the app's own group, which a widget can't
/// read. A shared folder would do too, but Apple only makes one for who signs in to Xcode, and not for an API key (klift ADR 0067).
public struct GlanceStore: Sendable {
    private let group: String

    /// Nil when the app was built without a group.
    public init?() {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "KliftGlanceGroup") as? String, !group.isEmpty else { return nil }
        self.group = group
    }

    private var item: [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: "klift.glance", kSecAttrAccount: "glance", kSecAttrAccessGroup: group, kSecUseDataProtectionKeychain: true]
    }

    /// Nil when there is none. It throws when the iPhone wasn't unlocked yet since it started.
    public func load() throws -> Glance? {
        var found: CFTypeRef?
        let status = SecItemCopyMatching(item.merging([kSecReturnData: true, kSecMatchLimit: kSecMatchLimitOne]) { $1 } as CFDictionary, &found)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = found as? Data else { throw KeychainError(status: status) }
        return try? JSONDecoder().decode(Glance.self, from: data)
    }

    /// Nil deletes it. Widgets are redrawn while the iPhone is locked, so it can be read then; it is never in a backup.
    public func save(_ glance: Glance?) throws {
        guard let glance else {
            let status = SecItemDelete(item as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else { throw KeychainError(status: status) }
            return
        }
        let values: [CFString: Any] = [kSecValueData: try JSONEncoder().encode(glance), kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        var status = SecItemUpdate(item as CFDictionary, values as CFDictionary)
        if status == errSecItemNotFound { status = SecItemAdd(item.merging(values) { $1 } as CFDictionary, nil) }
        guard status == errSecSuccess else { throw KeychainError(status: status) }
    }
}

extension Exercise {
    /// You hang from a bar for it.
    public var hangs: Bool { ["pull-up", "chin-up", "muscle-up", "toes to bar", "toes-to-bar"].contains(where: name.lowercased().contains) }
}

extension PlannedBody {
    /// "Half marathon", or the name you gave the race.
    public var raceName: String { title.isEmpty ? distanceM.map(distanceName) ?? tr("Race") : title }
}
