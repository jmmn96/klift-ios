import Foundation
import Testing
@testable import KliftKit

/// What the home page draws (klift ADR 0067). noon is Friday 25 December 2026.
private func training(_ sessions: [String], _ entries: [String], runs: [String] = [], planned: [String] = [], bests: String = "{}") throws -> Log {
    let profile = #"{"level":"journal","gym_days":[],"crossfit_days":[],"runs_per_week":0,"weekly_run_m":null,"longest_run_m":null,"goal":"none","goal_on":null,"goal_time_s":null,"watch":"none"}"#
    let more = rest.replacingOccurrences(of: #""profile":null,"runs":[],"planned":[]"#, with: #""profile":\#(profile),"runs":[\#(runs.joined(separator: ","))],"planned":[\#(planned.joined(separator: ","))]"#)
    return try API.decoder.decode(Log.self, from: Data(#"{"me":{},"bests":\#(bests),\#(more),"exercises":[\#(squat),\#(pullUp)],"sessions":[\#(sessions.joined(separator: ","))],"entries":[\#(entries.joined(separator: ","))],"results":[]}"#.utf8))
}
private func id(_ n: Int) -> String { String(format: "6F9619FF-8B86-4011-B42D-%012d", n) }
private func run(_ n: Int, on day: String, seconds: Int) -> String {
    #"{"id":"\#(id(n))","performed_on":"\#(day)","started_at":null,"distance_m":8000,"duration_s":\#(seconds),"kind":"easy","ascent_m":null,"avg_hr":null,"rpe":null,"notes":"","source":"manual","external_id":null,"created_at":"\#(day)T08:00:00Z","updated_at":"\#(day)T08:00:00Z"}"#
}
private func plan(_ n: Int, _ kind: String, on day: String, run: String = "easy", metres: Int = 10_000, steps: String = "[]") -> String {
    #"{"id":"\#(id(n))","planned_on":"\#(day)","kind":"\#(kind)","title":"","notes":"","routine_id":null,"run_kind":\#(kind == "run" ? "\"\(run)\"" : "null"),"distance_m":\#(kind == "run" ? String(metres) : "null"),"duration_s":null,"source":"self","status":"planned","steps":\#(steps),"created_at":"\#(day)T10:00:00Z","updated_at":"\#(day)T10:00:00Z"}"#
}

@Suite struct HomeTests {
    @Test func theWeekIsALoadedBar() throws {
        let timed = session(id(1), "2026-12-21", started: "\"2026-12-21T17:00:00+00:00\"", ended: "\"2026-12-21T18:02:00+00:00\""), untimed = session(id(2), "2026-12-22")
        let log = try training([timed, untimed], [entry(1, in: id(2), on: "2026-12-22", squat, Array(repeating: set(100, 5), count: 5))],
                               runs: [run(3, on: "2026-12-23", seconds: 2400)], planned: [plan(4, "run", on: "2026-12-27")])
        let plates = log.plates(of: TrainingWeek(log, now: noon))
        #expect(plates.map(\.state) == [.done, .done, .done, .rest, .rest, .rest, .planned])
        #expect(plates.map(\.minutes) == [62, 20, 40, 0, 0, 0, 60])
        #expect(plates[0].size > plates[2].size && plates[2].size > plates[1].size && plates[3].size == 0)
        #expect(WeekPlate(day: "", state: .done, minutes: 400).size == 1)
    }

    @Test func theLiftThatGrewMost() throws {
        let days = ["2026-10-01", "2026-11-05", "2026-11-26", "2026-12-17"], kilos = [100.0, 105, 102.5, 110]
        let sessions = days.enumerated().map { session(id($0.offset), $0.element) }
        let entries = days.enumerated().map { entry($0.offset, in: id($0.offset), on: $0.element, squat, [set(kilos[$0.offset], 5)]) }
        let bests = #"{"1":{"rep_maxes":[{"reps":5,"weight_kg":110,"performed_on":"2026-12-17","rpe":null}],"best_reps_bodyweight":null}}"#
        let trend = try #require(try training(sessions, entries, bests: bests).bestTrend(now: noon))
        #expect(trend.gain == 10 && trend.reps == 5)
        #expect(trend.points.map(\.kg) == [100, 105, 105, 110]) // a lighter day doesn't take the best away
        // Not done for a month, or too few days: no line
        #expect(try training(Array(sessions.prefix(3)), Array(entries.prefix(3)), bests: bests).bestTrend(now: noon) == nil)
        #expect(try training([], []).bestTrend(now: noon) == nil)
    }

    @Test func theNextRace() throws {
        let log = try training([], [], planned: [plan(1, "run", on: "2027-03-21", run: "race"), plan(2, "run", on: "2026-12-26"), plan(3, "run", on: "2026-12-01", run: "race")])
        #expect(log.nextRace(now: noon)?.daysLeft(now: noon) == 86)
        #expect(daysBetween("2026-12-31", "2027-01-01") == 1)
    }

    @Test func partsOfARun() throws {
        let steps = #"[{"block":1,"repeats":1,"kind":"warmup","distance_m":1500,"duration_s":null},{"block":2,"repeats":3,"kind":"work","distance_m":400,"duration_s":null},{"block":2,"repeats":3,"kind":"recovery","distance_m":200,"duration_s":null}]"#
        let plans = try training([], [], planned: [plan(1, "run", on: "2026-12-26", run: "intervals", steps: steps), plan(2, "run", on: "2026-12-27")]).planned
        #expect(plans[0].body.runParts.map(\.metres) == [1500, 400, 200, 400, 200, 400, 200])
        #expect(plans[0].body.runParts.map(\.effort) == [.easy, .hard, .rest, .hard, .rest, .hard, .rest])
        #expect(plans[1].body.runParts == [RunPart(metres: 10_000, effort: .easy)])
    }

    @Test func namesOfASession() {
        func line(_ n: Int, _ name: String, _ weight: Double = 0, _ reps: Int = 5) -> PreviewLine { PreviewLine(id: n, name: name, exercise: nil, sets: 3, weight: weight, reps: reps) }
        let all = [line(1, "Pull-up"), line(2, "Deadlift", 140), line(3, "Row", 70), line(4, "Row", 60)]
        #expect(all.names == "Pull-up, Deadlift and Row")
        #expect(all.main?.name == "Deadlift")
        #expect((all + [line(5, "Plank")]).names == "Pull-up, Deadlift and 2 more")
        #expect(Array(all.prefix(1)).names == "Pull-up" && [PreviewLine]().names == "" && [PreviewLine]().main == nil)
    }
}
