import Foundation

/// An open session that went quiet (klift ADR 0042): Klift asks if it is over.
public struct Forgotten: Equatable, Sendable {
    /// After this long without a new lift or WOD.
    public static let after: TimeInterval = 3 * 3600

    /// The last lift or WOD before it went quiet: when the session probably ended. Nil when nothing was logged before that.
    public let lastLogged: Date?
}

extension Log {
    /// Nil while the session is going on, or isn't open. A lift saved after the quiet hours doesn't count as going on: it may be
    /// yesterday's, still in the editor. Only `wentOn` does, when you said that you are still training.
    /// `touched`: when a set was last ticked or typed in on this phone. It counts like something logged.
    public func forgotten(_ session: TrainingSession, now: Date, wentOn: Date? = nil, touched: Date? = nil) -> Forgotten? {
        guard session.isOpen(at: now), let started = session.startedAt else { return nil }
        let logged = (entries(in: session.id).map(\.createdAt) + results(in: session.id).map(\.createdAt) + [touched].compactMap(\.self)).filter { $0 > started }.sorted()
        var last = max(started, wentOn ?? started)
        for time in logged where time > last {
            if time.timeIntervalSince(last) >= Forgotten.after { break }
            last = time
        }
        return now.timeIntervalSince(last) >= Forgotten.after ? Forgotten(lastLogged: logged.last { $0 <= last }) : nil
    }
}
