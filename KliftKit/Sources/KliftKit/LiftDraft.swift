import Foundation

/// One row of the lift being logged. Numbers stay text, exactly as typed, until they are saved.
public struct DraftSet: Codable, Identifiable, Equatable, Sendable {
    public enum Field: Sendable, Hashable { case weight, reps, rpe }

    public let id: UUID
    public internal(set) var weight = ""
    public internal(set) var reps = ""
    public internal(set) var rpe = ""
    public internal(set) var side: Side?
    public internal(set) var isWarmup = false
    public internal(set) var isDone = false
    /// Filled in from last time, and nobody has said yet that it was done (klift ADR 0021).
    public internal(set) var isSuggested = false

    init() { id = UUID() }

    init(_ set: LiftSet) {
        self.init()
        weight = set.weightKg > 0 ? plain(set.weightKg) : ""
        reps = String(set.reps)
        rpe = set.rpe.map(plain) ?? ""
        (side, isWarmup) = (set.side, set.isWarmup)
    }

    /// Will this set be saved?
    public var counts: Bool { (parseNumber(reps) ?? 0) >= 0.5 && (!isSuggested || isDone) }

    public subscript(field: Field) -> String {
        switch field { case .weight: weight; case .reps: reps; case .rpe: rpe }
    }
}

/// What the lock screen shows of the lift being logged.
public struct LiftStatus: Codable, Hashable, Sendable {
    public struct Next: Codable, Hashable, Sendable {
        public let number: Int
        public let weight: String
        public let reps: String
        public let isWarmup: Bool
        public let step: Double
        /// In seconds. Nil: kept by an app from before there were any.
        public var isTimed: Bool?

        /// "102.5 kg × 5"
        public var text: String {
            let kg = Language.current == .spanish ? weight.replacingOccurrences(of: ".", with: ",") : weight
            let unit = isTimed == true ? "s" : weight.isEmpty ? tr("reps") : ""
            let count = [weight.isEmpty ? reps : "× \(reps)", unit].filter { !$0.isEmpty }.joined(separator: " ")
            return [kg.isEmpty ? "" : "\(kg) kg", reps.isEmpty ? "" : count].filter { !$0.isEmpty }.joined(separator: " ")
        }
    }

    public let exercise: String
    public let count: Int
    /// Nil when every set is done: time to save.
    public let next: Next?
    public let toSave: Int
    /// Seconds to rest after a working set.
    public let rest: Int
    public var problem: String?
}

public struct DraftProblem: LocalizedError, Equatable {
    public let message: String
    public var errorDescription: String? { message }
}

/// The lift being logged or changed. It is kept on the phone until it is saved or thrown away.
public struct LiftDraft: Codable, Equatable, Sendable {
    public let sessionId: UUID
    public internal(set) var entryId: UUID? // nil for a new lift
    /// Which lift of the open session, or of the queue, this is. Nil for one that was never in either.
    public var liftId: UUID?
    public private(set) var exercise: Exercise?
    public internal(set) var sets: [DraftSet]
    /// What was changed in the sets from last time, if anything (klift ADR 0058).
    var nextStep: NextStep?
    /// The lift the numbers of a plan come from (klift ADR 0065). Nil without a plan, and in a draft of an older version.
    public internal(set) var basedOn: UUID?
    public var notes: String
    var original: Original?
    /// The lifts in the session before the first try to save this one. Set once a save was tried, so a
    /// later try can tell whether the first one arrived after all.
    var before: Set<UUID>?

    struct Original: Codable, Equatable { let exercise: Int?; let notes: String; let sets: [LiftSet] }

    public init(sessionId: UUID) {
        (self.sessionId, entryId, exercise, sets, notes) = (sessionId, nil, nil, [DraftSet()], "")
    }

    /// A lift that is on the server, as it shows in the open session: every set is done.
    public init(done entry: Entry, in session: UUID) {
        self.init(editing: entry, in: session)
        for i in sets.indices { sets[i].isDone = true }
    }

    public init(editing entry: Entry, in session: UUID) {
        (sessionId, entryId, exercise, notes) = (session, entry.id, entry.exercise, entry.notes)
        sets = entry.sets.map(DraftSet.init)
        original = Original(exercise: entry.exercise.id, notes: entry.notes, sets: entry.sets)
    }

    /// The server has it now, as `entry`. The rows stay as they are: a field that has the keyboard keeps it.
    public mutating func saved(as entry: Entry) {
        entryId = entry.id
        original = Original(exercise: entry.exercise.id, notes: entry.notes, sets: entry.sets)
        before = nil
    }

    /// The server doesn't have it any more, such as one deleted on another device: saving it makes a new one.
    public mutating func asNew() { (entryId, original, before) = (nil, nil, nil) }

