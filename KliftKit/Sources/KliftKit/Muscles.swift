import Foundation

/// The keys of `app/muscles.py` in klift. New ones may be added there; an unknown key is skipped here.
public enum Muscle: String, CaseIterable, Identifiable, Sendable {
    case chest, frontDelts = "front_delts", sideDelts = "side_delts", rearDelts = "rear_delts", traps, lats
    case upperBack = "upper_back", lowerBack = "lower_back", biceps, triceps, forearms, abs, obliques, glutes
    case quads, hamstrings, adductors, calves

    public var id: String { rawValue }
    public var name: String {
        let words = rawValue.replacingOccurrences(of: "_", with: " ")
        return words.prefix(1).uppercased() + words.dropFirst()
    }

    public static func names(_ keys: [String]) -> String { keys.compactMap { Muscle(rawValue: $0)?.name }.joined(separator: ", ") }
}

/// Working sets per muscle (klift ADR 0014): a primary muscle counts 1, a secondary ½, a set on one side ½.
/// Warm-ups and WODs don't count.
public struct MuscleWork: Sendable {
    public struct Source: Identifiable, Sendable {
        public let name: String
        public internal(set) var sets: Double
        public let isPrimary: Bool
        public var id: String { name }
    }

    /// Working sets a week that count as full red.
    public static let weeklyTarget = 15.0

    public let days: Int
    public private(set) var sets: [Muscle: Double] = [:]
    public private(set) var sources: [Muscle: [Source]] = [:] // most sets first
    /// Lifts done in this period that have no muscles set.
    public private(set) var unmapped: [String] = []

    /// The sets that are full red. For one session: the most any muscle got, and at least 3.
    public var target: Double { fullAt ?? Self.weeklyTarget * Double(days) / 7 }
    private var fullAt: Double?

    public init(_ log: Log, days: Int, until now: Date) {
        self.init(log, from: calendarDay(now, addingDays: 1 - days), to: calendarDay(now), days: days)
    }

    init(_ log: Log, from: String, to: String, days: Int) {
        self.init(log, log.entries.filter { (from...to).contains($0.performedOn) }, days: days)
    }

    /// The work of one session alone.
    public init(_ log: Log, session: UUID) {
        self.init(log, log.entries(in: session), days: 1)
        fullAt = max(3, sets.values.max() ?? 0)
    }

    private init(_ log: Log, _ entries: [Entry], days: Int) {
        self.days = days
        let known = Dictionary(log.exercises.map { ($0.id, $0) }) { first, _ in first }
        for entry in entries {
            let exercise = known[entry.exercise.id] ?? entry.exercise
            let count = entry.sets.reduce(0.0) { $0 + ($1.isWarmup ? 0 : $1.side == nil ? 1 : 0.5) }
            guard count > 0 else { continue }
            if exercise.primaryMuscles.isEmpty, exercise.secondaryMuscles.isEmpty {
                if !unmapped.contains(exercise.name) { unmapped.append(exercise.name) }
                continue
            }
            for (keys, weight) in [(exercise.primaryMuscles, 1.0), (exercise.secondaryMuscles, 0.5)] {
                for muscle in keys.compactMap(Muscle.init) {
                    sets[muscle, default: 0] += count * weight
                    if let i = sources[muscle]?.firstIndex(where: { $0.name == exercise.name }) {
                        sources[muscle]![i].sets += count * weight
                    } else {
                        sources[muscle, default: []].append(Source(name: exercise.name, sets: count * weight, isPrimary: weight == 1))
                    }
                }
            }
        }
        sources = sources.mapValues { $0.sorted { $0.sets > $1.sets } }
    }
}
