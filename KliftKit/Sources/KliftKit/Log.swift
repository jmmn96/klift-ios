import Foundation

public struct Exercise: Codable, Identifiable, Hashable, Sendable {
    public let id: Int
    public let name: String
    public let category: String
    public let equipment: String
    public let unilateral: Bool
    /// Counted in seconds, such as a plank: they are in `reps` of its sets (klift ADR 0052).
    public let timed: Bool
    public let aliases: [String]
    public let primaryMuscles: [String]
    public let secondaryMuscles: [String]
    public let custom: Bool

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        category = try c.decode(String.self, forKey: .category)
        equipment = try c.decode(String.self, forKey: .equipment)
        unilateral = try c.decode(Bool.self, forKey: .unilateral)
        timed = try c.decodeIfPresent(Bool.self, forKey: .timed) ?? false
        aliases = try c.decode([String].self, forKey: .aliases)
        // a lift kept on the phone by an older version of the app has no muscles
        primaryMuscles = try c.decodeIfPresent([String].self, forKey: .primaryMuscles) ?? []
        secondaryMuscles = try c.decodeIfPresent([String].self, forKey: .secondaryMuscles) ?? []
        custom = try c.decodeIfPresent(Bool.self, forKey: .custom) ?? false
    }

    public var muscles: WorkedMuscles { WorkedMuscles(primary: primaryMuscles, secondary: secondaryMuscles) }
    public var isBarbell: Bool { equipment == "barbell" }

    /// "8 reps", or "45 s". Never write "reps" next to a number by hand.
    public func count(_ number: Int) -> String { timed ? "\(number) s" : tr("\(String(number)) reps") }
    /// What comes after "×": "8", or "45 s".
    public func times(_ number: Int) -> String { timed ? "\(number) s" : "\(number)" }
    public var countName: String { timed ? tr("seconds") : tr("reps") }
    /// "102.5 kg × 5", "8 reps", "10 kg × 45 s"
    public func text(_ weight: Double, _ number: Int) -> String { weight > 0 ? "\(shown(weight)) kg × \(times(number))" : count(number) }

    /// Without a weight, a planned set of it is not finished: someone has to choose one. Not for pull-ups, and not for "other".
    public var hasWeight: Bool { !["bodyweight", "other"].contains(equipment) }

    /// The usual jump in weight. Nil for lifts that are often done without weight.
    public var step: Double? { ["barbell": 2.5, "dumbbell": 2, "kettlebell": 4][equipment] }
}

public enum Side: String, Codable, Sendable { case left = "L", right = "R" }

public struct LiftSet: Codable, Equatable, Sendable {
    public var weightKg: Double // per hand for dumbbells, per bell for kettlebells
    public var reps: Int
    public var rpe: Double?
    public var side: Side?
    public var isWarmup: Bool
}

public struct Entry: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public let sessionId: UUID?
    public let performedOn: String
    public let exercise: Exercise
    public let notes: String
    public let sets: [LiftSet]
    public let createdAt: Date

    /// "100×5 ×3, 105×3 @9 · +2 warm-up", as on the web.
    public var summary: String {
        let work = sets.filter { !$0.isWarmup }, warmups = sets.count - work.count
        var parts: [(text: String, count: Int)] = []
        for set in work.isEmpty ? sets : work {
            var text = set.weightKg > 0 ? "\(shown(set.weightKg))×\(exercise.times(set.reps))" : exercise.count(set.reps)
            if let side = set.side { text += " \(side == .left ? tr("L") : tr("R"))" }
            if let rpe = set.rpe { text += " @\(shown(rpe))" }
            if parts.last?.text == text { parts[parts.count - 1].count += 1 } else { parts.append((text, 1)) }
        }
        return parts.map { $0.count > 1 ? "\($0.text) ×\($0.count)" : $0.text }.joined(separator: ", ")
            + (warmups > 0 && !work.isEmpty ? " · " + tr("+\(String(warmups)) warm-up") : "")
    }
}

public struct WodResult: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public let sessionId: UUID?
    public let performedOn: String
    public let wodId: Int?
    public let title: String
    public let description: String
    public let scoreType: String
    public let timeS: Int?
    public let rounds: Int?
    public let reps: Int?
    public let loadKg: Double?
    public let amount: Double?
    public let capped: Bool
    public let scale: String
    public let rpe: Double?
    public let notes: String
    public let score: String
    public let createdAt: Date
    /// Of a class WOD. A named one has its own: ask `Log.muscles(of:)`. Nil from a server or a copy that doesn't know them.
    public let primaryMuscles: [String]?
    public let secondaryMuscles: [String]?

    public var scaleName: String { ["rx": "Rx", "rx_plus": "Rx+", "scaled": tr("Scaled")][scale] ?? scale }
    /// `score` is the server's, in English: show this one.
    public var shownScore: String { ServerText.score(score) }
}