    /// Throws what keeps it from being saved.
    public func check() throws {
        guard exercise != nil else { throw DraftProblem(message: tr("Pick an exercise")) }
        _ = try setsToSave()
    }

    /// Is there something to save that the server doesn't have? A suggestion that isn't ticked is no difference.
    public var needsSending: Bool {
        guard exercise != nil, let now = try? setsToSave() else { return false }
        guard let original else { return true }
        return Original(exercise: exercise?.id, notes: notes.trimmed, sets: now) != original
    }

    /// Is the entry something else than what this was loaded from or saved as?
    func differs(from entry: Entry) -> Bool {
        var same = self
        same.saved(as: entry)
        return same.original != original
    }

    /// What is wrong with it. Nil for a lift that nobody touched.
    public var problem: String? {
        guard sets.contains(where: { $0.counts || Self.isTouched($0) }) else { return nil }
        do { _ = try setsToSave() } catch { return error.localizedDescription }
        return nil
    }

    /// Picks the exercise. Last time's sets come along, without their RPE, unless something was already logged here.
    /// With planned sets, those are filled in instead (klift ADR 0024).
    public mutating func pick(_ exercise: Exercise, lastTime: Entry?, planned: [PlannedSets] = []) {
        let untouched = entryId == nil && !sets.contains(where: Self.isTouched)
        self.exercise = exercise
        guard untouched else { return }
        (nextStep, basedOn) = (nil, nil)
        if !planned.isEmpty {
            basedOn = lastTime?.id
            sets = planned.sets(for: exercise, lastTime: lastTime?.sets ?? [])
            return
        }
        sets = (lastTime?.sets ?? []).map {
            var set = DraftSet($0)
            (set.rpe, set.isSuggested) = ("", true)
            return set
        }
        if sets.isEmpty { sets = [DraftSet()] }
    }

    /// Typing in a suggested set makes it yours. A text field may report the text it already had: that is not typing.
    public mutating func type(_ text: String, in field: DraftSet.Field, of id: UUID) {
        change(id) { set in
            guard set[field] != text else { return }
            switch field { case .weight: set.weight = text; case .reps: set.reps = text; case .rpe: set.rpe = text }
            set.isSuggested = false
        }
    }

    /// −/+ on the weight. It does not count as doing the set, and suggested sets after it that had the
    /// same weight and warm-up mark follow.
    /// A barbell never gets lighter than the bar.
    public mutating func nudge(_ id: UUID, by kg: Double, bar: Double = 20) {
        guard let i = sets.firstIndex(where: { $0.id == id }) else { return }
        let old = sets[i].weight
        let least = exercise?.isBarbell == true ? bar : 0
        let new = max(least, parseNumber(old).map { $0 + kg } ?? least + max(0, kg))
        sets[i].weight = new > 0 ? plain(new) : ""
        for k in sets.indices.dropFirst(i + 1)
        where sets[k].isSuggested && !sets[k].isDone && sets[k].weight == old && sets[k].isWarmup == sets[i].isWarmup {
            sets[k].weight = sets[i].weight
        }
    }

    /// One rep more or less, or five seconds. Like −/+ on the weight, it does not count as doing the set.
    public mutating func nudgeReps(_ id: UUID, by steps: Int) {
        let reps = exercise?.timed == true ? steps * Self.secondsStep : steps
        change(id) { $0.reps = String(max(1, Int((parseNumber($0.reps) ?? 0).rounded()) + reps)) }
    }

    /// How hard a set was. The same value again takes it away. It does not count as doing the set.
    public mutating func rate(_ id: UUID, rpe: Double) {
        change(id) { $0.rpe = parseNumber($0.rpe) == rpe ? "" : plain(rpe) }
    }

    public static let secondsStep = 5

    /// What a set still needs before it can be ticked. The list has a field for it; one set at a time says it instead.
    public func missing(_ id: UUID) -> String? {
        guard let exercise, let set = sets.first(where: { $0.id == id }) else { return nil }
        if (parseNumber(set.reps) ?? 0) < 0.5 { return exercise.timed ? tr("Add the seconds first") : tr("Add the reps first") }
        if set.isSuggested, set.weight.isEmpty, exercise.step != nil { return tr("Add the weight first") }
        return nil
    }

    public mutating func toggleDone(_ id: UUID) { change(id) { $0.isDone.toggle() } }
    /// The first set that is not ticked, with its number.
    public var next: (number: Int, set: DraftSet)? {
        sets.firstIndex { !$0.isDone }.map { ($0 + 1, sets[$0]) }
    }

