import Foundation

/// The keys of `app/muscles.py` in klift. New ones may be added there; an unknown key is skipped here.
public enum Muscle: String, CaseIterable, Identifiable, Sendable {
    case chest, frontDelts = "front_delts", sideDelts = "side_delts", rearDelts = "rear_delts", traps, lats
    case upperBack = "upper_back", lowerBack = "lower_back", biceps, triceps, forearms, abs, obliques, glutes
    case quads, hamstrings, adductors, calves

    public var id: String { rawValue }
    public var name: String { Language.current == .spanish ? SpanishNames.muscles[self] ?? apiName : apiName }
    /// In English, whatever the language.
    var apiName: String {
        let words = rawValue.replacingOccurrences(of: "_", with: " ")
        return words.prefix(1).uppercased() + words.dropFirst()
    }

    public static func names(_ keys: [String]) -> String { keys.compactMap { Muscle(rawValue: $0)?.name }.joined(separator: ", ") }
}

/// Working sets per muscle (klift ADR 0014): a primary muscle counts 1, a secondary ½, a set on one side ½. Warm-ups don't count.
/// A WOD counts as 3 to 6 sets (klift ADR 0048), a run as up to 4 (klift ADR 0051): `Log.sets(of:)`.
public struct MuscleWork: Sendable {
    public struct Source: Identifiable, Sendable {
        public let name: String
        public internal(set) var sets: Double
        public let isPrimary: Bool
        public let kind: Kind
        /// The lift whose page a row can open. Nil for a WOD or a run.
        public let exerciseId: Int?
        public var id: String { "\(kind) \(name)" }
    }

    public enum Kind: Sendable {
        case lift, wod, run
        /// What a list says next to its name. A lift needs nothing.
        public var label: String? { switch self { case .lift: nil; case .wod: "WOD"; case .run: tr("Run") } }
    }

    /// Working sets a week that count as full red.
    public static let weeklyTarget = 15.0

    public let days: Int
    public private(set) var sets: [Muscle: Double] = [:]
    public private(set) var sources: [Muscle: [Source]] = [:] // most sets first
    /// Lifts and WODs done in this period that have no muscles set.
    public private(set) var unmapped: [String] = []

    /// The sets that are full red. For one session: the most any muscle got, and at least 3.
    public var target: Double { fullAt ?? Self.weeklyTarget * Double(days) / 7 }
    private var fullAt: Double?

    /// The muscles that were worked, most sets first.
    public var ranked: [Muscle] {
        Muscle.allCases.filter { sets[$0] ?? 0 > 0 }.sorted { (sets[$1]!, $0.name) < (sets[$0]!, $1.name) }
    }

    public init(_ log: Log, days: Int, until now: Date) {
        self.init(log, from: calendarDay(now, addingDays: 1 - days), to: calendarDay(now), days: days)
    }

    init(_ log: Log, from: String, to: String, days: Int) {
        let range = from...to
        self.init(log.work(log.entries.filter { range.contains($0.performedOn) }, log.results.filter { range.contains($0.performedOn) },
                           log.runs.filter { range.contains($0.performedOn) }), days: days)
    }

    /// The work of one session alone. A run is never in one.
    public init(_ log: Log, session: UUID) {
        self.init(log.work(log.entries(in: session), log.results(in: session), []), days: 1)
        fullAt = max(3, sets.values.max() ?? 0)
    }

    private init(_ work: [Work], days: Int) {
        self.days = days
        for item in work {
            if item.muscles.isEmpty {
                if !unmapped.contains(item.name) { unmapped.append(item.name) }
                continue
            }
            for (keys, weight) in [(item.muscles.primaryMuscles, 1.0), (item.muscles.secondaryMuscles, 0.5)] {
                for muscle in keys.compactMap(Muscle.init) {
                    let source = Source(name: item.name, sets: item.sets * weight, isPrimary: weight == 1, kind: item.kind, exerciseId: item.exerciseId)
                    sets[muscle, default: 0] += source.sets
                    if let i = sources[muscle]?.firstIndex(where: { $0.id == source.id }) {
                        sources[muscle]![i].sets += source.sets
                    } else {
                        sources[muscle, default: []].append(source)
                    }
                }
            }
        }
        sources = sources.mapValues { $0.sorted { $0.sets > $1.sets } }
    }
}

/// One lift, WOD or run that was done, as work for the muscles.
struct Work {
    let name: String
    let day: String
    let sets: Double
    let muscles: WorkedMuscles
    let kind: MuscleWork.Kind
    var exerciseId: Int?
}

extension Log {
    /// The same as "Run" in `app/wod_muscles.py` in klift.
    private static let runMuscles = WorkedMuscles(primary: ["quads", "calves"], secondary: ["glutes", "hamstrings"])

    /// 3, or 4 for a hard one (RPE 8.5 or more). Above that it follows the time, 3 for every 30 minutes, up to 6. The time is the one it
    /// took, else the time cap of the named WOD. Not known: no more than the 3 or 4.
    public func sets(of result: WodResult) -> Double {
        let seconds = result.scoreType == "time" && !result.capped ? result.timeS : result.wodId.flatMap(wod)?.timeCapS
        return min(6, max((result.rpe ?? 0) >= 8.5 ? 4 : 3, Double(seconds ?? 0) / 600))
    }

    /// By its time: 1 for every 30 minutes, up to 3. A hard one (tempo, intervals, a race, or RPE 8.5 or more) 2, up to 4.
    public func sets(of run: Run) -> Double {
        let isHard = [.tempo, .intervals, .race].contains(run.kind) || (run.rpe ?? 0) >= 8.5
        return isHard ? min(4, Double(run.durationS) / 900) : min(3, Double(run.durationS) / 1800)
    }

    func work(_ entries: [Entry], _ results: [WodResult], _ runs: [Run]) -> [Work] {
        let known = Dictionary(exercises.map { ($0.id, $0) }) { first, _ in first }
        return entries.compactMap { entry in
            let exercise = known[entry.exercise.id] ?? entry.exercise
            let count = entry.sets.reduce(0.0) { $0 + ($1.isWarmup ? 0 : $1.side == nil ? 1 : 0.5) }
            return count > 0 ? Work(name: exercise.shownName, day: entry.performedOn, sets: count, muscles: exercise.muscles, kind: .lift, exerciseId: exercise.id) : nil
        } + results.map { Work(name: $0.title, day: $0.performedOn, sets: sets(of: $0), muscles: muscles(of: $0), kind: .wod) }
            + runs.map { Work(name: $0.name, day: $0.performedOn, sets: sets(of: $0), muscles: Self.runMuscles, kind: .run) }
    }
}
