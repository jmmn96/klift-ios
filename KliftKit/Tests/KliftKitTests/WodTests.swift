import Foundation
import Testing
@testable import KliftKit

let fran = #"{"id":7,"name":"Fran","category":"girl","score_type":"time","description":"21-15-9","time_cap_s":null,"custom":false}"#

@Suite struct WodDraftTests {
    let id = UUID(uuidString: today)!
    func draft(named: Bool = true) throws -> WodDraft {
        let log = try log()
        return WodDraft(session: log.session(id), today: "2026-12-25", wod: named ? log.wod(7) : nil)
    }
    func json(_ draft: WodDraft) throws -> NSDictionary {
        try #require(try JSONSerialization.jsonObject(with: API.encoder.encode(try draft.body())) as? NSDictionary)
    }

    @Test func aTimeInMinutesAndSeconds() throws {
        var draft = try draft()
        #expect(throws: DraftProblem(message: "Enter your time")) { try draft.body() }
        (draft.minutes, draft.seconds) = ("4", "32")
        #expect(try json(draft) == ["session_id": today, "performed_on": "2026-12-25", "wod_id": 7, "description": "", "scale": "rx",
                                    "notes": "", "capped": false, "time_s": 272] as NSDictionary)
        draft.isCapped = true
        #expect(throws: DraftProblem(message: "Enter the reps you finished")) { try draft.body() }
        draft.reps = "80"
        let capped = try draft.body()
        #expect(capped.capped && capped.reps == 80 && capped.timeS == nil)
    }

    @Test func aClassWodNeedsATitleAndKeepsItsScoreType() throws {
        var draft = try draft(named: false)
        (draft.type, draft.rounds) = (.roundsReps, "12")
        #expect(throws: DraftProblem(message: "Give the WOD a title")) { try draft.body() }
        draft.title = " Wednesday "
        let body = try draft.body()
        #expect(body.title == "Wednesday" && body.scoreType == .roundsReps && body.rounds == 12 && body.reps == 0)
        draft.type = .load
        #expect(draft.rounds.isEmpty) // another score, other fields
        draft.load = "92,5"
        #expect(try draft.body().loadKg == 92.5)
        draft.rpe = "12"
        #expect(throws: DraftProblem(message: "RPE runs from 1 to 10")) { try draft.body() }
    }

    @Test func onlyAClassWodSendsItsMuscles() throws {
        var draft = try draft(named: false)
        draft.muscles.next(.chest)
        #expect(draft.isDirty)
        (draft.title, draft.minutes) = ("Wednesday", "5")
        #expect(try json(draft)["primary_muscles"] as? [String] == ["chest"] && json(draft)["secondary_muscles"] as? [String] == [])
        draft.choose(try log().wod(7))
        draft.minutes = "5"
        #expect(try json(draft)["primary_muscles"] == nil)
    }

    @Test func aDraftOfAnOlderVersionStillOpens() throws {
        var draft = try draft(named: false)
        draft.title = "Wednesday"
        var kept = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(draft)) as? [String: Any])
        kept["chosen"] = nil
        let old = try JSONDecoder().decode(WodDraft.self, from: JSONSerialization.data(withJSONObject: kept))
        #expect(old.title == "Wednesday" && old.muscles.isEmpty)
    }

    @Test func aNewExerciseSendsItsMusclesNextToItsName() throws {
        var new = NewExercise(name: "Sled")
        new.muscles.next(.quads)
        #expect(try JSONSerialization.jsonObject(with: API.encoder.encode(new)) as? NSDictionary
            == ["name": "Sled", "equipment": "barbell", "unilateral": false, "timed": false, "primary_muscles": ["quads"], "secondary_muscles": [String]()] as NSDictionary)
    }

    @Test func aNewDateMovesItOutOfTheSession() throws {
        var draft = try draft()
        (draft.minutes, draft.day) = ("5", "2026-12-24")
        #expect(try draft.body().sessionId == nil)
        draft.day = "2026-12-25"
        #expect(try draft.body().sessionId == id)
    }

    @Test func editingKeepsEveryNumber() throws {
        let log = try log(results: [result(1, #""time_s":272,"rounds":null,"reps":null"#)])
        let draft = WodDraft(editing: log.results[0])
        #expect(draft.minutes == "4" && draft.seconds == "32" && draft.wodId == 7)
        #expect(try draft.body().timeS == 272 && draft.body().sessionId == UUID(uuidString: monday))
        #expect(try JSONDecoder().decode(WodDraft.self, from: JSONEncoder().encode(draft)) == draft)
    }
}

@Suite struct SaveWodTests {
    let made = result(5, #""time_s":272,"rounds":null,"reps":null"#).replacingOccurrences(of: "2026-12-21", with: "2026-12-25")
    let murph = #"{"id":50,"name":"Wednesday","category":"custom","score_type":"reps","description":"","time_cap_s":null,"custom":true}"#
    func calls(_ http: FakeHTTP) async -> [String] { await http.asked.map { "\($0.httpMethod!) \($0.url!.lastPathComponent)" } }
    func draft() throws -> WodDraft {
        let log = try log()
        var draft = WodDraft(session: log.session(UUID(uuidString: today)!), today: "2026-12-25", wod: log.wod(7))
        (draft.minutes, draft.seconds) = ("4", "32")
        return draft
    }

    @Test func aLostAnswerDoesNotSaveTwice() async throws {
        let http = FakeHTTP([("{}", 200), ("", 504), (logJSON(results: [made]), 200), (made, 200)])
        let saved = try await SaveTests().api(http).save(try draft(), in: try log()) { _ in }
        #expect(saved.result.id.uuidString.hasSuffix("5") && saved.wod == nil)
        #expect(await calls(http) == ["GET settings", "POST wod-results", "GET bootstrap", "PUT 00000000-0000-0000-0001-000000000005"])
    }

    @Test func aNamedWodIsMadeOnceEvenIfTheResultFails() async throws {
        var draft = WodDraft(session: nil, today: "2026-12-25")
        (draft.title, draft.type, draft.reps, draft.savesAsNamed) = ("Wednesday", .reps, "250", true)
        actor Kept { var draft: WodDraft?; func set(_ new: WodDraft) { draft = new } }
        let kept = Kept(), http = FakeHTTP([("{}", 200), (murph, 201), ("", 500), (logJSON(), 200)])
        await #expect(throws: KliftError.notConfirmed) { try await SaveTests().api(http).save(draft, in: try log()) { await kept.set($0) } }
        let again = try #require(await kept.draft)
        #expect(again.wodId == 50 && !again.savesAsNamed)
        let second = FakeHTTP([(logJSON(), 200), (made, 201)])
        _ = try await SaveTests().api(second).save(again, in: try log()) { _ in }
        #expect(await calls(second) == ["GET bootstrap", "POST wod-results"]) // no second WOD
    }

    @Test func nothingIsSentWhileSomethingIsMissing() async throws {
        let http = FakeHTTP([])
        await #expect(throws: DraftProblem.self) { try await SaveTests().api(http).save(WodDraft(session: nil, today: "2026-12-25"), in: try log()) { _ in } }
        #expect(await http.asked.isEmpty)
    }

    @Test func theServersReasonIsShown() async throws {
        let http = FakeHTTP([("{}", 200), (#"{"detail":"'Snatch' already exists"}"#, 409)])
        await #expect(throws: KliftError.refused("'Snatch' already exists")) { try await SaveTests().api(http).create(NewExercise(name: "Snatch")) }
        let list = FakeHTTP([("{}", 200), (#"{"detail":[{"msg":"x"}]}"#, 422)])
        await #expect(throws: KliftError.server(422)) { try await SaveTests().api(list).create(NewExercise(name: "Snatch")) }
    }
}

@Suite struct RoutineDraftTests {
    @Test func addsALiftWithTheSetsOfLastTime() throws {
        let log = try log()
        var draft = RoutineDraft()
        #expect(!draft.isDirty)
        draft.add(log.exercises[1], lastTime: log.entries[0]) // warm-up 60×5, 100×5 twice, 110×3
        draft.add(log.exercises[0], lastTime: nil)
        draft.add(log.wods[0])
        #expect(draft.items[0].lines.map { "\($0.sets)×\($0.reps)\($0.isWarmup ? "w" : "")\($0.weight)" } == ["1×5w", "2×5", "1×3"])
        #expect(draft.items[1].lines.map(\.sets) == ["3"] && draft.items[2].lines.isEmpty)
        #expect(throws: DraftProblem(message: "Give the routine a name")) { try draft.body(in: log) }
        draft.name = "Leg day"
        draft.items[0].lines[1].weight = "102,5"
        let body = try draft.body(in: log)
        #expect(body.items[0].sets[1] == PlannedSets(sets: 2, reps: 5, weightKg: 102.5, isWarmup: false) && body.items[2].wodId == 7)
        draft.items[1].lines[0].sets = "21"
        #expect(throws: DraftProblem(message: "Front squat: sets run from 1 to 20")) { try draft.body(in: log) }
    }

    @Test func aLeftAndARightSetAreOneInALine() {
        let sided = [Side.left, .right, .left, .right].map { LiftSet(weightKg: 20, reps: 8, rpe: nil, side: $0, isWarmup: false) }
        #expect(sided.planned == [PlannedSets(sets: 2, reps: 8, weightKg: nil, isWarmup: false)])
        #expect(Array(repeating: LiftSet(weightKg: 20, reps: 8, rpe: nil, side: nil, isWarmup: false), count: 23).planned.map(\.sets) == [20, 3])
    }

    @Test func fromASessionInTheOrderItWasDone() throws {
        let log = try log(results: [result(1, #""time_s":272,"rounds":null,"reps":null"#)]) // at 11:01, after the squat
        let draft = RoutineDraft(from: log.sessions[0], in: log)
        #expect(draft.items.map(\.exerciseId) == [1, nil] && draft.items.map(\.wodId) == [nil, 7])
        #expect(draft.items[0].lines.allSatisfy(\.weight.isEmpty) && draft.isDirty)
    }

    @Test func editingIsDirtyOnlyAfterAChange() throws {
        let json = #"{"id":"6F9619FF-8B86-4011-B42D-00CF4FC964B1","name":"Legs","items":[{"exercise_id":1,"wod_id":null,"sets":[{"sets":3,"reps":5,"weight_kg":100,"is_warmup":false}]}],"created_at":"2026-12-01T10:00:00Z","updated_at":"2026-12-01T10:00:00Z"}"#
        var draft = RoutineDraft(editing: try API.decoder.decode(Routine.self, from: Data(json.utf8)))
        #expect(!draft.isDirty)
        draft.addLine(to: draft.items[0].id)
        #expect(draft.isDirty && draft.items[0].lines.map(\.weight) == ["100", "100"])
    }
}

@Suite struct NewExerciseTests {
    @Test func aMuscleIsPrimaryOrSecondaryAndSixAtMost() {
        var new = NewExercise(name: " Zercher squat ")
        #expect(new.name == "Zercher squat")
        new.muscles.next(.quads)
        #expect(new.muscles.isPrimary(.quads))
        new.muscles.next(.quads)
        #expect(new.muscles.isSecondary(.quads) && !new.muscles.isPrimary(.quads))
        new.muscles.next(.quads)
        #expect(!new.muscles.isSecondary(.quads))
        Muscle.allCases.prefix(7).forEach { new.muscles.next($0) }
        #expect(new.muscles.primaryMuscles.count == 6 && new.muscles.secondaryMuscles.count == 1)
    }
}
