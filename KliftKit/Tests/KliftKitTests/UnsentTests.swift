import Foundation
import Testing
@testable import KliftKit

/// Finishing on the phone first, and the question for a forgotten session (klift ADR 0042). `today` started on 25 December at 11:00 UTC.
private let id = UUID(uuidString: today)!
private func at(_ hour: Double) -> Date { noon.addingTimeInterval((hour - 12) * 3600) }

/// A lift saved at that hour. After 24 it is the next day; the server gives it the session's date all the same.
private func lift(_ n: Int, _ hour: Int, _ minute: Int = 0) -> String {
    let time = String(format: "2026-12-%02dT%02d:%02d:00Z", 25 + hour / 24, hour % 24, minute)
    return entry(n, in: today, on: "2026-12-25", squat, [set(100, 5)]).replacingOccurrences(of: "2026-12-25T10:0\(n):00.123456Z", with: time)
}

@Suite struct ForgottenTests {
    private func asked(_ lifts: [String], _ hour: Double, wentOn: Double? = nil, results: [String] = []) throws -> Forgotten? {
        let log = try log(lifts, results: results)
        return log.forgotten(log.session(id)!, now: at(hour), wentOn: wentOn.map(at))
    }

    @Test func threeQuietHoursAreTheLimit() throws {
        #expect(try asked([lift(2, 12)], 14.99) == nil)
        #expect(try asked([lift(2, 12)], 15) == Forgotten(lastLogged: at(12)))
        #expect(try asked([lift(2, 12), lift(3, 14)], 16.9) == nil) // from the last lift, not from the start
        #expect(try asked([lift(2, 12), lift(3, 14)], 17) == Forgotten(lastLogged: at(14)))
    }

    @Test func nothingLoggedHasNoEndToSuggest() throws {
        #expect(try asked([], 13.9) == nil)
        #expect(try asked([], 14) == Forgotten(lastLogged: nil))
    }

    @Test func aWodCountsToo() throws {
        let fran = result(2, #""time_s":272,"rounds":null,"reps":null"#).replacingOccurrences(of: monday, with: today)
            .replacingOccurrences(of: "2026-12-21T11:02:00Z", with: "2026-12-25T13:30:00Z")
        #expect(try asked([lift(2, 12)], 16, results: [fran]) == nil)
        #expect(try asked([lift(2, 12)], 17, results: [fran]) == Forgotten(lastLogged: at(13.5)))
    }

    @Test func aLiftSavedTheNextDayDoesNotAddTheNight() throws {
        #expect(try asked([lift(2, 12), lift(3, 31)], 31.1) == Forgotten(lastLogged: at(12)))
        #expect(try asked([lift(3, 31)], 31.1) == Forgotten(lastLogged: nil))
    }

    @Test func goingOnStopsTheQuestionForThreeHours() throws {
        #expect(try asked([lift(2, 12)], 16, wentOn: 15.5) == nil)
        #expect(try asked([lift(2, 12), lift(3, 17)], 19.9, wentOn: 15.5) == nil)
        #expect(try asked([lift(2, 12), lift(3, 17)], 20, wentOn: 15.5) == Forgotten(lastLogged: at(17)))
        #expect(try asked([lift(2, 12)], 18.5, wentOn: 15.5) == Forgotten(lastLogged: at(12))) // nothing came after all
    }

    @Test func onlyAnOpenSessionIsAskedAbout() throws {
        #expect(try asked([lift(2, 12)], 35.1) == nil) // after a day it is not open any more
        let log = try log([lift(2, 12)]).with([Unsent(finishing: try log().session(id)!, at: at(12))])
        #expect(log.forgotten(log.session(id)!, now: at(20)) == nil)
    }

    @Test func theFirstCardAsks() throws {
        let log = try log([lift(2, 12)]), due = DueMuscles(log, now: at(16))
        guard case .forgotten(let session, let forgotten) = log.firstCard(due, now: at(16)) else { Issue.record("no question"); return }
        #expect(session.id == id && forgotten.lastLogged == at(12))
        guard case .open = log.firstCard(due, now: at(16), wentOn: [id: at(15.5)]) else { Issue.record("asked again"); return }
    }
}

@Suite struct UnsentTests {
    private let tests = SaveTests()
    private let open = session(today, "2026-12-25", started: "\"2026-12-25T11:00:00Z\"", title: "Pull")
    private let done = session(today, "2026-12-25", started: "\"2026-12-25T11:00:00Z\"", ended: "\"2026-12-25T12:30:00Z\"", title: "Pull")

