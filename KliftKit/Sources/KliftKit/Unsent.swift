import Foundation

/// What was done on this phone that the server doesn't have yet: a session finished or deleted (klift ADR 0042), and lifts (klift ADR 0069).
/// Sending one twice does no harm.
public struct Unsent: Codable, Equatable, Identifiable, Sendable {
    public enum Change: Codable, Equatable, Sendable {
        case finish(Date)
        /// The lifts and WODs that were in it here. Nil when the phone doesn't have them all: it has the last 2,000 of each.
        case delete(logged: Set<UUID>?)
        /// A lift, new or changed. `savedAt` is its place in the session.
        case lift(LiftDraft, savedAt: Date)
        case removeLift(entry: UUID)
        /// A new lift that was removed after a try to send it: it may have arrived, under an id the phone doesn't know.
        case dropLift(LiftDraft)
    }

    public enum Answer: Sendable {
        case finished(TrainingSession)
        /// It is not there any more.
        case gone
        /// Another device logged something in it that this phone didn't show: it is not deleted.
        case kept
        case lift(Entry)
        /// Nil when it never arrived.
        case removed(UUID?)
    }

    public let id: UUID // of the session, the lift (`LiftDraft.liftId`), or for `removeLift` the entry
    public let name: String
    public internal(set) var change: Change

    public init(finishing session: TrainingSession, at end: Date) { (id, name, change) = (session.id, session.name, .finish(end)) }

    public init(deleting session: TrainingSession, in log: Log) {
        func isCut(_ days: [String]) -> Bool { days.count >= 2000 && session.performedOn <= days.min()! }
        let isKnown = !isCut(log.entries.map(\.performedOn)) && !isCut(log.results.map(\.performedOn))
        (id, name) = (session.id, session.name)
        change = .delete(logged: isKnown ? Set(log.entries(in: session.id).map(\.id) + log.results(in: session.id).map(\.id)) : nil)
    }

    init(_ id: UUID, _ name: String, _ change: Change) { (self.id, self.name, self.change) = (id, name, change) }

    public var isDelete: Bool { if case .delete = change { true } else { false } }
    /// About a session itself, not one of its lifts.
    public var isSession: Bool {
        switch change { case .finish, .delete: true; case .lift, .removeLift, .dropLift: false }
    }
    /// The lift that waits to be saved.
    public var draft: LiftDraft? { if case .lift(let draft, _) = change { draft } else { nil } }
    /// Without the mark of a try.
    fileprivate var content: Change {
        guard case .lift(var draft, let savedAt) = change else { return change }
        draft.before = nil
        return .lift(draft, savedAt: savedAt)
    }

    /// What became of a lift that was sent.
    public enum Arrival: Equatable, Sendable {
        /// The server has what the phone has.
        case saved
        /// It was changed meanwhile: that goes next.
        case changed
        /// It was removed meanwhile: that goes next.
        case removed
    }
}

extension [Unsent] {
    /// Puts a lift in the queue, in the place of an older change of it. That one may have been tried: its mark goes along.
    public mutating func queue(_ draft: LiftDraft, savedAt: Date) {
        var draft = draft
        let id = draft.liftId ?? draft.entryId ?? UUID(), name = draft.exercise?.name ?? "Lift"
        draft.liftId = id
        guard let i = firstIndex(where: { $0.id == id }), case .lift(let old, let first) = self[i].change else {
            return append(Unsent(id, name, .lift(draft, savedAt: savedAt)))
        }
        if draft.entryId == nil {
            if old.entryId != nil { (draft.entryId, draft.original) = (old.entryId, old.original) }
            if draft.before == nil { draft.before = old.before }
        }
        self[i] = Unsent(id, name, .lift(draft, savedAt: first))
    }

    /// Takes a lift out. When the server has it, or may have it, that is taken away there too.
    public mutating func remove(_ draft: LiftDraft, isSending: Bool) {
        let id = draft.liftId ?? draft.entryId
        let index = firstIndex { $0.id == id && $0.draft != nil }
        let queued = index.map { self[$0] }, name = queued?.name ?? draft.exercise?.name ?? "Lift"
        let entry = draft.entryId ?? queued?.draft?.entryId
        removeAll { $0.draft != nil && ($0.id == id || entry != nil && $0.draft?.entryId == entry) }
        if let entry {
            if !contains(where: { $0.change == .removeLift(entry: entry) }) { append(Unsent(entry, name, .removeLift(entry: entry))) }
        } else if let id {
            var tried = queued?.draft ?? draft
            tried.before = tried.before ?? draft.before
            if tried.before != nil || isSending { insert(Unsent(id, name, .dropLift(tried)), at: Swift.min(index ?? count, count)) }
        }
    }

    /// The mark of a try, or that it is taken away again (`API.save`).
    public mutating func mark(_ sent: LiftDraft) {
        for i in indices where self[i].id == sent.liftId {
            switch self[i].change {
            case .lift(var draft, let savedAt):
                draft.before = sent.before
                self[i].change = .lift(draft, savedAt: savedAt)
            case .dropLift(var draft):
                draft.before = sent.before
                self[i].change = .dropLift(draft)
            default: break
            }
        }
    }