public struct Wod: Codable, Identifiable, Hashable, Sendable {
    public let id: Int
    public let name: String
    public let category: String
    public let scoreType: String
    public let description: String
    public let timeCapS: Int?
    /// What it works most (klift ADR 0048). Nil from a server or a copy that doesn't know them.
    public let primaryMuscles: [String]?
    public let secondaryMuscles: [String]?

    public var isCustom: Bool { category == "custom" }
    public var muscles: WorkedMuscles { WorkedMuscles(primary: primaryMuscles ?? [], secondary: secondaryMuscles ?? []) }
}

public struct Routine: Codable, Identifiable, Equatable, Sendable {
    public struct Item: Codable, Equatable, Sendable {
        public let exerciseId: Int?
        public let wodId: Int?
        public let sets: [PlannedSets]
    }
    public let id: UUID
    public let name: String
    public let items: [Item]
}

public struct Settings: Codable, Equatable, Sendable {
    public let bodyType: String?
    public let restS: Int // default rest after a working set
    public internal(set) var exerciseRest: [Int: Int]
}

public struct TrainingSession: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public let performedOn: String // a calendar day, "2026-12-22": no time and no time zone
    public let title: String
    public let notes: String
    public let startedAt: Date?
    public let endedAt: Date?
    public let createdAt: Date

    public var name: String { title.isEmpty ? tr("Session") : title }

    /// Noon on that day here, for showing it. Nil if the server sent something else.
    public var day: Date? { calendarDate(performedOn) }

    /// Started and not finished. After a day it was forgotten: finishing it now would log a 24-hour session.
    public func isOpen(at now: Date) -> Bool {
        guard let startedAt, endedAt == nil else { return false }
        return now.timeIntervalSince(startedAt) < 24 * 3600
    }

    /// Whole minutes from start to finish.
    public var minutes: Int? {
        guard let startedAt, let endedAt else { return nil }
        return Int((endedAt.timeIntervalSince(startedAt) / 60).rounded())
    }
}

/// The user's log, as `/api/v1/bootstrap` returns it.
public struct Log: Codable, Equatable, Sendable {
    public private(set) var exercises: [Exercise]
    public private(set) var sessions: [TrainingSession]
    public private(set) var entries: [Entry]
    public private(set) var results: [WodResult]
    public private(set) var wods: [Wod]
    public internal(set) var routines: [Routine]
    /// What "Make me a routine" chooses from (klift ADR 0047).
    public private(set) var routineGroups: [RoutineGroup]
    public private(set) var bodyweight: [WeighIn]
    public private(set) var bests: [Int: Bests]
    public var settings: Settings
    /// Hybrid training (klift ADR 0033). No profile: the first questions are not answered yet.
    public var profile: TrainingProfile?
    public internal(set) var runs: [Run]
    /// Races from before the 400 days of `runs` (klift ADR 0053). Nil from a server that doesn't send them.
    public internal(set) var olderRaces: [Run]?
    /// Pilates, yoga and others (klift ADR 0046).
    public internal(set) var activities: [Activity]
    /// The schedule. Never training: nothing here counts.
    public internal(set) var planned: [PlannedWorkout]
    /// The routine of each gym day (klift ADR 0056). Nil from a server or a copy that doesn't know them: ask `gymDays`.
    public internal(set) var gymWeek: [GymDay]?
    /// The goal and what was measured (klift ADR 0068). Nil from a server or a copy that doesn't know them.
    public internal(set) var stretching: Stretching?
    /// The privacy notice and you. Nil from an older copy. Set it to what `API.agree` answers.
    public var consent: Consent?

    public func exercise(_ id: Int) -> Exercise? { exercises.first { $0.id == id } }
    public func wod(_ id: Int) -> Wod? { wods.first { $0.id == id } }

    /// Those of the named WOD as it is now, else the ones chosen for this result.
    public func muscles(of result: WodResult) -> WorkedMuscles {
        result.wodId.flatMap(wod)?.muscles ?? WorkedMuscles(primary: result.primaryMuscles ?? [], secondary: result.secondaryMuscles ?? [])
    }