    /// The server's answer for one session: its own fields, then what is in it.
    private func detail(_ session: String, _ entries: [String] = []) -> String { session.dropLast() + #","entries":[\#(entries.joined(separator: ","))],"results":[]}"# }
    private func lifts() throws -> Log { try log([mondaySquat, lift(2, 12)]) }

    @Test func theLogLooksAsIfItHadArrived() throws {
        let log = try lifts(), session = log.session(id)!
        let finished = log.with([Unsent(finishing: session, at: at(12.5))])
        #expect(finished.session(id)?.minutes == 90 && finished.entries.count == 2 && !finished.session(id)!.isOpen(at: at(13)))
        #expect(finished.with([Unsent(finishing: session, at: at(20))]).session(id)?.minutes == 90) // an end it already has stays
        #expect(log.with([Unsent(finishing: session, at: at(9))]).session(id)?.minutes == 0) // never before its start
        let deleted = log.with([Unsent(deleting: session, in: log)])
        #expect(deleted.session(id) == nil && deleted.entries.map(\.id) == log.entries(in: UUID(uuidString: monday)!).map(\.id))
        #expect(deleted.with([Unsent(finishing: session, at: at(12))]) == deleted) // of another account, or gone
    }

    @Test func itSurvivesClosingTheApp() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString), log = try lifts(), session = log.session(id)!
        defer { try? FileManager.default.removeItem(at: folder) }
        let items = [Unsent(finishing: session, at: at(12.5)), Unsent(deleting: session, in: log)]
        try KeptFile<[Unsent]>("unsent", folder: folder).save(items)
        #expect(try KeptFile<[Unsent]>("unsent", folder: folder).load() == items)
    }

    @Test func finishingKeepsWhatAnotherDeviceChanged() async throws {
        let http = FakeHTTP([("", 503), (detail(open), 200), (done, 200)]) // the database was asleep; the title is new
        guard case .finished(let saved) = try await tests.api(http).send(Unsent(finishing: try log().session(id)!, at: at(12.5))) else { Issue.record("not finished"); return }
        #expect(saved.minutes == 90)
        #expect(await tests.calls(http) == ["GET 6f9619ff-8b86-4011-b42d-00cf4fc964f2", "GET 6f9619ff-8b86-4011-b42d-00cf4fc964f2", "PUT 6f9619ff-8b86-4011-b42d-00cf4fc964f2"])
        let sent = try #require(await http.bodies().last)
        #expect(sent.contains(#""title":"Pull""#) && sent.contains(#""ended_at":"2026-12-25T12:30:00.000Z""#))
    }

    @Test func finishingTwiceSendsItOnce() async throws {
        let http = FakeHTTP([(detail(done), 200)]) // the first try arrived, its answer did not
        guard case .finished(let saved) = try await tests.api(http).send(Unsent(finishing: try log().session(id)!, at: at(14))) else { Issue.record("not finished"); return }
        #expect(saved.minutes == 90)
        #expect(await tests.calls(http).count == 1)
    }

    @Test func aLostAnswerIsNotTakenAsSaved() async throws {
        let item = Unsent(finishing: try log().session(id)!, at: noon)
        await #expect(throws: KliftError.notConfirmed) { try await tests.api(FakeHTTP([(detail(open), 200), ("", 504)])).send(item) }
        await #expect(throws: KliftError.offline) { try await tests.api(FakeHTTP([])).send(item) }
    }

    @Test func deletesWhatThePhoneKnew() async throws {
        let log = try lifts(), item = Unsent(deleting: log.session(id)!, in: log)
        let http = FakeHTTP([(detail(open, [lift(2, 12)]), 200), ("", 204)])
        guard case .gone = try await tests.api(http).send(item) else { Issue.record("not deleted"); return }
        #expect(await http.asked.map(\.httpMethod) == ["GET", "DELETE"])
        guard case .gone = try await tests.api(FakeHTTP([("", 404)])).send(item) else { Issue.record("deleted before"); return }
    }

    @Test func neverDeletesALiftThePhoneDidNotShow() async throws {
        let log = try lifts(), http = FakeHTTP([(detail(open, [lift(2, 12), lift(3, 13)]), 200)])
        guard case .kept = try await tests.api(http).send(Unsent(deleting: log.session(id)!, in: log)) else { Issue.record("deleted"); return }
        #expect(await http.asked.map(\.httpMethod) == ["GET"])
    }

