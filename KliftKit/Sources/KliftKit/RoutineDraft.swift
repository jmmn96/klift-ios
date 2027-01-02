import Foundation

/// The routine being written (klift ADR 0024). It is kept on the phone until it is saved or thrown away.
public struct RoutineDraft: Codable, Equatable, Sendable {
    public struct Line: Codable, Equatable, Identifiable, Sendable {
        public let id: UUID
        public var sets: String, reps: String
        /// Empty: the weight from last time.
        public var weight: String
        public var isWarmup: Bool

        init(_ planned: PlannedSets) {
            (id, sets, reps) = (UUID(), String(planned.sets), String(planned.reps))
            (weight, isWarmup) = (planned.weightKg.map(plain) ?? "", planned.isWarmup)
        }
    }

    public struct Item: Codable, Equatable, Identifiable, Sendable {
        public let id: UUID
        public let exerciseId: Int?
        public let wodId: Int?
        /// None: the sets from last time.
        public var lines: [Line]
    }

    public let routineId: UUID?
    public var name: String
    public var items: [Item]
    private let original: [PlannedItem]?
    private let originalName: String
    var before: Set<UUID>?

    struct PlannedItem: Codable, Equatable { var exerciseId: Int?; var wodId: Int?; var sets: [PlannedSets] }
    struct Body: Encodable { let name: String; let items: [PlannedItem] }

    public init() { self.init(id: nil, name: "", items: [], isNew: true) }

    public init(editing routine: Routine) {
        self.init(id: routine.id, name: routine.name, items: routine.items.map { .init(exerciseId: $0.exerciseId, wodId: $0.wodId, sets: $0.sets) }, isNew: false)
    }

    /// From what was done in a session: its lifts and named WODs in order. The weights are left out, so they follow last time.
    public init(from session: TrainingSession, in log: Log) {
        let lifts = log.entries(in: session.id).map { (at: $0.createdAt, item: PlannedItem(exerciseId: $0.exercise.id, sets: $0.sets.planned)) }
        let wods = log.results(in: session.id).compactMap { result in result.wodId.map { (at: result.createdAt, item: PlannedItem(wodId: $0, sets: [])) } }
        self.init(id: nil, name: session.title, items: (lifts + wods).sorted { $0.at < $1.at }.map(\.item), isNew: true)
    }

    /// What Klift made (klift ADR 0047). The weights are left out: they follow last time, or stay empty.
    public init(_ made: RoutineMaker) {
        self.init(id: nil, name: made.name, items: made.items.map {
            PlannedItem(exerciseId: $0.exercise.id, sets: [PlannedSets(sets: $0.sets, reps: $0.reps, weightKg: nil, isWarmup: false)])
        }, isNew: true)
    }

    private init(id: UUID?, name: String, items: [PlannedItem], isNew: Bool) {
        (routineId, self.name, originalName, original) = (id, name, isNew ? "" : name, isNew ? nil : items)
        self.items = items.map { Item(id: UUID(), exerciseId: $0.exerciseId, wodId: $0.wodId, lines: $0.sets.map(Line.init)) }
    }

    /// Adds a lift with the sets of last time, else 3 × 5.
    public mutating func add(_ exercise: Exercise, lastTime: Entry?) {
        let planned = lastTime?.sets.planned ?? [PlannedSets(sets: 3, reps: exercise.timed ? 30 : 5, weightKg: nil, isWarmup: false)]
        items.append(Item(id: UUID(), exerciseId: exercise.id, wodId: nil, lines: planned.map(Line.init)))
    }

    public mutating func add(_ wod: Wod) { items.append(Item(id: UUID(), exerciseId: nil, wodId: wod.id, lines: [])) }

