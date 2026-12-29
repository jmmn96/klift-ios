import Foundation

/// What one person chose about Apple Health on this iPhone. The only thing that is kept at a sign-out, for when the same person signs in again
/// (klift ADR 0066). It has no runs and no sleep in it, only the ids of the runs that must not come back.
public struct HealthChoice: Codable, Equatable, Sendable {
    public let user: String
    public let runs, sleep: Bool
    /// False when Today still has to ask.
    public let isAnswered: Bool
    public let deletedRuns: [String]

    public init(user: String, runs: Bool, sleep: Bool, isAnswered: Bool, deletedRuns: [String]) {
        (self.user, self.runs, self.sleep, self.isAnswered, self.deletedRuns) = (user, runs, sleep, isAnswered, deletedRuns)
    }

    /// Nil for anyone else, and for someone we don't know.
    public func `for`(_ user: String?) -> HealthChoice? { self.user == user ? self : nil }
}