    /// The phone has the last 2,000 lifts. An older session can still be deleted, though the phone can't name its lifts.
    @Test func aSessionOlderThanTheLogOnThePhone() throws {
        let many = try log((0..<2000).map { n in
            entry(1, in: today, on: "2026-12-25", squat, [set(100, 5)]).replacingOccurrences(of: "00000000-0000-0000-0000-000000000001", with: String(format: "00000000-0000-0000-0000-%012d", n))
        })
        #expect(Unsent(deleting: many.session(UUID(uuidString: monday)!)!, in: many).change == .delete(logged: nil))
        let few = try lifts()
        #expect(Unsent(deleting: few.session(id)!, in: few).change == .delete(logged: Set(few.entries(in: id).map(\.id))))
    }
}

/// Lifts wait on the phone for the server (klift ADR 0069).
@Suite struct UnsentLiftTests {
    private let tests = SaveTests()
    private let saved = entry(5, in: today, on: "2026-12-25", squat, [set(100, 5)])

    /// A new squat of one set, as the session sheet queues it.
    private func lift(_ weight: String = "100") throws -> LiftDraft {
        var draft = try tests.oneSet()
        draft.type(weight, in: .weight, of: draft.sets[1].id)
        draft.liftId = UUID()
        return draft
    }
    private func queued(_ draft: LiftDraft) -> [Unsent] {
        var unsent: [Unsent] = []
        unsent.queue(draft, savedAt: noon)
        return unsent
    }
    /// Sends the first of the queue, and keeps the mark the way the app does.
    private func send(_ queue: Box, _ http: FakeHTTP, _ log: Log) async throws -> Unsent.Answer {
        try await tests.api(http).send(queue.items[0], in: log) { await queue.mark($0) }
    }

    @Test func showsAtOnceAndCountsForTheBests() throws {
        let draft = try lift("120"), log = try log(), shown = log.with(queued(draft))
        let entry = try #require(shown.entries(in: UUID(uuidString: today)!).first)
        #expect(entry.id == draft.liftId && entry.performedOn == "2026-12-25" && entry.summary == "120×5" && entry.createdAt == noon)
        #expect(shown.bests[1]?.best(atLeast: 5)?.weightKg == 120)
        #expect(shown.with(queued(draft)) == shown) // applying it again changes nothing
    }

    @Test func theServersIdTakesItsPlace() async throws {
        let draft = try lift(), queue = Box(queued(draft))
        let item = await queue.items[0]
        guard case .lift(let entry) = try await send(queue, FakeHTTP([("{}", 200), (saved, 201)]), try log().with(await queue.items)) else { Issue.record("not saved"); return }
        #expect(await queue.items[0].draft?.before != nil) // marked before the POST
        #expect(await queue.arrived(item, as: entry) == .saved)
        #expect(await queue.items.isEmpty)
    }

    @Test func aLostAnswerMakesNoSecondLift() async throws {
        let queue = Box(queued(try lift())), log = try log()
        await #expect(throws: KliftError.notConfirmed) { try await send(queue, FakeHTTP([("{}", 200), ("", 504)]), log) }
        // The log has it now: it shows once, also before the next try
        let fresh = try KliftKitTests.log([mondaySquat, saved]), shown = fresh.with(await queue.items)
        #expect(shown.entries(in: UUID(uuidString: today)!).count == 1)
        #expect(shown.with(await queue.items) == shown)
        let http = FakeHTTP([(logJSON([mondaySquat, saved]), 200)])
        guard case .lift(let entry) = try await send(queue, http, shown) else { Issue.record("not saved"); return }
        #expect(entry.id.uuidString.hasSuffix("5"))
        #expect(await tests.calls(http) == ["GET bootstrap"]) // found: no second POST
    }

    @Test func anEditWhileItIsOnItsWayFollowsAsAChange() async throws {
        let draft = try lift(), queue = Box(queued(draft))
        let sent = await queue.items[0]
        guard case .lift(let entry) = try await send(queue, FakeHTTP([("{}", 200), (saved, 201)]), try log()) else { Issue.record("not saved"); return }
        var changed = draft
        changed.type("105", in: .weight, of: changed.sets[1].id)
        await queue.queue(changed)
        let marked = await queue.items
        #expect(marked.count == 1 && marked[0].draft?.before != nil) // it took the mark along
        #expect(await queue.arrived(sent, as: entry) == .changed)
        let next = await queue.items[0].draft
        #expect(next?.entryId == entry.id && next?.before == nil)
        let http = FakeHTTP([("{}", 200), (saved, 200)])
        _ = try await send(queue, http, try log([mondaySquat, saved]))
        #expect(await http.asked.map(\.httpMethod) == ["GET", "PUT"])
    }

