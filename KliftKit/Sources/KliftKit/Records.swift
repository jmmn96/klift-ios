import Foundation

public struct RepMax: Decodable, Equatable, Sendable {
    public let reps: Int
    public let weightKg: Double
    public let performedOn: String
    public let rpe: Double?
}

/// The heaviest working set for each rep count over the whole log. Real lifts only: no estimates and
/// no warm-ups (klift ADR 0005).
public struct Bests: Decodable, Equatable, Sendable {
    public private(set) var repMaxes: [RepMax] = []
    public private(set) var bestRepsBodyweight: Int?

    public init() {}
    init(_ records: ExerciseRecords) { (repMaxes, bestRepsBodyweight) = (records.repMaxes, records.bestRepsBodyweight) }

    /// The heaviest set of at least this many reps. The first date wins a tie.
    public func best(atLeast reps: Int) -> RepMax? {
        repMaxes.filter { $0.reps >= reps }.min { ($1.weightKg, $0.performedOn) < ($0.weightKg, $1.performedOn) }
    }

    /// The heaviest set of all. More reps win a tie.
    public var heaviest: RepMax? { repMaxes.max { ($0.weightKg, $0.reps) < ($1.weightKg, $1.reps) } }

    var isEmpty: Bool { repMaxes.isEmpty && bestRepsBodyweight == nil }

    /// The best new record in these sets against everything here, which must be older (klift ADR 0022).
    /// A record beats every earlier working set of at least as many reps. With nothing to beat there is none.
    public func record(in sets: [LiftSet]) -> NewRecord? {
        let work = sets.filter { !$0.isWarmup }
        for set in work.filter({ $0.weightKg > 0 }).sorted(by: { ($0.weightKg, $0.reps) > ($1.weightKg, $1.reps) }) {
            if let old = best(atLeast: set.reps), set.weightKg > old.weightKg { return .weight(set, old) }
        }
        let reps = work.filter { $0.weightKg <= 0 }.map(\.reps).max() ?? 0
        if repMaxes.isEmpty, let old = bestRepsBodyweight, reps > old { return .reps(reps, old) }
        return nil
    }

    public mutating func add(_ sets: [LiftSet], on day: String) {
        for set in sets {
            guard set.weightKg > 0 else {
                bestRepsBodyweight = max(bestRepsBodyweight ?? 0, set.reps)
                continue
            }
            if set.isWarmup { continue }
            let new = RepMax(reps: set.reps, weightKg: set.weightKg, performedOn: day, rpe: set.rpe)
            if let i = repMaxes.firstIndex(where: { $0.reps == set.reps }) {
                let old = repMaxes[i]
                if new.weightKg > old.weightKg || (new.weightKg == old.weightKg && day < old.performedOn) { repMaxes[i] = new }
            } else {
                repMaxes.append(new)
            }
        }
        repMaxes.sort { $0.reps < $1.reps }
    }
}

public enum NewRecord: Equatable, Sendable {
    case weight(LiftSet, RepMax)
    case reps(Int, Int)
}

/// The answer of `/exercises/{id}/records`.
public struct ExerciseRecords: Decodable, Sendable {
    public struct Top: Decodable, Sendable, Identifiable {
        public let performedOn: String
        public let topWeightKg: Double
        public var id: String { performedOn }
    }
    public let repMaxes: [RepMax]
    public let bestRepsBodyweight: Int?
    public let sessions: [Top] // oldest first
}

extension Log {
    public struct LatestRecord: Sendable { public let entry: Entry; public let set: LiftSet }

    /// The newest lift that was a record when it was logged, and still is.
    public var latestRecord: LatestRecord? {
        var before: [Int: Bests] = [:], last: LatestRecord?
        for entry in entries.sorted(by: { ($0.performedOn, $0.createdAt) < ($1.performedOn, $1.createdAt) }) {
            let id = entry.exercise.id
            if case .weight(let set, _) = before[id]?.record(in: entry.sets), bests[id]?.best(atLeast: set.reps)?.weightKg == set.weightKg {
                last = LatestRecord(entry: entry, set: set)
            }
            before[id, default: Bests()].add(entry.sets, on: entry.performedOn)
        }
        return last
    }

    /// Best real snatch and clean & jerk. The total needs both (klift ADR 0022).
    public var olympic: [(exercise: Exercise, best: RepMax?)] {
        ["Snatch", "Clean & jerk"].compactMap { name in
            exercises.first { $0.name == name && !$0.custom }.map { ($0, bests[$0.id]?.best(atLeast: 1)) }
        }
    }

    /// The top working weight of each day this lift was done, oldest first.
    public func topWeights(_ exercise: Int) -> [Double] {
        var tops: [String: Double] = [:]
        for entry in entries where entry.exercise.id == exercise && entry.topWeight > 0 {
            tops[entry.performedOn] = max(tops[entry.performedOn] ?? 0, entry.topWeight)
        }
        return tops.sorted { $0.key < $1.key }.map(\.value)
    }

    /// The other lifts with a best, most used first.
    public var otherLifts: [Exercise] {
        let shown = Set(olympic.filter { $0.best != nil }.map(\.exercise.id))
        let uses = Dictionary(entries.map { ($0.exercise.id, 1) }, uniquingKeysWith: +)
        return exercises.filter { bests[$0.id] != nil && !shown.contains($0.id) }
            .sorted { (-(uses[$0.id] ?? 0), $0.name) < (-(uses[$1.id] ?? 0), $1.name) }
    }

    /// The best result per scale of a named WOD, best scale first.
    public func bestResults(of wod: Int) -> [WodResult] {
        let results = results.filter { $0.wodId == wod }
        return ["rx_plus", "rx", "scaled"].compactMap { scale in
            results.filter { $0.scale == scale }.reduce(nil) { best, next in best.map { next.isBetter(than: $0) ? next : $0 } ?? next }
        }
    }
}

extension Entry {
    /// The heaviest working set. 0 without weight.
    public var topWeight: Double { sets.filter { !$0.isWarmup }.map(\.weightKg).max() ?? 0 }
}

extension WodResult {
    /// The same order as `app/scoring.py`: smaller is better. A capped time comes after every finished one.
    private var rank: [Double] {
        switch scoreType {
        case "time": capped ? [1, -Double(reps ?? 0)] : [0, Double(timeS ?? 0)]
        case "rounds_reps": [-Double(rounds ?? 0), -Double(reps ?? 0)]
        case "reps": [-Double(reps ?? 0)]
        case "load": [-(loadKg ?? 0)]
        default: [-(amount ?? 0)]
        }
    }

    public func isBetter(than other: WodResult) -> Bool { rank.lexicographicallyPrecedes(other.rank) }
}
