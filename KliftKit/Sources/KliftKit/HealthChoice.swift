import Foundation

/// What one person chose about Apple Health on this iPhone. The only thing that is kept at a sign-out, for when the same person signs in again
/// (klift ADR 0066). It has no runs and no sleep in it, only the ids of the runs and workouts that must not come back.
public struct HealthChoice: Codable, Equatable, Sendable {
    public let user: String
    public let runs, sleep: Bool
    /// False when Today still has to ask.
    public let isAnswered: Bool
    /// The ids of runs and other workouts that must not come back.
    public let deletedRuns: [String]
    /// Other workouts (klift ADR 0070). Nil = never asked, also in a file from before there was the question.
    public let workouts: Bool?
    /// The routes of new runs (klift ADR 0078). Nil = off, also in a file from before there were routes.
    public let routes: Bool?

    public init(user: String, runs: Bool, sleep: Bool, isAnswered: Bool, deletedRuns: [String], workouts: Bool? = nil, routes: Bool? = nil) {
        (self.user, self.runs, self.sleep, self.isAnswered, self.deletedRuns, self.workouts) = (user, runs, sleep, isAnswered, deletedRuns, workouts)
        self.routes = routes
    }

    /// Nil for anyone else, and for someone we don't know.
    public func `for`(_ user: String?) -> HealthChoice? { self.user == user ? self : nil }
}