    @Test func removingOneOnItsWayTakesItAwayOnTheServer() async throws {
        let draft = try lift(), queue = Box(queued(draft))
        let sent = await queue.items[0]
        guard case .lift(let entry) = try await send(queue, FakeHTTP([("{}", 200), (saved, 201)]), try log()) else { Issue.record("not saved"); return }
        await queue.remove(draft, isSending: true)
        #expect(await queue.arrived(sent, as: entry) == .removed)
        #expect(await queue.items.map(\.change) == [.removeLift(entry: entry.id)])
        let http = FakeHTTP([("{}", 200), ("", 204)])
        guard case .removed(let gone) = try await send(queue, http, try log()) else { Issue.record("still there"); return }
        #expect(gone == entry.id)
        #expect(await http.asked.map(\.httpMethod) == ["GET", "DELETE"])
    }

    @Test func removingOneWithALostAnswerLooksForIt() async throws {
        let draft = try lift(), queue = Box(queued(draft))
        await #expect(throws: KliftError.notConfirmed) { try await send(queue, FakeHTTP([("{}", 200), ("", 504)]), try log()) }
        await queue.remove(draft, isSending: false)
        let shown = try log([mondaySquat, saved]).with(await queue.items)
        #expect(shown.entries(in: UUID(uuidString: today)!).isEmpty)
        let http = FakeHTTP([(logJSON([mondaySquat, saved]), 200), ("", 204)])
        _ = try await send(queue, http, try log())
        #expect(await http.asked.map(\.httpMethod) == ["GET", "DELETE"])
    }

    @Test func removingOneThatNeverLeftSendsNothing() throws {
        let draft = try lift()
        var unsent = queued(draft)
        unsent.remove(draft, isSending: false)
        #expect(unsent.isEmpty)
    }

    @Test func offlineThenAllArriveInOrderWithTheFinishLast() async throws {
        let first = try lift("100"), second = try lift("105"), open = try log([])
        var unsent = queued(first)
        unsent.queue(second, savedAt: noon.addingTimeInterval(60))
        unsent.append(Unsent(finishing: open.session(UUID(uuidString: today)!)!, at: at(13)))
        var again = first
        again.type("101", in: .weight, of: again.sets[1].id)
        unsent.queue(again, savedAt: noon.addingTimeInterval(120)) // it keeps its place
        #expect(unsent.map(\.id) == [first.liftId!, second.liftId!, UUID(uuidString: today)!])
        #expect(open.with(unsent).entries(in: UUID(uuidString: today)!).map(\.summary) == ["101×5", "105×5"])
        #expect(open.with(unsent).session(UUID(uuidString: today)!)?.endedAt != nil)
        let queue = Box(unsent)
        await #expect(throws: KliftError.offline) { try await send(queue, FakeHTTP([]), open) }
        #expect(await queue.items[0].draft?.before == nil) // never sent: no mark
    }

    @Test func aRefusalIsReported() async throws {
        let queue = Box(queued(try lift()))
        let sent = await queue.items[0]
        await #expect(throws: KliftError.refused("No such session")) { try await send(queue, FakeHTTP([("{}", 200), (#"{"detail":"No such session"}"#, 422)]), try log()) }
        let dropped = await queue.refused(sent), left = await queue.items
        #expect(dropped && left.isEmpty)
        // A newer version of it stays, to be tried itself
        let draft = try lift()
        var unsent = queued(draft)
        let older = unsent[0]
        var changed = draft
        changed.type("90", in: .weight, of: changed.sets[1].id)
        unsent.queue(changed, savedAt: noon)
        #expect(!unsent.refused(older) && unsent.count == 1)
    }

    @Test func keptFilesStillOpen() throws {
        let old = #"[{"id":"\#(today)","name":"Pull","change":{"finish":{"_0":799999999}}},{"id":"\#(monday)","name":"Legs","change":{"delete":{"logged":[]}}}]"#
        let items = try JSONDecoder().decode([Unsent].self, from: Data(old.utf8))
        #expect(items.map(\.isDelete) == [false, true] && items.allSatisfy(\.isSession))
        let new = queued(try lift())
        #expect(try JSONDecoder().decode([Unsent].self, from: try JSONEncoder().encode(new)) == new)
    }
}

/// The queue as the app holds it: the mark is written while the send is under way.
private actor Box {
    private(set) var items: [Unsent]
    init(_ items: [Unsent]) { self.items = items }
    func mark(_ draft: LiftDraft) { items.mark(draft) }
    func queue(_ draft: LiftDraft) { items.queue(draft, savedAt: noon) }
    func remove(_ draft: LiftDraft, isSending: Bool) { items.remove(draft, isSending: isSending) }
    func arrived(_ sent: Unsent, as entry: Entry) -> Unsent.Arrival { items.arrived(sent, as: entry) }
    func refused(_ sent: Unsent) -> Bool { items.refused(sent) }
}
