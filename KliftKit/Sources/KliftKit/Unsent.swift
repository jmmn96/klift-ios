import Foundation

/// A session finished or deleted on this phone that the server doesn't have yet (klift ADR 0042). Sending one twice does no harm.
public struct Unsent: Codable, Equatable, Identifiable, Sendable {
    public enum Change: Codable, Equatable, Sendable {
        case finish(Date)
        /// The lifts and WODs that were in it here. Nil when the phone doesn't have them all: it has the last 2,000 of each.
        case delete(logged: Set<UUID>?)
    }

    public enum Answer: Sendable {
        case finished(TrainingSession)
        /// It is not there any more.
        case gone
        /// Another device logged something in it that this phone didn't show: it is not deleted.
        case kept
    }

    public let id: UUID // of the session
    public let name: String
    public let change: Change

    public init(finishing session: TrainingSession, at end: Date) { (id, name, change) = (session.id, session.name, .finish(end)) }

    public init(deleting session: TrainingSession, in log: Log) {
        func isCut(_ days: [String]) -> Bool { days.count >= 2000 && session.performedOn <= days.min()! }
        let isKnown = !isCut(log.entries.map(\.performedOn)) && !isCut(log.results.map(\.performedOn))
        (id, name) = (session.id, session.name)
        change = .delete(logged: isKnown ? Set(log.entries(in: session.id).map(\.id) + log.results(in: session.id).map(\.id)) : nil)
    }

    public var isDelete: Bool { if case .delete = change { true } else { false } }
}

extension Log {
    /// The log as it will be once these have arrived.
    public func with(_ unsent: [Unsent]) -> Log {
        var log = self
        for item in unsent {
            switch item.change {
            case .finish(let end): if let session = log.session(item.id), session.endedAt == nil { log.put(session.ended(at: end)) }
            case .delete: log.removeSession(item.id)
            }
        }
        return log
    }
}

extension TrainingSession {
    /// Never before its start: the web may run on a clock a little ahead.
    func ended(at end: Date) -> TrainingSession {
        TrainingSession(id: id, performedOn: performedOn, title: title, notes: notes, startedAt: startedAt, endedAt: max(end, startedAt ?? end), createdAt: createdAt)
    }
}

extension API {
    /// Looks at the session first. What another device changed in it stays, and an end it already has.
    public func send(_ item: Unsent) async throws -> Unsent.Answer {
        do {
            let (session, logged) = try await session(item.id)
            switch item.change {
            case .finish(let end): return .finished(session.endedAt == nil ? try await finish(session, at: end) : session)
            case .delete(let known):
                if let known, !logged.isSubset(of: known) { return .kept }
                try await deleteSession(item.id)
                return .gone
            }
        } catch KliftError.server(404) { return .gone }
    }
}
