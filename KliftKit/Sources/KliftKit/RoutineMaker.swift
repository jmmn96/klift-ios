import Foundation

/// A muscle group and the exercises that suit it, best first. The list is the server's (klift ADR 0047, `app/routine_groups.py`).
public struct RoutineGroup: Codable, Equatable, Identifiable, Sendable {
    public struct Pick: Codable, Equatable, Sendable {
        public let exerciseId: Int
        let pattern: String
        let setup: String
        let simple: Bool
        let reps: Int
    }

    public let key: String
    public let name: String
    let muscles: [String]
    /// Muscles that get something once the others had an exercise, at the end: calves on a leg day. Older servers don't send it.
    let last: [String]?
    let picks: [Pick]
    public var id: String { key }
}

/// "Make me a routine" (klift ADR 0047): from muscles, time and equipment to exercises, sets and reps. Fixed rules: the same answers and
/// the same log always give the same routine. It is a proposal, and never training. All its numbers are here.
public struct RoutineMaker: Equatable, Sendable {
    /// What there is to train with. More of it includes the less.
    public enum Setup: String, CaseIterable, Identifiable, Sendable {
        case gym, dumbbells, none
        public var id: String { rawValue }
        var has: Set<String> {
            switch self { case .gym: ["none", "dumbbells", "gym"]; case .dumbbells: ["none", "dumbbells"]; case .none: ["none"] }
        }
    }

    /// The answers.
    public struct Wish: Equatable, Sendable {
        public var groups: Set<String>
        public var minutes: Int
        public var setup: Setup
        /// Simpler exercises, and 2 sets of each.
        public var isNew: Bool
        /// No barbell, and of two alike exercises the one with dumbbells.
        public var noBarbell: Bool
        /// Only exercises for one arm or leg at a time.
        public var oneSided: Bool

        public init(_ groups: Set<String> = [], minutes: Int = 45, setup: Setup = .gym, isNew: Bool = false, noBarbell: Bool = false, oneSided: Bool = false) {
            (self.groups, self.minutes, self.setup) = (groups, minutes, setup)
            (self.isNew, self.noBarbell, self.oneSided) = (isNew, noBarbell, oneSided)
        }
    }

    public struct Item: Equatable, Identifiable, Sendable {
        public let exercise: Exercise
        public let sets: Int
        public let reps: Int
        public var id: Int { exercise.id }
        public var text: String { "\(sets) × \(reps)" + (exercise.unilateral ? " each side" : "") }
    }

    public static let times = [30, 45, 60]
    /// Someone with fewer lifting days than this in the log is probably new. Only the first answer to the question.
    static let fewDays = 8
    /// No extra growth could be found above about 11 sets for a muscle in one session (Remmert 2026).
    static let mostSets = 11.0, enoughSets = 10.0
    /// Little is gained above 18 to 20 sets a week (ACSM 2026).
    static let mostInAWeek = 20.0, fewestSets = 4.0
    static let secondsOfASet = 45.0, minutesToSetUp = 3.0, minutesOverTime = 2.0

    public private(set) var name = ""
    public private(set) var items: [Item] = []
    /// About how long it takes, with the user's own rest.
    public private(set) var minutes = 0
    /// Chosen muscles that get less, because of what the last 7 days already had, with those sets.
    public private(set) var trainedLately: [(muscle: Muscle, sets: Double)] = []
    /// Chosen groups with too few exercises for this equipment. They are not in the routine.
    public private(set) var tooFew: [RoutineGroup] = []
    /// Chosen groups with too few one-sided exercises. They get the usual ones.
    public private(set) var notOneSided: [RoutineGroup] = []

    public static func == (a: Self, b: Self) -> Bool {
        a.name == b.name && a.items == b.items && a.minutes == b.minutes && a.tooFew == b.tooFew && a.notOneSided == b.notOneSided
    }