    /// Another line, like the last one but never a warm-up.
    public mutating func addLine(to id: UUID) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        var line = Line(PlannedSets(sets: 3, reps: 5, weightKg: nil, isWarmup: false))
        if let last = items[i].lines.last { (line.sets, line.reps, line.weight) = (last.sets, last.reps, last.weight) }
        items[i].lines.append(line)
    }

    public var isDirty: Bool {
        guard let original else { return !name.trimmed.isEmpty || !items.isEmpty }
        return name.trimmed != originalName || (try? planned()) != original
    }

    func body(in log: Log) throws -> Body {
        guard !name.trimmed.isEmpty else { throw DraftProblem(message: tr("Give the routine a name")) }
        guard !items.isEmpty else { throw DraftProblem(message: tr("Add at least one lift or WOD")) }
        guard items.count <= 40 else { throw DraftProblem(message: tr("A routine holds up to 40 lifts and WODs")) }
        return Body(name: name.trimmed, items: try planned(name: { log.exercise($0)?.shownName }, isTimed: { log.exercise($0)?.timed == true }))
    }

    private func planned(name: (Int) -> String? = { _ in nil }, isTimed: (Int) -> Bool = { _ in false }) throws -> [PlannedItem] {
        try items.map { item in
            let lift = item.exerciseId.flatMap(name) ?? tr("Lift")
            guard item.lines.count <= 20 else { throw DraftProblem(message: tr("\(lift): up to 20 lines")) }
            return PlannedItem(exerciseId: item.exerciseId, wodId: item.wodId, sets: try item.lines.map { line in
                guard let sets = parseNumber(line.sets), (1...20).contains(sets) else { throw DraftProblem(message: tr("\(lift): sets run from 1 to 20")) }
                guard let reps = parseNumber(line.reps), (1...1000).contains(reps) else { throw DraftProblem(message: item.exerciseId.map(isTimed) == true ? tr("\(lift): add the seconds") : tr("\(lift): add the reps")) }
                let weight = parseNumber(line.weight)
                guard line.weight.trimmed.isEmpty || weight.map({ (0...1000).contains($0) }) == true else { throw DraftProblem(message: tr("\(lift): check the weight")) }
                return PlannedSets(sets: Int(sets.rounded()), reps: Int(reps.rounded()), weightKg: weight == 0 ? nil : weight, isWarmup: line.isWarmup)
            })
        }
    }
}

extension Log {
    /// A session with a lift or a named WOD can become a routine, unless there is one with the same exercises and WODs.
    public func canBecomeRoutine(_ session: UUID) -> Bool {
        let lifts = Set(entries(in: session).map(\.exercise.id)), wods = Set(results(in: session).compactMap(\.wodId))
        guard !lifts.isEmpty || !wods.isEmpty else { return false }
        return !routines.contains { Set($0.items.compactMap(\.exerciseId)) == lifts && Set($0.items.compactMap(\.wodId)) == wods }
    }

    /// The past sessions that can become a routine, newest first. Of sessions with the same exercises and WODs only the newest.
    public func sessionsForRoutines(now: Date) -> [TrainingSession] {
        struct Contents: Hashable { var lifts = Set<Int>(), wods = Set<Int>() }
        var contents: [UUID: Contents] = [:]
        for entry in entries { if let id = entry.sessionId { contents[id, default: Contents()].lifts.insert(entry.exercise.id) } }
        for result in results { if let id = result.sessionId, let wod = result.wodId { contents[id, default: Contents()].wods.insert(wod) } }
        var seen = Set(routines.map { Contents(lifts: Set($0.items.compactMap(\.exerciseId)), wods: Set($0.items.compactMap(\.wodId))) })
        return latestSessions.filter { session in !session.isOpen(at: now) && contents[session.id].map { seen.insert($0).inserted } == true }
    }
}

extension [LiftSet] {
    /// Done sets as lines, without weights (`linesOf` in `web/routine.js`). A left and a right set are one.
    var planned: [PlannedSets] {
        var lines: [PlannedSets] = []
        for set in contains(where: { $0.side == .left }) ? filter({ $0.side != .right }) : self {
            if let last = lines.last, last.reps == set.reps, last.isWarmup == set.isWarmup, last.sets < 20 {
                lines[lines.count - 1].sets += 1
            } else {
                lines.append(PlannedSets(sets: 1, reps: set.reps, weightKg: nil, isWarmup: set.isWarmup))
            }
        }
        return Array<PlannedSets>(lines.prefix(20))
    }
}