    /// Nil unless a new lift is being logged.
    func status(rest: Int) -> LiftStatus? {
        guard let exercise else { return nil }
        return LiftStatus(exercise: exercise.shownName, count: sets.count, next: next.map { number, set in
            .init(number: number, weight: set.weight, reps: set.reps, isWarmup: set.isWarmup, step: exercise.step ?? 2.5, isTimed: exercise.timed)
        }, toSave: countToSave, rest: rest)
    }

    public mutating func toggleWarmup(_ id: UUID) { change(id) { $0.isWarmup.toggle() } }
    public mutating func nextSide(_ id: UUID) {
        change(id) { $0.side = switch $0.side { case nil: .left; case .left: .right; case .right: nil } }
    }

    /// Copies the last set. For one-sided lifts it takes the other side.
    public mutating func addSet() {
        var set = DraftSet()
        if let last = sets.last {
            (set.weight, set.reps) = (last.weight, last.reps)
            set.side = switch last.side { case .left: .right; case .right: .left; case nil: nil }
        }
        sets.append(set)
    }

    public mutating func remove(_ id: UUID) {
        sets.removeAll { $0.id == id }
        if sets.isEmpty { sets = [DraftSet()] }
    }

    /// The exercise a changed lift had when it was opened.
    public var exerciseBefore: Int? { original?.exercise }

    private var isTimed: Bool { exercise?.timed == true }

    public var countToSave: Int { sets.count(where: \.counts) }

    /// Is there anything here that would be lost?
    public var isDirty: Bool {
        guard let original else { return !notes.trimmed.isEmpty || sets.contains(where: Self.isTouched) }
        guard let now = try? setsToSave() else { return true }
        return Original(exercise: exercise?.id, notes: notes.trimmed, sets: now) != original || countToSave != sets.count
    }

    /// The step a plan or last time suggested, also after it is done: its line keeps its place then.
    public var suggestedStep: NextStep? { nextStep }

    /// The sets that count, or what is wrong with them. Nothing unreadable is ever saved as 0 kg.
    func setsToSave() throws -> [LiftSet] {
        let ready = try sets.enumerated().filter(\.element.counts).map { index, set in
            let n = index + 1
            guard set.weight.trimmed.isEmpty || parseNumber(set.weight).map({ (0...1000).contains($0) }) == true else {
                throw DraftProblem(message: tr("Check the weight of set \(n)"))
            }
            if set.isSuggested, set.weight.isEmpty, exercise?.step != nil {
                throw DraftProblem(message: tr("Add the weight for set \(n)"))
            }
            guard let reps = parseNumber(set.reps), reps <= 1000 else { throw DraftProblem(message: isTimed ? tr("Check the seconds of set \(n)") : tr("Check the reps of set \(n)")) }
            guard set.rpe.trimmed.isEmpty || parseNumber(set.rpe).map({ (1...10).contains($0) }) == true else {
                throw DraftProblem(message: tr("RPE runs from 1 to 10"))
            }
            return LiftSet(weightKg: parseNumber(set.weight) ?? 0, reps: Int(reps.rounded()), rpe: parseNumber(set.rpe),
                           side: set.side, isWarmup: set.isWarmup)
        }
        if let i = sets.firstIndex(where: { !$0.counts && !$0.isSuggested && !($0.weight + $0.reps).trimmed.isEmpty }) {
            throw DraftProblem(message: isTimed ? tr("Add the seconds for set \(i + 1), or remove it") : tr("Add the reps for set \(i + 1), or remove it"))
        }
        guard !ready.isEmpty else {
            throw DraftProblem(message: sets.contains(where: \.isSuggested) ? tr("Tick the sets you did first") : isTimed ? tr("Add seconds to at least one set") : tr("Add reps to at least one set"))
        }
        return ready
    }

    private mutating func change(_ id: UUID, _ edit: (inout DraftSet) -> Void) {
        if let i = sets.firstIndex(where: { $0.id == id }) { edit(&sets[i]) }
    }

    /// The sets as numbers, without those that have no reps yet.
    public var numbers: [(weight: Double, reps: Int, isWarmup: Bool)] {
        sets.compactMap { set in parseNumber(set.reps).map { (parseNumber(set.weight) ?? 0, Int($0), set.isWarmup) } }
    }

    private static func isTouched(_ set: DraftSet) -> Bool {
        set.isSuggested ? set.isDone : !(set.weight + set.reps + set.rpe).isEmpty
    }
}

extension String {
    public var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

/// "102.5" and "102,5": a Spanish keypad types a comma.
public func parseNumber(_ text: String) -> Double? {
    Double(text.trimmed.replacingOccurrences(of: ",", with: ".")).flatMap { $0.isFinite ? $0 : nil }
}
