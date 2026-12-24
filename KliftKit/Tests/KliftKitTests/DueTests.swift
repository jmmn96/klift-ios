import Foundation
import Testing
@testable import KliftKit

@Suite struct DueTests {
    let press = exercise(4, "Bench press", primary: ["chest"], secondary: ["triceps"])
    let pull = exercise(5, "Row", primary: ["lats"], secondary: ["biceps"])

    /// Two named sessions: a push day 20 days ago and a pull day 4 days ago, before noon on the 25th.
    func log(routines: String = "[]", pullSets: Int = 8) throws -> Log {
        try API.decoder.decode(Log.self, from: logData(routines: routines, pullSets: pullSets))
    }

    func logData(routines: String = "[]", pullSets: Int = 8) throws -> Data {
        let push = "6F9619FF-8B86-4011-B42D-00CF4FC964A1", pullDay = "6F9619FF-8B86-4011-B42D-00CF4FC964A2"
        let json = #"{"me":{},"bests":{},\#(rest.replacingOccurrences(of: #""routines":[]"#, with: #""routines":\#(routines)"#)),"exercises":[\#(press),\#(pull)],"sessions":[\#(session(push, "2026-12-05", title: "Push")),\#(session(pullDay, "2026-12-21", title: "Pull"))],"entries":[\#(entry(1, in: push, on: "2026-12-05", press, [set(80, 5), set(80, 5)])),\#(entry(2, in: pullDay, on: "2026-12-21", pull, Array(repeating: set(60, 8), count: pullSets)))],"results":[]}"#
        return Data(json.utf8)
    }

    @Test func leastWorkedFirstAndOnlyWhatYouTrain() throws {
        let due = DueMuscles(try log(), now: noon)
        #expect(due.muscles == [.chest, .triceps, .biceps]) // lats had 8 sets; quads were never trained
        #expect(due.suggestion?.name == "Push" && due.suggestion?.works == [.chest, .triceps])
    }

    @Test func aMuscleLeavesTheListAfterSixWeeksOrEnoughSets() throws {
        #expect(DueMuscles(try log(), now: noon.addingTimeInterval(25 * 86400)).muscles == [.lats, .biceps]) // the push day is 45 days ago
        #expect(DueMuscles(try log(pullSets: 7), now: noon).muscles == [.chest, .triceps, .biceps])
        #expect(DueMuscles(try log(pullSets: 16), now: noon).muscles == [.chest, .triceps]) // biceps had 8 halves
    }

    @Test func aRoutineCanBeTheSuggestion() throws {
        let both = #"[{"id":"6F9619FF-8B86-4011-B42D-00CF4FC964B1","name":"Upper","items":[{"exercise_id":4,"wod_id":null,"sets":[{"sets":3,"reps":5,"weight_kg":null,"is_warmup":false}]},{"exercise_id":5,"wod_id":null,"sets":[]}],"created_at":"2026-12-01T10:00:00Z","updated_at":"2026-12-01T10:00:00Z"}]"#
        let log = try log(routines: both), due = DueMuscles(log, now: noon)
        #expect(due.suggestion?.name == "Upper" && due.suggestion?.works == [.chest, .triceps, .biceps])
        #expect(log.plan(of: log.routines[0]) == [.lift(exercise: 4, lines: [PlannedSets(sets: 3, reps: 5, weightKg: nil, isWarmup: false)]), .lift(exercise: 5, lines: [])])
    }

    @Test func aWodInARoutineWorksItsMuscles() throws {
        let murph = #"[{"id":"6F9619FF-8B86-4011-B42D-00CF4FC964B1","name":"Hero","items":[{"exercise_id":null,"wod_id":7,"sets":[]}],"created_at":"2026-12-01T10:00:00Z","updated_at":"2026-12-01T10:00:00Z"}]"#
        let json = String(decoding: try logData(routines: murph), as: UTF8.self)
            .replacingOccurrences(of: #""time_cap_s":null"#, with: #""time_cap_s":null,"primary_muscles":["chest","triceps"],"secondary_muscles":["biceps"]"#)
        let due = DueMuscles(try API.decoder.decode(Log.self, from: Data(json.utf8)), now: noon)
        #expect(due.suggestion?.name == "Hero" && due.suggestion?.works == [.chest, .triceps, .biceps])
    }

    @Test func moreOfTheDueMusclesBeatsMoreWorkForOne() throws {
        // "Little" works two of them by half; "Big" works one, but in full
        func routine(_ n: Int, _ name: String, _ ids: [Int]) -> String {
            #"{"id":"6F9619FF-8B86-4011-B42D-00CF4FC964C\#(n)","name":"\#(name)","items":[\#(ids.map { #"{"exercise_id":\#($0),"wod_id":null,"sets":[]}"# }.joined(separator: ","))],"created_at":"2026-12-01T10:00:00Z","updated_at":"2026-12-01T10:00:00Z"}"#
        }
        let halves = exercise(6, "Dip", secondary: ["triceps", "biceps"]), chestOnly = exercise(7, "Fly", primary: ["chest"])
        let json = String(decoding: try logData(), as: UTF8.self)
            .replacingOccurrences(of: #""exercises":["#, with: #""exercises":[\#(halves),\#(chestOnly),"#)
            .replacingOccurrences(of: #""routines":[]"#, with: #""routines":[\#(routine(1, "Big", [7])),\#(routine(2, "Little", [6]))]"#)
            .replacingOccurrences(of: #""title":"Push""#, with: #""title":"""#) // an unnamed session is not suggested
        #expect(DueMuscles(try API.decoder.decode(Log.self, from: Data(json.utf8)), now: noon).suggestion?.name == "Little")
    }

    @Test func nothingIsDueInAnEmptyLog() throws {
        let empty = try API.decoder.decode(Log.self, from: Data(#"{"bests":{},\#(rest),"exercises":[],"sessions":[],"entries":[],"results":[]}"#.utf8))
        let due = DueMuscles(empty, now: noon)
        #expect(due.muscles.isEmpty && due.suggestion == nil)
    }

    @Test func countsTheWeeksOfAMuscle() throws {
        let weeks = try log().weeks(of: .chest, now: noon)
        #expect(weeks.count == 8 && weeks.last?.end == "2026-12-25")
        #expect(weeks.map(\.sets) == [0, 0, 0, 0, 0, 2, 0, 0]) // the 5th is in the week that ended on the 11th
        #expect(try log().exercises(for: .chest).map(\.name) == ["Bench press"])
    }

    @Test func namesThemInASentence() {
        #expect([[.chest], [.chest, .triceps], [.chest, .sideDelts, .triceps], []].map(list) == ["Chest", "Chest and triceps", "Chest, side delts and triceps", ""])
    }

    @Test func repsAndEffortDoNotCountAsDoing() throws {
        var draft = try squatDraft()
        let id = draft.sets[1].id
        draft.nudgeReps(id, by: 1)
        draft.rate(id, rpe: 8.5)
        #expect(draft.sets[1].reps == "6" && draft.sets[1].rpe == "8.5" && draft.sets[2].reps == "5" && draft.countToSave == 0)
        draft.rate(id, rpe: 8.5)
        draft.nudgeReps(id, by: -20)
        #expect(draft.sets[1].rpe.isEmpty && draft.sets[1].reps == "1")
    }
}
