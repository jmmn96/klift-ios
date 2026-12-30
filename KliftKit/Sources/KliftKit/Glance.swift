import Foundation
import Security

/// What the widgets show (klift ADR 0067). The app leaves it for them in `GlanceStore`: names, numbers and days, and nothing else. A widget has no tokens and
/// no log, and never uses the network. It holds a week, so that the widgets move on at midnight without the app.
public struct Glance: Codable, Equatable, Sendable {
    /// What stands next to the number. Without one, and without the parts of a run, that is the week: the bar in their hands means that it is done.
    public enum Figure: String, Codable, Sendable { case floor, hang, pull, stand }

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

        public init(day: String, title: String, number: String = "", unit: String = "", detail: String = "", figure: Figure? = nil, parts: [RunPart] = []) {
            (self.day, self.title, self.number, self.unit, self.detail, self.figure, self.parts) = (day, title, number, unit, detail, figure, parts)
        }
    }

    public struct Race: Codable, Equatable, Sendable {
        public let name: String
        public let day: String
        /// 0 on the day itself. Nil when it is over.
        public func daysLeft(on today: String) -> Int? { day >= today ? daysBetween(today, day) : nil }
    }

    public let colour: YourColour
    /// Today and the six days after it.
    public let days: [Day]
    /// This week and the next one, Monday first.
    public let weeks: [[WeekPlate]]
    public let race: Race?

    public init(colour: YourColour, days: [Day], weeks: [[WeekPlate]], race: Race?) { (self.colour, self.days, self.weeks, self.race) = (colour, days, weeks, race) }

    public init(_ log: Log, me: Me, now: Date, wentOn: [UUID: Date] = [:]) {
        let ahead = log.upcoming(now: now)
        colour = me.colour
        days = (0..<7).map { number in
            let day = calendarDay(now, addingDays: number)
            if number == 0 { return Self.today(log, day, now, wentOn, ahead) }
            return log.hasSchedule ? log.toDo(on: day).first.map { Self.plan($0, log, on: day) } ?? Self.free(day, ahead) : Self.free(day, ahead)
        }
        weeks = [0, 1].map { log.plates(of: TrainingWeek(log, week: $0, now: now)) }
        race = log.nextRace(now: now).map { Race(name: $0.body.raceName, day: $0.body.plannedOn) }
    }

    /// Nil when the app wasn't opened for a week: then what it knew says nothing any more.
    public func day(_ day: String) -> Day? { days.first { $0.day == day } }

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
            return Day(day: day, title: session.name, number: sets > 0 ? String(sets) : "", unit: sets > 0 ? sets == 1 ? "set done" : "sets done" : "", detail: "Going on now", figure: .pull)
        case .planned(let plan): return self.plan(plan, log, on: day)
        case .suggestion(let suggestion): return lift(suggestion.name, log.plan(of: suggestion), log, on: day)
        case .done(let sessions, let runs, let others):
            var done = Day(day: day, title: "\(sessions.first?.name ?? runs.first?.name ?? others.first?.name ?? "Training") done", figure: .stand)
            let sets = sessions.first.map { log.entries(in: $0.id) }?.flatMap { entry in entry.sets.filter { !$0.isWarmup && $0.weightKg > 0 }.map { (entry.exercise, $0) } } ?? []
            if let (exercise, set) = sets.max(by: { ($0.1.weightKg, $0.1.reps) < ($1.1.weightKg, $1.1.reps) }) {
                (done.number, done.unit, done.detail) = (plain(set.weightKg), "kg × \(exercise.times(set.reps))", exercise.name)
            } else if sessions.isEmpty, let run = runs.first { (done.number, done.unit) = (plain((Double(run.distanceM) / 100).rounded() / 10), "km") }
            return done
        case .empty: return Day(day: day, title: "Start a session", figure: .floor)
        }
    }

    private static func plan(_ plan: PlannedWorkout, _ log: Log, on day: String) -> Day {
        let body = plan.body
        switch body.kind {
        case .run:
            return Day(day: day, title: body.title.isEmpty ? body.runKind?.name ?? "Run" : body.title, number: body.distanceM.map { plain(Double($0) / 1000) } ?? "", unit: body.distanceM == nil ? "" : "km",
                       detail: body.pace ?? "", parts: body.runParts)
        case .gym:
            guard let routine = log.routines.first(where: { $0.id == body.routineId }) else { return Day(day: day, title: body.name, figure: .floor) }
            return lift(body.name, log.plan(of: routine), log, on: day)
        case .crossfit: return Day(day: day, title: body.name, figure: .hang)
        case .other: return Day(day: day, title: body.name)
        }
    }

    private static func lift(_ name: String, _ items: [PlanItem], _ log: Log, on day: String) -> Day {
        guard let main = log.preview(items, now: calendarDate(day) ?? .now).main, let exercise = main.exercise else { return Day(day: day, title: name, figure: items.isEmpty ? .floor : .hang) }
        return Day(day: day, title: name, number: main.weight > 0 ? plain(main.weight) : String(main.reps), unit: main.weight > 0 ? "kg × \(exercise.times(main.reps))" : exercise.countName,
                   detail: "\(main.name), \(main.sets) \(main.sets == 1 ? "set" : "sets")", figure: exercise.hangs ? .hang : .floor)
    }

    private static func free(_ day: String, _ ahead: [PlannedWorkout]) -> Day {
        let next = ahead.first { $0.body.plannedOn > day }.flatMap { plan in
            let isSoon = daysBetween(day, plan.body.plannedOn) < 7
            return calendarDate(plan.body.plannedOn).map { "Next: \(plan.body.name), \($0.formatted(isSoon ? .dateTime.weekday(.wide) : .dateTime.day().month(.wide)))" }
        }
        return Day(day: day, title: "Nothing planned", detail: next ?? "")
    }

    /// For the gallery of widgets, before there is anything of your own.
    public static func example(_ now: Date) -> Glance {
        let states: [(WeekPlate.State, Int)] = [(.done, 65), (.rest, 0), (.done, 45), (.planned, 60), (.rest, 0), (.planned, 40), (.rest, 0)]
        let week = zip(thisWeek(now), states).map { WeekPlate(day: $0, state: $1.0, minutes: $1.1) }
        return Glance(colour: .blue, days: [Day(day: calendarDay(now), title: "Pull day", number: "142.5", unit: "kg × 5", detail: "Deadlift, 3 sets", figure: .floor)], weeks: [week],
                      race: Race(name: "Half marathon", day: calendarDay(now, addingDays: 66)))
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
    public var raceName: String { title.isEmpty ? distanceM.map(distanceName) ?? "Race" : title }
}
