import Foundation
import Testing
@testable import KliftKit

let monday = "6F9619FF-8B86-4011-B42D-00CF4FC964F1", today = "6F9619FF-8B86-4011-B42D-00CF4FC964F2"
let noon = Date(timeIntervalSince1970: 1_798_200_000) // 2026-12-25 12:00 UTC

func exercise(_ id: Int, _ name: String, _ equipment: String = "barbell", _ aliases: [String] = [],
              primary: [String] = [], secondary: [String] = []) -> String {
    func json(_ list: [String]) -> String { list.map { "\"\($0)\"" }.joined(separator: ",") }
    let list = json(aliases)
    return #"{"id":\#(id),"name":"\#(name)","category":"X","equipment":"\#(equipment)","unilateral":false,"aliases":[\#(list)],"primary_muscles":[\#(json(primary))],"secondary_muscles":[\#(json(secondary))],"custom":false}"#
}
func set(_ kg: Double, _ reps: Int, rpe: String = "null", warmup: Bool = false, side: String = "null") -> String {
    #"{"weight_kg":\#(kg),"reps":\#(reps),"rpe":\#(rpe),"side":\#(side),"is_warmup":\#(warmup),"position":1}"#
}
func entry(_ n: Int, in session: String, on day: String, _ exercise: String, _ sets: [String]) -> String {
    #"{"id":"00000000-0000-0000-0000-00000000000\#(n)","session_id":"\#(session)","performed_on":"\#(day)","exercise":\#(exercise),"notes":"","sets":[\#(sets.joined(separator: ","))],"created_at":"\#(day)T10:0\#(n):00.123456Z","updated_at":"\#(day)T10:00:00Z"}"#
}
func session(_ id: String, _ day: String, started: String = "null", ended: String = "null", title: String = "") -> String {
    #"{"id":"\#(id)","performed_on":"\#(day)","title":"\#(title)","notes":"","started_at":\#(started),"ended_at":\#(ended),"created_at":"\#(day)T09:00:00Z","updated_at":"\#(day)T09:00:00Z"}"#
}
let squat = exercise(1, "Back squat", "barbell", ["squat"]), pullUp = exercise(3, "Pull-up", "bodyweight")
let mondaySquat = entry(1, in: monday, on: "2026-12-21", squat, [set(60, 5, warmup: true), set(100, 5, rpe: "8.5"), set(100, 5), set(110, 3)])
let mondayBests = #"{"1":{"rep_maxes":[{"reps":3,"weight_kg":110,"performed_on":"2026-12-21","rpe":null},{"reps":5,"weight_kg":100,"performed_on":"2026-12-21","rpe":8.5}],"best_reps_bodyweight":null}}"#
let rest = #""wods":[{"id":7,"name":"Fran","category":"girl","score_type":"time","description":"21-15-9","time_cap_s":null,"custom":false}],"routines":[],"bodyweight":[],"settings":{"body_type":null,"rest_s":120,"exercise_rest":{"1":180}},"profile":null,"runs":[],"planned":[]"#
func logJSON(_ entries: [String] = [mondaySquat], results: [String] = []) -> String {
    #"{"me":{},"bests":\#(mondayBests),\#(rest),"exercises":[\#(exercise(2, "Front squat")),\#(squat),\#(pullUp)],"sessions":[\#(session(monday, "2026-12-21")),\#(session(today, "2026-12-25", started: "\"2026-12-25T11:00:00+00:00\""))],"entries":[\#(entries.joined(separator: ","))],"results":[\#(results.joined(separator: ","))]}"#
}
func log(_ entries: [String] = [mondaySquat], results: [String] = []) throws -> Log {
    try API.decoder.decode(Log.self, from: Data(logJSON(entries, results: results).utf8))
}

func squatDraft() throws -> LiftDraft {
    let log = try log()
    var draft = LiftDraft(sessionId: UUID(uuidString: today)!)
    draft.pick(log.exercises[1], lastTime: log.lastTime(1, before: log.session(draft.sessionId)!))
    return draft
}

@Suite struct LogTests {
    @Test func readsTheAnswerOfTheServer() throws {
        let log = try log()
        #expect(log.latestSessions.map(\.performedOn) == ["2026-12-25", "2026-12-21"])
        #expect(log.entries[0].summary == "100×5 @8.5, 100×5, 110×3 · +1 warm-up")
        #expect(abs(log.entries[0].createdAt.timeIntervalSince1970 - 1_797_847_260.123) < 0.01)
    }