    public func session(_ id: UUID) -> TrainingSession? { sessions.first { $0.id == id } }

    /// Newest first.
    public var latestSessions: [TrainingSession] {
        sessions.sorted { ($0.performedOn, $0.createdAt) > ($1.performedOn, $1.createdAt) }
    }

    public func entries(in session: UUID) -> [Entry] {
        entries.filter { $0.sessionId == session }.sorted { $0.createdAt < $1.createdAt }
    }

    public func results(in session: UUID) -> [WodResult] {
        results.filter { $0.sessionId == session }.sorted { $0.createdAt < $1.createdAt }
    }

    /// The last time this exercise was done in another session, up to this session's day.
    public func lastTime(_ exercise: Int, before session: TrainingSession) -> Entry? {
        entries.filter { $0.exercise.id == exercise && $0.sessionId != session.id && $0.performedOn <= session.performedOn }
            .max { ($0.performedOn, $0.createdAt) < ($1.performedOn, $1.createdAt) }
    }

    /// The last time this exercise was done at all.
    public func lastTime(_ exercise: Int) -> Entry? {
        entries.filter { $0.exercise.id == exercise }.max { ($0.performedOn, $0.createdAt) < ($1.performedOn, $1.createdAt) }
    }

    /// The exercises logged last, each once. A new log gets the common ones.
    public func recentExercises(_ count: Int = 12) -> [Exercise] {
        var seen = Set<Int>()
        let known = Dictionary(exercises.map { ($0.id, $0) }) { first, _ in first }
        let recent = entries.sorted { ($0.performedOn, $0.createdAt) > ($1.performedOn, $1.createdAt) }
            .filter { seen.insert($0.exercise.id).inserted }.compactMap { known[$0.exercise.id] }
        if !recent.isEmpty { return Array(recent.prefix(count)) }
        return ["Snatch", "Clean & jerk", "Power clean", "Front squat", "Back squat"]
            .compactMap { name in exercises.first { $0.name == name } }
    }

    /// Search by name or alias: exact first, then what starts with the words, then what contains them all.
    /// Ties go to the exercise used most, then the shorter name.
    public func search(_ text: String, limit: Int = 30) -> [Exercise] {
        let query = Self.searchKey(text), words = query.split(separator: " ")
        guard !words.isEmpty else { return [] }
        let uses = Dictionary(entries.map { ($0.exercise.id, 1) }, uniquingKeysWith: +)
        return exercises.compactMap { exercise -> (rank: (Int, Int, Int), exercise: Exercise)? in
            let scores = Self.searchNames(exercise).compactMap { name in
                name == query ? 0 : name.hasPrefix(query) ? 1 : words.allSatisfy { name.contains($0) } ? 2 : nil
            }
            return scores.min().map { (($0, -(uses[exercise.id] ?? 0), exercise.shownName.count), exercise) }
        }
        .sorted { $0.rank < $1.rank }.prefix(limit).map(\.exercise)
    }

    public mutating func put(_ entry: Entry) {
        if let i = entries.firstIndex(where: { $0.id == entry.id }) { entries[i] = entry } else { entries.append(entry) }
    }

    public mutating func put(_ session: TrainingSession) {
        if let i = sessions.firstIndex(where: { $0.id == session.id }) { sessions[i] = session } else { sessions.append(session) }
    }

    /// A new lift. Its sets join the bests.
    public mutating func add(_ entry: Entry) {
        put(entry)
        bests[entry.exercise.id, default: Bests()].add(entry.sets, on: entry.performedOn)
    }

    public mutating func put(_ result: WodResult) {
        if let i = results.firstIndex(where: { $0.id == result.id }) { results[i] = result } else { results.append(result) }
    }

    public mutating func removeResult(_ id: UUID) { results.removeAll { $0.id == id } }

    public mutating func put(_ wod: Wod) {
        if let i = wods.firstIndex(where: { $0.id == wod.id }) { wods[i] = wod } else { wods.append(wod) }
    }

    public mutating func put(_ exercise: Exercise) {
        if let i = exercises.firstIndex(where: { $0.id == exercise.id }) { exercises[i] = exercise } else { exercises.append(exercise) }
    }

    public mutating func put(_ routine: Routine) {
        if let i = routines.firstIndex(where: { $0.id == routine.id }) { routines[i] = routine } else { routines.append(routine) }
    }

    public mutating func removeRoutine(_ id: UUID) { routines.removeAll { $0.id == id } }

