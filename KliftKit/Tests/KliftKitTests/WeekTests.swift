import Foundation
import Testing
@testable import KliftKit

@Suite struct WeekTests {
    // noon is Friday 25 December 2026. The week runs from the 21st to the 27th
    let clean = exercise(8, "Clean", primary: ["quads", "glutes", "traps"], secondary: ["abs", "forearms"])
    let curl = exercise(9, "Curl", "dumbbell", primary: ["biceps"])

    func log() throws -> Log {
        let ids = (1...3).map { "6F9619FF-8B86-4011-B42D-00CF4FC964D\($0)" }
        let left = set(12, 10, side: "\"L\""), right = set(12, 10, side: "\"R\"")
        let entries = [entry(1, in: ids[0], on: "2026-12-21", clean, [set(40, 3, warmup: true), set(80, 2), set(80, 2)]),
                       entry(2, in: ids[1], on: "2026-12-23", clean, [set(85, 1)]), entry(3, in: ids[1], on: "2026-12-23", curl, [left, right]),
                       entry(4, in: ids[2], on: "2026-12-20", curl, [set(12, 10)])]
        let sessions = [session(ids[0], "2026-12-21", started: "\"2026-12-21T17:00:00Z\"", ended: "\"2026-12-21T18:10:00Z\""), session(ids[1], "2026-12-23"), session(ids[2], "2026-12-20")]
        let wod = result(1, #""time_s":272,"rounds":null,"reps":null"#).replacingOccurrences(of: monday, with: ids[0])
        let json = #"{"bests":{},\#(rest),"exercises":[\#(clean),\#(curl)],"sessions":[\#(sessions.joined(separator: ","))],"entries":[\#(entries.joined(separator: ","))],"results":[\#(wod)]}"#
        return try API.decoder.decode(Log.self, from: Data(json.utf8))
    }

    @Test func countsTheDaysAndTheWork() throws {
        let week = TrainingWeek(try log(), now: noon)
        #expect(week.days.map(\.isTrained) == [true, false, true, false, false, false, false])
        #expect(week.trainedDays == 2 && week.sessions == 2 && week.sets == 5 && week.wods == 1 && week.minutes == 70)
    }

    @Test func aFullerDayHasAHigherLevel() throws {
        let week = TrainingWeek(try log(), now: noon)
        #expect(week.days.map(\.level) == [2, 0, 1, 0, 0, 0, 0]) // 2 sets and a WOD; rest; 3 sets
        #expect(week.days[0].sets == 2 && week.days[0].wods == 1 && week.days[2].sets == 3)
        let many = Array(repeating: set(80, 2), count: 24), id = "6F9619FF-8B86-4011-B42D-00CF4FC964D1"
        let json = #"{"bests":{},\#(rest),"exercises":[\#(clean)],"sessions":[\#(session(id, "2026-12-21"))],"entries":[\#(entry(1, in: id, on: "2026-12-21", clean, many))],"results":[]}"#
        #expect(TrainingWeek(try API.decoder.decode(Log.self, from: Data(json.utf8)), now: noon).days[0].level == 3)
    }

    @Test func aSetCountsOnceForAGroup() throws {
        let week = TrainingWeek(try log(), now: noon)
        // Clean: quads and glutes are both legs, so 3 sets are 3, not 6. Forearms (½) and biceps are arms: 1.5 + 1
        #expect(week.groups.map(\.group) == [.legs, .back, .arms, .core])
        #expect(week.groups.map(\.sets) == [3, 3, 2.5, 1.5] && week.groups.map(\.days) == [2, 2, 2, 2])
        #expect(week.missed == [.chest, .shoulders])
        #expect(week.days[2].groups == [.arms, .legs, .back, .core]) // that day the arms had 1.5
        #expect(week.work.sets[.quads] == 3 && week.work.sets[.abs] == 1.5)
    }

    @Test func sundayBelongsToLastWeek() throws {
        let last = TrainingWeek(try log(), week: -1, now: noon)
        #expect(last.trainedDays == 1 && last.days[6].isTrained && last.groups.map(\.group) == [.arms])
        #expect(TrainingWeek(try log(), week: -2, now: noon).groups.isEmpty)
    }

    @Test func comparesTheWeeks() throws {
        let weeks = try log().trainedDays(weeks: 3, now: noon)
        #expect(weeks.map(\.days) == [0, 1, 2] && weeks.map(\.monday) == ["2026-12-07", "2026-12-14", "2026-12-21"])
        #expect(try log().firstWeek(now: noon) == -1)
    }

    @Test func everyMuscleIsInOneGroup() {
        #expect(MuscleGroup.allCases.flatMap(\.muscles).count == Muscle.allCases.count && Set(MuscleGroup.allCases.flatMap(\.muscles)) == Set(Muscle.allCases))
    }
}