    @Test func lastTimeIsAnEarlierSession() throws {
        let log = try log([mondaySquat, entry(2, in: today, on: "2026-12-25", squat, [set(120, 1)])])
        #expect(log.lastTime(1, before: log.session(UUID(uuidString: today)!)!)?.sets.count == 4)
        #expect(log.lastTime(1, before: log.session(UUID(uuidString: monday)!)!) == nil)
    }

    @Test func searchPutsTheBestMatchFirst() throws {
        #expect(try log().search("SQUAT").map(\.name) == ["Back squat", "Front squat"]) // an exact alias wins
        #expect(try log().search("fr squ").map(\.name) == ["Front squat"])
        #expect(try log().search("pull up").map(\.name) == ["Pull-up"])
        #expect(try log().search("  ").isEmpty)
    }

    @Test func aSessionIsOpenForADay() throws {
        let log = try log(), old = log.session(UUID(uuidString: monday)!)!, open = log.session(UUID(uuidString: today)!)!
        #expect(!old.isOpen(at: noon)) // it was never started
        #expect(open.isOpen(at: noon.addingTimeInterval(13 * 3600))) // past midnight
        #expect(!open.isOpen(at: noon.addingTimeInterval(48 * 3600)))
    }
}

@Suite struct DraftTests {
    @Test func suggestedSetsAreSavedOnlyWhenTickedOrTyped() throws {
        var draft = try squatDraft()
        #expect(draft.sets.map(\.weight) == ["60", "100", "100", "110"])
        #expect(draft.sets.allSatisfy { $0.isSuggested && $0.rpe.isEmpty })
        #expect(draft.countToSave == 0 && !draft.isDirty)
        #expect(throws: DraftProblem(message: "Tick the sets you did first")) { try draft.setsToSave() }
        draft.toggleDone(draft.sets[1].id)
        draft.type("4", in: .reps, of: draft.sets[2].id)
        #expect(try draft.setsToSave().map(\.reps) == [5, 4])
        #expect(draft.isDirty)
    }

    @Test func aFieldThatReportsItsOwnTextIsNotTyping() throws {
        var draft = try squatDraft()
        draft.type("100", in: .weight, of: draft.sets[1].id)
        #expect(draft.countToSave == 0)
    }

    @Test func plusChangesLaterSetsWithTheSameWeightAndDoesNotCount() throws {
        var draft = try squatDraft()
        draft.nudge(draft.sets[1].id, by: 2.5)
        #expect(draft.sets.map(\.weight) == ["60", "102.5", "102.5", "110"])
        #expect(draft.countToSave == 0)
        draft.toggleDone(draft.sets[2].id)
        draft.nudge(draft.sets[1].id, by: -2.5)
        #expect(draft.sets.map(\.weight) == ["60", "100", "102.5", "110"]) // a ticked set keeps its weight
    }

    @Test func plusStartsFromAnEmptyBar() throws {
        var draft = LiftDraft(sessionId: UUID())
        draft.pick(try log().exercises[1], lastTime: nil)
        draft.nudge(draft.sets[0].id, by: 2.5)
        #expect(draft.sets[0].weight == "22.5")
        draft.nudge(draft.sets[0].id, by: -50)
        #expect(draft.sets[0].weight == "20") // never lighter than the bar
        draft.nudge(draft.sets[0].id, by: -50, bar: 15)
        #expect(draft.sets[0].weight == "15")
    }

    @Test func readsACommaAndNeverSavesNonsenseAsZero() throws {
        var draft = LiftDraft(sessionId: UUID())
        draft.pick(try log().exercises[1], lastTime: nil)
        let id = draft.sets[0].id
        draft.type("5", in: .reps, of: id)
        draft.type("102,5", in: .weight, of: id)
        #expect(try draft.setsToSave().first?.weightKg == 102.5)
        for bad in ["1.0.2", "abc", "1001", "-5"] {
            draft.type(bad, in: .weight, of: id)
            #expect(throws: DraftProblem(message: "Check the weight of set 1")) { try draft.setsToSave() }
        }
        draft.type("", in: .weight, of: id)
        #expect(try draft.setsToSave().first?.weightKg == 0) // unweighted work
        draft.type("11", in: .rpe, of: id)
        #expect(throws: DraftProblem(message: "RPE runs from 1 to 10")) { try draft.setsToSave() }
    }