    /// The last session with the routine's name: the only link between them (klift ADR 0024).
    public func lastDone(_ routine: Routine) -> TrainingSession? {
        latestSessions.first { Self.normal($0.title) == Self.normal(routine.name) }
    }

    /// Named WODs that match, those that start with the text first. Everything for no text.
    public func searchWods(_ text: String) -> [Wod] {
        let query = Self.searchKey(text)
        if query.isEmpty { return wods }
        let found = wods.filter { Self.searchKey($0.name).contains(query) }
        return found.filter { Self.searchKey($0.name).hasPrefix(query) } + found.filter { !Self.searchKey($0.name).hasPrefix(query) }
    }

    public mutating func removeEntry(_ id: UUID) { entries.removeAll { $0.id == id } }

    public mutating func removeSession(_ id: UUID) {
        sessions.removeAll { $0.id == id }
        entries.removeAll { $0.sessionId == id }
        results.removeAll { $0.sessionId == id }
    }

    public mutating func put(_ weighIn: WeighIn) {
        bodyweight.removeAll { $0.measuredOn == weighIn.measuredOn }
        bodyweight.append(weighIn)
    }

    public mutating func removeWeighIn(_ day: String) { bodyweight.removeAll { $0.measuredOn == day } }

    /// Sessions with their lifts and WODs, newest first. A filter keeps the sessions with that name whole,
    /// and of the others only the lifts and WODs that match.
    public func history(_ filter: String = "") -> [(session: TrainingSession, entries: [Entry], results: [WodResult])] {
        let query = Self.searchKey(filter)
        return latestSessions.compactMap { session in
            let entries = entries(in: session.id), results = results(in: session.id)
            if query.isEmpty || Self.searchKey(session.title).contains(query) { return (session, entries, results) }
            let lifts = entries.filter { Self.searchNames($0.exercise).contains { $0.contains(query) } }
            let wods = results.filter { Self.searchKey($0.title).contains(query) }
            return lifts.isEmpty && wods.isEmpty ? nil : (session, lifts, wods)
        }
    }

    /// For what someone types to search: `normal` without accents, so "triceps" finds "tríceps".
    static func searchKey(_ text: String) -> String { normal(text.folding(options: .diacriticInsensitive, locale: nil)) }

    /// What an exercise is found by: its name, its aliases and its Spanish name, in both languages.
    private static func searchNames(_ exercise: Exercise) -> [String] {
        let spanish = exercise.custom ? nil : SpanishNames.exercises[exercise.name] ?? SpanishNames.searchOnly[exercise.name]
        return ([exercise.name] + exercise.aliases + (spanish.map { [$0] } ?? [])).map(searchKey)
    }

    static func normal(_ text: String) -> String {
        text.lowercased().replacingOccurrences(of: "&", with: " and ")
            .split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }.joined(separator: " ")
    }
}

let gregorian = Calendar(identifier: .gregorian)

/// The phone's calendar day, written as the API writes it.
public func calendarDay(_ date: Date) -> String {
    let parts = gregorian.dateComponents([.year, .month, .day], from: date)
    return String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
}

public func calendarDay(_ date: Date, addingDays days: Int) -> String {
    calendarDay(gregorian.date(byAdding: .day, value: days, to: date) ?? date)
}

/// Noon on that day here. Nil if it is not a day.
public func calendarDate(_ day: String) -> Date? {
    let parts = day.split(separator: "-").compactMap { Int($0) }
    guard parts.count == 3 else { return nil }
    return gregorian.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12))
}

/// The seven days of this week, from Monday. -1 is last week.
public func thisWeek(_ now: Date, addingWeeks weeks: Int = 0) -> [String] {
    let sinceMonday = (gregorian.component(.weekday, from: now) + 5) % 7
    return (0..<7).map { calendarDay(now, addingDays: 7 * weeks + $0 - sinceMonday) }
}

/// 100, 102.5 or 61.25: at most two decimals, and none that say nothing.
public func plain(_ number: Double) -> String {
    let rounded = (number * 100).rounded() / 100
    return rounded == rounded.rounded() ? String(Int(rounded)) : String(rounded)
}

extension Log {
    /// What the server says about one lift after a change or a delete: a best can go down.
    public mutating func setBests(_ records: ExerciseRecords, of exercise: Int) {
        let fresh = Bests(records)
        bests[exercise] = fresh.isEmpty ? nil : fresh
    }
}
