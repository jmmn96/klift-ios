import Foundation

/// A workout in Apple Health that is not a run (klift ADR 0070). It comes into the log as an activity.
public struct HealthWorkout: Equatable, Sendable {
    public let id: UUID
    public let start: Date
    public let seconds: Double
    public let kind: ActivityKind
    /// The plain name of something else. Empty for a kind Klift knows.
    public let title: String

    public init(id: UUID, start: Date, seconds: Double, kind: ActivityKind, title: String = "") {
        (self.id, self.start, self.seconds, self.kind, self.title) = (id, start, seconds, kind, kind == .other ? title : "")
    }

    private var end: Date { start.addingTimeInterval(seconds) }

    fileprivate func overlaps(_ from: Date, _ to: Date) -> Bool { start < to && from < end }

    /// What may be in Klift already, as a session with lifts or a WOD.
    fileprivate var isLifting: Bool { ["Strength training", "HIIT", "Cross training", "Core training"].contains(title) } // data

    /// The activity has the workout's id, so sending it again stores it once.
    var body: ActivityDraft.Body {
        ActivityDraft.Body(performedOn: calendarDay(start), kind: kind, title: title, durationS: Int(seconds.rounded()), rpe: nil, notes: "From Apple Health") // data
    }
}

extension Log {
    /// The workouts of Apple Health that are not in the log yet, oldest first. Left out: shorter than 5 minutes, ones deleted in Klift
    /// before (`ignored`), the same time recorded twice, a kind you typed in for that day, and strength work that is a session in Klift.
    public func missing(_ found: [HealthWorkout], ignored: Set<String>, now: Date) -> [HealthWorkout] {
        let known = Set(activities.map(\.id.uuidString)).union(ignored)
        // an activity that didn't come from here: two bike rides of one day must both come in
        let health = Set(found.map(\.id)), typed = activities.filter { !health.contains($0.id) }
        var taken: [(Date, Date)] = [], new: [HealthWorkout] = []
        for workout in found.sorted(by: { $0.start < $1.start }) {
            guard (300...259_200).contains(workout.seconds), !taken.contains(where: { workout.overlaps($0.0, $0.1) }) else { continue }
            // also one that stays out: a second watch must not bring it in
            taken.append((workout.start, workout.start.addingTimeInterval(workout.seconds)))
            let day = calendarDay(workout.start)
            if known.contains(workout.id.uuidString) { continue }
            if typed.contains(where: { $0.performedOn == day && $0.kind == workout.kind && (workout.kind != .other || Self.normal($0.title) == Self.normal(workout.title)) }) { continue }
            if workout.isLifting, hasSession(at: workout, now: now) { continue }
            new.append(workout)
        }
        return new
    }

    /// A session without times is compared by its day.
    private func hasSession(at workout: HealthWorkout, now: Date) -> Bool {
        sessions.contains { session in
            if let start = session.startedAt, session.isOpen(at: now) { return workout.overlaps(start, now) }
            guard !entries(in: session.id).isEmpty || !results(in: session.id).isEmpty else { return false }
            if let start = session.startedAt, let end = session.endedAt { return workout.overlaps(start, end) }
            return session.performedOn == calendarDay(workout.start)
        }
    }
}

/// What Settings says after reading Apple Health. Nil = that wasn't read.
public func healthNote(runs: (found: Int, added: Int)?, workouts: (found: Int, added: Int)?) -> String {
    var added: [String] = []
    if let runs, runs.added > 0 { added.append(counted(runs.added, .run)) }
    if let workouts, workouts.added > 0 { added.append(workouts.added == 1 ? tr("1 workout") : tr("\(workouts.added) workouts")) }
    if !added.isEmpty { return tr("\(listed(added)) added.") }
    let none = [runs, workouts].allSatisfy { ($0?.found ?? 0) == 0 }
    if runs != nil, workouts != nil {
        return none ? tr("No runs or workouts found. Check that Klift may read workouts in the Health app, and that your watch's app writes them there.")
            : tr("All your runs and workouts are in Klift.")
    }
    if runs != nil {
        return none ? tr("No runs found. Check that Klift may read workouts in the Health app, and that your watch's app writes them there.")
            : tr("All your runs are in Klift.")
    }
    return none ? tr("No workouts found. Check that Klift may read workouts in the Health app, and that your watch's app writes them there.")
        : tr("All your workouts are in Klift.")
}

extension API {
    public func add(_ workout: HealthWorkout) async throws -> Activity { try await put("activities/\(workout.id.uuidString.lowercased())", workout.body) }
}