    @Test func aTypedWeightWithoutRepsIsNotDroppedInSilence() throws {
        var draft = try squatDraft()
        draft.toggleDone(draft.sets[0].id)
        draft.type("", in: .reps, of: draft.sets[1].id)
        #expect(throws: DraftProblem(message: "Add the reps for set 2, or remove it")) { try draft.setsToSave() }
    }

    @Test func anotherExerciseKeepsWhatWasLogged() throws {
        let log = try log()
        var draft = try squatDraft()
        draft.pick(log.exercises[0], lastTime: nil)
        #expect(draft.sets.count == 1 && !draft.sets[0].isSuggested) // nothing was done yet: start again
        draft.type("80", in: .weight, of: draft.sets[0].id)
        draft.pick(log.exercises[1], lastTime: log.entries[0])
        #expect(draft.sets.map(\.weight) == ["80"])
    }

    @Test func editingIsDirtyOnlyAfterAChange() throws {
        let log = try log()
        var draft = LiftDraft(editing: log.entries[0], in: UUID(uuidString: monday)!)
        #expect(!draft.isDirty && draft.countToSave == 4)
        draft.toggleDone(draft.sets[0].id)
        #expect(!draft.isDirty) // a tick is not stored
        draft.remove(draft.sets[0].id)
        #expect(draft.isDirty)
    }

    @Test func theDraftSurvivesARestartAndIsDeleted() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = KeptFile<LiftDraft>("draft", folder: folder), draft = try squatDraft()
        #expect(try store.load() == nil)
        try store.save(draft)
        #expect(try KeptFile<LiftDraft>("draft", folder: folder).load() == draft)
        try store.save(nil)
        try store.save(nil)
        #expect(try store.load() == nil)
    }

    @Test func aDraftThatCannotBeReadIsNotTreatedAsNone() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = KeptFile<LiftDraft>("draft", folder: folder)
        try store.save(try squatDraft())
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: folder.appending(path: "draft.json").path)
        #expect(throws: KliftError.locked) { try store.load() }
    }
}

/// Collects the drafts that `save` asks to keep.
actor Kept { private(set) var drafts: [LiftDraft] = []; func add(_ draft: LiftDraft) { drafts.append(draft) } }

@Suite struct SaveTests {
    let saved = entry(5, in: today, on: "2026-12-25", squat, [set(100, 5)])

    func api(_ http: FakeHTTP) -> API {
        let signIn = SavedSignIn(accessToken: "a1", refreshToken: "r1", expiresAt: noon.addingTimeInterval(3600), config: config)
        return API(base: URL(string: "https://klift.example")!, http: http,
                   account: Account(store: MemoryStore(signIn), http: http, now: { noon }), now: { noon }, wait: { _ in })
    }
    func oneSet() throws -> LiftDraft {
        var draft = try squatDraft()
        draft.toggleDone(draft.sets[1].id)
        return draft
    }
    func calls(_ http: FakeHTTP) async -> [String] {
        await http.asked.map { "\($0.httpMethod!) \($0.url!.lastPathComponent)" }
    }

