import Foundation

/// What a finished session was (klift ADR 0037). Records are real ones only (klift ADR 0005 and 0022).
public struct SessionSummary: Identifiable, Sendable {
    public let session: TrainingSession
    public let lifts: Int
    /// Working sets.
    public let sets: Int
    public let wods: Int
    /// One for each lift and each WOD, the best of this session.
    public let records: [Celebration]
    /// The work of this session alone. The muscle with the most sets is full red.
    public let work: MuscleWork
    /// Most sets first.
    public let groups: [MuscleGroup]
    /// 3 on the third day of the week you trained, Monday to Sunday.
    public let dayOfWeek: Int
    public var id: UUID { session.id }

    /// Nil when nothing is logged in the session: there is nothing to sum up.
    public init?(_ id: UUID, in log: Log) {
        guard let session = log.session(id) else { return nil }
        let entries = log.entries(in: id), results = log.results(in: id)
        guard !entries.isEmpty || !results.isEmpty else { return nil }
        self.session = session
        (lifts, wods) = (Set(entries.map(\.exercise.id)).count, results.count)
        sets = entries.reduce(0) { $0 + $1.sets.count { !$0.isWarmup } }
        records = Self.liftRecords(entries, log) + Self.wodRecords(results, log)
        work = MuscleWork(log, session: id)
        let sets = work.sets
        groups = MuscleGroup.allCases.map { group in (group, group.muscles.compactMap { sets[$0] }.max() ?? 0) }.filter { $0.1 > 0 }
            .enumerated().sorted { (-$0.element.1, $0.offset) < (-$1.element.1, $1.offset) }.map(\.element.0)
        let day = log.session(id)?.performedOn ?? "", noon = calendarDate(day) ?? .now
        dayOfWeek = TrainingWeek(log, now: noon).days.count { $0.isTrained && $0.day <= day }
    }

    private static func liftRecords(_ entries: [Entry], _ log: Log) -> [Celebration] {
        var found: [(exercise: Int, record: Celebration)] = []
        for entry in entries {
            let id = entry.exercise.id
            var before = Bests()
            for old in log.entries where old.exercise.id == id && (old.performedOn, old.createdAt) < (entry.performedOn, entry.createdAt) { before.add(old.sets, on: old.performedOn) }
            // The phone has the last 2000 lifts, `bests` counts them all: a set that an older one beats or equals is no record
            let isBest = switch before.record(in: entry.sets) {
            case .weight(let set, _): log.bests[id]?.best(atLeast: set.reps).map { $0.weightKg == set.weightKg && $0.performedOn == entry.performedOn } ?? false
            case .reps(let reps, _): log.bests[id]?.bestRepsBodyweight == reps
            case nil: false
            }
            guard isBest, let record = Celebration(entry, before: before) else { continue }
            found.removeAll { $0.exercise == id } // the same lift twice in a session: the later one beat the earlier one
            found.append((id, record))
        }
        return found.map(\.record)
    }

    private static func wodRecords(_ results: [WodResult], _ log: Log) -> [Celebration] {
        results.compactMap { result in
            let before = log.results.filter { $0.wodId == result.wodId && $0.scale == result.scale && ($0.performedOn, $0.createdAt) < (result.performedOn, result.createdAt) }
            return Celebration(result, beating: before.reduce(nil) { best, next in best.map { next.isBetter(than: $0) ? next : $0 } ?? next })
        }
    }
}
