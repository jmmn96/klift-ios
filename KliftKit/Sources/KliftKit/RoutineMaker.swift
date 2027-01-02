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
    /// Counted in seconds: `reps` holds them. Apart, because an app from before would say reps (klift ADR 0052).
    let timed: [Pick]?
    var all: [Pick] { picks + (timed ?? []) }
    /// Up to here a set needs a heavy weight.
    static let heavyReps = 7
    /// Few reps with much weight, for people who run too (klift ADR 0065). It has the same lifts as Legs: one of the two.
    public var isHeavy: Bool { !all.isEmpty && all.allSatisfy { $0.reps <= Self.heavyReps } }
    public var id: String { key }
    /// For the screen. `name` is the server's.
    public var shownName: String { shownRoutineGroup(key: key, name: name) }
}

/// "Make me a routine" (klift ADR 0047): from muscles, time and equipment to exercises, sets and reps. Fixed rules: the same answers and
/// the same log always give the same routines (`choices`, klift ADR 0050). A proposal, and never training. All its numbers are here.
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
        public var text: String {
            let amount = "\(sets) × \(exercise.times(reps))"
            return exercise.unilateral ? tr("\(amount) each side") : amount
        }
    }

    public static let times = [30, 45, 60]
    /// Someone with fewer lifting days than this in the log is probably new. Only the first answer to the question.
    static let fewDays = 8
    /// No extra growth could be found above about 11 sets for a muscle in one session (Remmert 2026).
    static let mostSets = 11.0, enoughSets = 10.0
    /// Little is gained above 18 to 20 sets a week (ACSM 2026).
    static let mostInAWeek = 20.0, fewestSets = 4.0
    /// How many different routines there are at most for the same answers, and how many tries to find them.
    static let mostChoices = 8, tries = 60
    static let secondsOfASet = 45.0, minutesToSetUp = 3.0, minutesOverTime = 2.0

    public private(set) var name = ""
    public private(set) var items: [Item] = []
    /// About how long it takes, with the user's own rest.
    public private(set) var minutes = 0
    /// Chosen muscles that get less, because of what the last 7 days already had, with those sets.
    public private(set) var trainedLately: [(muscle: Muscle, sets: Double)] = []
    /// Chosen groups with too few exercises for this equipment. They are not in the routine.
    public private(set) var tooFew: [RoutineGroup] = []
    /// "Heavy legs" for someone new: then it isn't about the equipment.
    public private(set) var isTooEarly = false
    /// Chosen groups with too few one-sided exercises. They get the usual ones.
    public private(set) var notOneSided: [RoutineGroup] = []

    public static func == (a: Self, b: Self) -> Bool {
        a.name == b.name && a.items == b.items && a.minutes == b.minutes && a.tooFew == b.tooFew && a.notOneSided == b.notOneSided
    }

    /// What doesn't change between the choices, so it is worked out once.
    private struct Base {
        let log: Log
        let known: [Int: Exercise]
        /// Done in the last six weeks.
        let lately: Set<Int>
        let week: [Muscle: Double]
        /// What the other days of a gym week already have: a muscle with little goes first, after the main lifts. Empty for a single routine.
        var carried: [Muscle: Double] = [:]

        init(_ log: Log, now: Date) {
            self.log = log
            known = Dictionary(log.exercises.map { ($0.id, $0) }) { first, _ in first }
            let since = calendarDay(now, addingDays: -42)
            lately = Set(log.entries.filter { $0.performedOn >= since }.map(\.exercise.id))
            week = MuscleWork(log, days: 7, until: now).sets
        }

        /// For a week that repeats, the days before this one count, and not what was done lately.
        init(_ log: Log, now: Date, week: [Muscle: Double]) {
            let base = Base(log, now: now)
            (self.log, known, lately, self.week, carried) = (log, base.known, base.lately, week, week)
        }
    }

    /// The first routine for these answers.
    public init(_ wish: Wish, log: Log, now: Date) { self.init(wish, Base(log, now: now), shuffle: 0) }

    /// Different routines for the same answers: the first one, then each time the one that has the least in common with the one before.
    /// What is saved under Routines already goes last: who asks again wants something new.
    public static func choices(_ wish: Wish, log: Log, now: Date) -> [RoutineMaker] { choices(wish, Base(log, now: now)) }

    /// For a day of a gym week: `week` is what the days before it have.
    static func choices(_ wish: Wish, log: Log, now: Date, week: [Muscle: Double]) -> [RoutineMaker] { choices(wish, Base(log, now: now, week: week)) }

    private static func choices(_ wish: Wish, _ base: Base) -> [RoutineMaker] {
        let log = base.log, first = RoutineMaker(wish, base, shuffle: 0)
        guard !first.items.isEmpty else { return [first] }
        let saved = Set(log.routines.map { Set($0.items.compactMap(\.exerciseId)) })
        func size(_ made: RoutineMaker) -> Int { made.items.reduce(0) { $0 + $1.sets } }
        var seen: Set<Set<Int>> = [first.ids], left: [RoutineMaker] = []
        for n in 1...tries {
            let made = RoutineMaker(wish, base, shuffle: UInt64(n))
            // as much training as the first one, or nearly
            if size(made) >= size(first) - 2, seen.insert(made.ids).inserted { left.append(made) }
        }
        var result = [first]
        while result.count < mostChoices, !left.isEmpty {
            let shown = result.reduce(into: [Int: Int]()) { counts, made in for id in made.ids { counts[id, default: 0] += 1 } }
            func rank(_ made: RoutineMaker) -> (Double, Double) {
                let size = Double(made.ids.count)
                return (Double(made.ids.intersection(result.last!.ids).count) / size, Double(made.ids.reduce(0) { $0 + (shown[$1] ?? 0) }) / size)
            }
            let best = left.indices.min { rank(left[$0]) < rank(left[$1]) }!
            result.append(left.remove(at: best))
        }
        return result.filter { !saved.contains($0.ids) } + result.filter { saved.contains($0.ids) }
    }

    private var ids: Set<Int> { Set(items.map(\.id)) }

    /// 0 is the order of the list, with what you already do first among alike exercises. Any other number mixes it, always in the same way.
    private init(_ wish: Wish, _ base: Base, shuffle: UInt64) {
        let (log, known) = (base.log, base.known)
        func usable(_ group: RoutineGroup) -> [RoutineGroup.Pick] {
            group.all.filter {
                guard let exercise = known[$0.exerciseId] else { return false }
                return wish.setup.has.contains($0.setup) && ($0.simple || !wish.isNew) && !(wish.noBarbell && exercise.isBarbell)
            }
        }
        func oneSided(_ group: RoutineGroup) -> [RoutineGroup.Pick] { usable(group).filter { known[$0.exerciseId]!.unilateral } }
        // What is heavy comes first, and a lift that is in two groups has the reps of that one
        let all = log.routineGroups.filter { wish.groups.contains($0.key) }, chosen = all.filter(\.isHeavy) + all.filter { !$0.isHeavy }
        tooFew = chosen.filter { usable($0).count < 2 }
        isTooEarly = wish.isNew && tooFew.contains(where: \.isHeavy)
        let groups = chosen.filter { usable($0).count >= 2 }
        if wish.oneSided { notOneSided = groups.filter { oneSided($0).count < 2 } }
        guard !groups.isEmpty else { return }

        // Of two alike exercises, the one with dumbbells if you want those, then the one you already do
        var seen = Set<Int>(), dice = Dice(state: shuffle)
        let picks = groups.flatMap { group in
            let all = wish.oneSided && !notOneSided.contains(group) ? oneSided(group) : usable(group)
            func isDumbbell(_ pick: RoutineGroup.Pick) -> Bool { wish.noBarbell && known[pick.exerciseId]!.equipment == "dumbbell" }
            var kinds: [String] = []
            for pick in all where !kinds.contains(pick.pattern) { kinds.append(pick.pattern) }
            var place = Dictionary(uniqueKeysWithValues: kinds.enumerated().map { ($0.element, Double($0.offset)) })
            var turn = Dictionary(uniqueKeysWithValues: all.enumerated().map { ($0.element.exerciseId, (base.lately.contains($0.element.exerciseId) ? 0 : 1000) + Double($0.offset)) })
            if shuffle > 0 {
                // The heavier kinds stay before the lighter ones, and the best of them come first more often. Alike exercises are as good as each
                // other, but one with weights goes before one without: no bodyweight squats in a gym while there is a rack
                let heavy = Set(all.filter { $0.reps <= 10 }.map(\.pattern))
                for kind in kinds { place[kind]! += dice.roll() * (group.isHeavy ? 2 : 3) + (heavy.contains(kind) || heavy.isEmpty ? 0 : 100) }
                for pick in all { turn[pick.exerciseId] = dice.roll() + (pick.setup == Setup.none.rawValue ? 1 : 0) }
            }
            return all.sorted { a, b in
                (place[a.pattern]!, isDumbbell(a) ? 0 : 1, turn[a.exerciseId]!) < (place[b.pattern]!, isDumbbell(b) ? 0 : 1, turn[b.exerciseId]!)
            }
        }.filter { seen.insert($0.exerciseId).inserted }

        var muscles: [String] = []
        for muscle in groups.flatMap(\.muscles) where !muscles.contains(muscle) { muscles.append(muscle) }
        let last = groups.flatMap { $0.last ?? [] }.filter { !muscles.contains($0) }
        var room: [String: Double] = [:]
        for key in muscles + last {
            let done = Muscle(rawValue: key).flatMap { base.week[$0] } ?? 0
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
            let turnOf = muscles + (isWaiting ? [] : last)
            // The first two are the main lifts, with 3 sets. After them, what had little on the other days of the week
            func had(_ key: String) -> Double { items.count < 2 ? 0 : Muscle(rawValue: key).flatMap { base.carried[$0] } ?? 0 }
            // First another kind of movement for the muscle with the fewest sets so far, then more of the same kind
            for again in [false, true] {
                for muscle in turnOf.enumerated().sorted(by: { (sets[$0.element] ?? 0, had($0.element), $0.offset) < (sets[$1.element] ?? 0, had($1.element), $1.offset) }).map(\.element) {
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
        let rest = Double(settings.exerciseRest[exercise.id] ?? settings.restS), work = (exercise.timed ? Double(pick.reps) : secondsOfASet) * (exercise.unilateral ? 2 : 1)
        return (pick.setup == Setup.none.rawValue ? 1 : minutesToSetUp) + Double(count) * (work + rest) / 60
    }

    /// "Glutes and arms", with a number when you have one with that name: sessions find their routine by name (klift ADR 0024).
    private static func name(_ groups: [RoutineGroup], in log: Log) -> String {
        let names = groups.enumerated().map { $0.offset == 0 ? $0.element.shownName : $0.element.shownName.lowercased() }
        let name = listed(names)
        let taken = Set(log.routines.map { Log.normal($0.name) })
        return ([name] + (2...99).map { "\(name) \($0)" }).first { !taken.contains(Log.normal($0)) } ?? name
    }
}

/// Numbers that look random and are the same every time (SplitMix64). Swift's own hash and `shuffled()` differ at every launch.
private struct Dice {
    var state: UInt64
    /// From 0 up to 1.
    mutating func roll() -> Double {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return Double((z ^ (z >> 31)) >> 11) / Double(1 << 53)
    }
}

extension KeyedDecodingContainer {
    /// A copy on the phone, or a server, from before "Make me a routine" has none. Then the app doesn't offer it.
    func decode(_ type: [RoutineGroup].Type, forKey key: Key) throws -> [RoutineGroup] { try decodeIfPresent(type, forKey: key) ?? [] }
}