    @Test func wakesTheDatabaseThenSavesOnce() async throws {
        let http = FakeHTTP([("", 503), ("{}", 200), (saved, 201)]), kept = Kept()
        #expect(try await api(http).save(try oneSet(), in: try log()) { await kept.add($0) }.summary == "100×5")
        #expect(await calls(http) == ["GET settings", "GET settings", "POST entries"])
        #expect(await kept.drafts.count == 1)
        let body = try #require(try JSONSerialization.jsonObject(with: await http.asked[2].httpBody!) as? NSDictionary)
        #expect(body == ["session_id": today, "exercise_id": 1, "notes": "",
                         "sets": [["weight_kg": 100, "reps": 5, "is_warmup": false]]] as NSDictionary)
    }

    @Test func aLostAnswerDoesNotSaveTwice() async throws {
        let http = FakeHTTP([("{}", 200), ("", 504), (logJSON([mondaySquat, saved]), 200)])
        #expect(try await api(http).save(try oneSet(), in: try log()) { _ in }.id.uuidString.hasSuffix("5"))
        #expect(await calls(http) == ["GET settings", "POST entries", "GET bootstrap"])
    }

    @Test func aLaterTryFindsTheLiftAndUpdatesChangedSets() async throws {
        let kept = Kept()
        await #expect(throws: KliftError.notConfirmed) {
            try await api(FakeHTTP([("{}", 200), ("", 504)])).save(try oneSet(), in: try log()) { await kept.add($0) }
        }
        var draft = try #require(await kept.drafts.first)
        draft.toggleDone(draft.sets[2].id) // one more set before trying again
        let http = FakeHTTP([(logJSON([mondaySquat, saved]), 200), (saved, 200)])
        _ = try await api(http).save(draft, in: try log([mondaySquat, saved])) { _ in }
        #expect(await calls(http) == ["GET bootstrap", "PUT 00000000-0000-0000-0000-000000000005"])
    }

    @Test func aLaterTrySavesWhenTheFirstNeverArrived() async throws {
        let kept = Kept()
        _ = try? await api(FakeHTTP([])).save(try oneSet(), in: try log()) { await kept.add($0) }
        let http = FakeHTTP([(logJSON(), 200), (saved, 201)])
        _ = try await api(http).save(try #require(await kept.drafts.first), in: try log()) { _ in }
        #expect(await calls(http) == ["GET bootstrap", "POST entries"])
    }

    /// A mark that stays after a "no" would take a lift logged on another device for this one, and write over it.
    @Test(arguments: [[("{}", 200), (#"{"detail":"No"}"#, 409)], [("{}", 200), ("", 401)], [("{}", 200), ("", 422)], []])
    func aRefusedSaveLosesItsMark(_ answers: [(String, Int)]) async throws {
        let kept = Kept(), draft = try oneSet()
        await #expect(throws: KliftError.self) { try await api(FakeHTTP(answers)).save(draft, in: try log()) { await kept.add($0) } }
        #expect(await kept.drafts.map { $0.before == nil } == [false, true])
        let other = [mondaySquat, entry(6, in: today, on: "2026-12-25", squat, [set(80, 3)])]
        let http = FakeHTTP([("{}", 200), (saved, 201)])
        _ = try await api(http).save(try #require(await kept.drafts.last), in: try log(other)) { _ in }
        #expect(await calls(http) == ["GET settings", "POST entries"])
    }

    /// The first try may still have arrived, so a "no" to the second one changes nothing.
    @Test func anUnsureSaveKeepsItsMark() async throws {
        let kept = Kept()
        _ = try? await api(FakeHTTP([("{}", 200), ("", 504)])).save(try oneSet(), in: try log()) { await kept.add($0) }
        let marked = try #require(await kept.drafts.last)
        #expect(marked.before != nil)
        let again = FakeHTTP([(logJSON(), 200), (#"{"detail":"No"}"#, 409)])
        await #expect(throws: KliftError.refused("No")) { try await api(again).save(marked, in: try log()) { await kept.add($0) } }
        #expect(await kept.drafts.count == 1)
    }

    @Test func warmUpsAreNoRecord() throws {
        var bests = try #require(try log().bests[1])
        func lift(_ sets: [String]) throws -> [LiftSet] { try API.decoder.decode(Entry.self, from: Data(entry(3, in: today, on: "2026-12-25", pullUp, sets).utf8)).sets }
        bests.add(try lift([set(0, 20, warmup: true)]), on: "2026-12-25")
        #expect(bests.bestRepsBodyweight == nil)
        bests.add(try lift([set(0, 20, warmup: true), set(0, 12)]), on: "2026-12-25")
        #expect(bests.bestRepsBodyweight == 12)
    }

    @Test func finishKeepsTheOtherFields() async throws {
        let done = session(today, "2026-12-25", started: "\"2026-12-25T11:00:00Z\"", ended: "\"2026-12-25T12:00:00Z\"")
        let http = FakeHTTP([("{}", 200), (done, 200)])
        #expect(try await api(http).finish(try log().session(UUID(uuidString: today)!)!, at: noon).minutes == 60)
        let body = try #require(try JSONSerialization.jsonObject(with: await http.asked[1].httpBody!) as? NSDictionary)
        #expect(body == ["performed_on": "2026-12-25", "title": "", "notes": "", "started_at": "2026-12-25T11:00:00.000Z",
                         "ended_at": "2026-12-25T12:00:00.000Z"] as NSDictionary)
    }
}