    /// The server has this lift, as `entry`. What was done to it while it was on its way is sent after.
    public mutating func arrived(_ sent: Unsent, as entry: Entry) -> Unsent.Arrival {
        if let i = firstIndex(where: { $0.id == sent.id && !$0.isSession }) {
            switch self[i].change {
            case .dropLift:
                self[i] = Unsent(entry.id, self[i].name, .removeLift(entry: entry.id))
                return .removed
            case .lift(var draft, let savedAt) where self[i].content != sent.content:
                draft.saved(as: entry)
                if draft.needsSending {
                    self[i].change = .lift(draft, savedAt: savedAt)
                    return .changed
                }
                remove(at: i)
            default: remove(at: i)
            }
        }
        return contains { $0.change == .removeLift(entry: entry.id) } ? .removed : .saved
    }

    /// The server said no. A newer version of the lift stays, to be tried itself. False then.
    public mutating func refused(_ sent: Unsent) -> Bool {
        guard let i = firstIndex(where: { $0.id == sent.id && !$0.isSession }) else { return false }
        if self[i].content == sent.content {
            remove(at: i)
            return true
        }
        if case .lift(var draft, let savedAt) = self[i].change {
            draft.before = nil
            self[i].change = .lift(draft, savedAt: savedAt)
        }
        return false
    }
}

extension Log {
    /// The log as it will be once these have arrived.
    public func with(_ unsent: [Unsent]) -> Log {
        var log = self
        let local = Set(unsent.filter { !$0.isSession }.map(\.id))
        for item in unsent {
            switch item.change {
            case .finish(let end): if let session = log.session(item.id), session.endedAt == nil { log.put(session.ended(at: end)) }
            case .delete: log.removeSession(item.id)
            case .lift(let draft, let savedAt): log.put(draft, id: item.id, savedAt: savedAt, local: local)
            case .removeLift(let entry): log.removeEntry(entry)
            case .dropLift(let draft):
                log.removeEntry(item.id)
                if let arrived = log.landed(draft, excluding: local) { log.removeEntry(arrived.id) }
            }
        }
        return log
    }

    private mutating func put(_ draft: LiftDraft, id: UUID, savedAt: Date, local: Set<UUID>) {
        guard let exercise = draft.exercise, let sets = try? draft.setsToSave() else { return }
        if let entryId = draft.entryId {
            guard let old = entries.first(where: { $0.id == entryId }) else { return }
            put(Entry(id: entryId, sessionId: old.sessionId, performedOn: old.performedOn, exercise: exercise, notes: draft.notes.trimmed, sets: sets, createdAt: old.createdAt))
        } else if landed(draft, excluding: local) != nil {
            removeEntry(id) // it arrived, and is in the log under its own id
        } else if let session = session(draft.sessionId) {
            add(Entry(id: id, sessionId: session.id, performedOn: session.performedOn, exercise: exercise, notes: draft.notes.trimmed, sets: sets, createdAt: savedAt))
        }
    }

    /// The entry a marked new lift became, when its answer got lost. `excluding`: ids the phone made up itself.
    func landed(_ draft: LiftDraft, excluding local: Set<UUID>) -> Entry? {
        guard draft.entryId == nil, let before = draft.before, let exercise = draft.exercise else { return nil }
        return entries(in: draft.sessionId).last { $0.exercise.id == exercise.id && !before.contains($0.id) && !local.contains($0.id) }
    }
}

extension TrainingSession {
    /// Never before its start: the web may run on a clock a little ahead.
    func ended(at end: Date) -> TrainingSession {
        TrainingSession(id: id, performedOn: performedOn, title: title, notes: notes, startedAt: startedAt, endedAt: max(end, startedAt ?? end), createdAt: createdAt)
    }
}

extension API {
    /// A session is looked at first: what another device changed in it stays, and an end it already has. A lift needs the fresh `log`,
    /// and `keep` stores its mark before the first try (`save(_:in:keep:)`).
    public func send(_ item: Unsent, in log: Log? = nil, keep: @Sendable (LiftDraft) async throws -> Void = { _ in }) async throws -> Unsent.Answer {
        switch item.change {
        case .lift(let draft, _):
            guard let log else { throw KliftError.offline }
            return .lift(try await save(draft, in: log, keep: keep))
        case .removeLift(let entry):
            try await deleteEntry(entry)
            return .removed(entry)
        case .dropLift(let draft):
            guard draft.before != nil, let arrived = try await self.log().landed(draft, excluding: []) else { return .removed(nil) }
            try await deleteEntry(arrived.id)
            return .removed(arrived.id)
        case .finish, .delete: break
        }
        do {
            let (session, logged) = try await session(item.id)
            if case .finish(let end) = item.change { return .finished(session.endedAt == nil ? try await finish(session, at: end) : session) }
            if case .delete(let known?) = item.change, !logged.isSubset(of: known) { return .kept }
            try await deleteSession(item.id)
            return .gone
        } catch KliftError.server(404) { return .gone }
    }
}