    public init(_ wish: Wish, log: Log, now: Date) {
        let known = Dictionary(log.exercises.map { ($0.id, $0) }) { first, _ in first }
        func usable(_ group: RoutineGroup) -> [RoutineGroup.Pick] {
            group.picks.filter {
                guard let exercise = known[$0.exerciseId] else { return false }
                return wish.setup.has.contains($0.setup) && ($0.simple || !wish.isNew) && !(wish.noBarbell && exercise.isBarbell)
            }
        }
        func oneSided(_ group: RoutineGroup) -> [RoutineGroup.Pick] { usable(group).filter { known[$0.exerciseId]!.unilateral } }
        let chosen = log.routineGroups.filter { wish.groups.contains($0.key) }
        tooFew = chosen.filter { usable($0).count < 2 }
        let groups = chosen.filter { usable($0).count >= 2 }
        if wish.oneSided { notOneSided = groups.filter { oneSided($0).count < 2 } }
        guard !groups.isEmpty else { return }

        // Of two alike exercises, the one with dumbbells if you want those, then the one you already do
        let since = calendarDay(now, addingDays: -42)
        let lately = Set(log.entries.filter { $0.performedOn >= since }.map(\.exercise.id))
        var seen = Set<Int>()
        let picks = groups.flatMap { group in
            let all = wish.oneSided && !notOneSided.contains(group) ? oneSided(group) : usable(group)
            return all.enumerated().sorted { a, b in
                func place(_ x: (offset: Int, element: RoutineGroup.Pick)) -> (Int, Int, Int, Int) {
                    let id = x.element.exerciseId
                    return (all.firstIndex { $0.pattern == x.element.pattern }!, wish.noBarbell && known[id]!.equipment == "dumbbell" ? 0 : 1, lately.contains(id) ? 0 : 1, x.offset)
                }
                return place(a) < place(b)
            }.map(\.element)
        }.filter { seen.insert($0.exerciseId).inserted }

        var muscles: [String] = []
        for muscle in groups.flatMap(\.muscles) where !muscles.contains(muscle) { muscles.append(muscle) }
        let last = groups.flatMap { $0.last ?? [] }.filter { !muscles.contains($0) }
        let week = MuscleWork(log, days: 7, until: now).sets
        var room: [String: Double] = [:]
        for key in muscles + last {
            let done = Muscle(rawValue: key).flatMap { week[$0] } ?? 0
            room[key] = min(Self.enoughSets, max(Self.fewestSets, Self.mostInAWeek - done))
            if room[key]! < Self.enoughSets, let muscle = Muscle(rawValue: key) { trainedLately.append((muscle, done)) }
        }

        var sets: [String: Double] = [:], trained = Set<String>(), patterns = Set<String>(), time = 0.0
        func fits(_ exercise: Exercise, _ count: Int, _ cost: Double) -> Bool {
            guard time + cost <= Double(wish.minutes) + Self.minutesOverTime else { return false }
            return [(exercise.primaryMuscles, 1.0), (exercise.secondaryMuscles, 0.5)].allSatisfy { keys, weight in
                keys.allSatisfy { sets[$0, default: 0] + Double(count) * weight <= (weight == 1 ? room[$0] : nil) ?? Self.mostSets }
            }
        }
        func next() -> (Item, RoutineGroup.Pick, Double)? {
            let isWaiting = muscles.contains { muscle in !trained.contains(muscle) && picks.contains { known[$0.exerciseId]!.primaryMuscles.contains(muscle) } }
            let now = muscles + (isWaiting ? [] : last)
            // First another kind of movement for the muscle with the fewest sets so far, then more of the same kind
            for again in [false, true] {
                for muscle in now.enumerated().sorted(by: { (sets[$0.element] ?? 0, $0.offset) < (sets[$1.element] ?? 0, $1.offset) }).map(\.element) {
                    for pick in picks where patterns.contains(pick.pattern) == again && !items.contains(where: { $0.id == pick.exerciseId }) {
                        let exercise = known[pick.exerciseId]!
                        guard exercise.primaryMuscles.contains(muscle) else { continue }
                        let most = wish.isNew || items.count >= 2 || room[muscle]! < Self.enoughSets ? 2 : 3
                        for count in stride(from: most, through: 2, by: -1) {
                            let cost = Self.minutes(count, of: exercise, pick, log.settings)
                            if fits(exercise, count, cost) { return (Item(exercise: exercise, sets: count, reps: pick.reps), pick, cost) }
                        }
                    }
                }
            }
            return nil
        }
        while let (item, pick, cost) = next() {
            items.append(item)
            patterns.insert(pick.pattern)
            time += cost
            trained.formUnion(item.exercise.primaryMuscles)
            for key in item.exercise.primaryMuscles { sets[key, default: 0] += Double(item.sets) }
            for key in item.exercise.secondaryMuscles { sets[key, default: 0] += Double(item.sets) / 2 }
        }
        func isLast(_ item: Item) -> Bool { !Set(item.exercise.primaryMuscles).isDisjoint(with: last) && Set(item.exercise.primaryMuscles).isDisjoint(with: muscles) }
        items = items.filter { !isLast($0) } + items.filter(isLast)
        minutes = Int(time.rounded())
        name = Self.name(groups, in: log)
    }

    /// Someone who hasn't lifted on many days yet. The user can say otherwise.
    public static func looksNew(_ log: Log) -> Bool { Set(log.entries.map(\.performedOn)).count < fewDays }

    private static func minutes(_ count: Int, of exercise: Exercise, _ pick: RoutineGroup.Pick, _ settings: Settings) -> Double {
        let rest = Double(settings.exerciseRest[exercise.id] ?? settings.restS), work = secondsOfASet * (exercise.unilateral ? 2 : 1)
        return (pick.setup == Setup.none.rawValue ? 1 : minutesToSetUp) + Double(count) * (work + rest) / 60
    }

    /// "Glutes and arms", with a number when you have one with that name: sessions find their routine by name (klift ADR 0024).
    private static func name(_ groups: [RoutineGroup], in log: Log) -> String {
        let names = groups.enumerated().map { $0.offset == 0 ? $0.element.name : $0.element.name.lowercased() }
        let name = names.count > 1 ? names.dropLast().joined(separator: ", ") + " and " + names.last! : names[0]
        let taken = Set(log.routines.map { Log.normal($0.name) })
        return ([name] + (2...99).map { "\(name) \($0)" }).first { !taken.contains(Log.normal($0)) } ?? name
    }
}

extension KeyedDecodingContainer {
    /// A copy on the phone, or a server, from before "Make me a routine" has none. Then the app doesn't offer it.
    func decode(_ type: [RoutineGroup].Type, forKey key: Key) throws -> [RoutineGroup] { try decodeIfPresent(type, forKey: key) ?? [] }
}
