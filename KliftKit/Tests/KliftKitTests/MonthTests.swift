import Foundation
import Testing
@testable import KliftKit

/// The calendar (klift ADR 0037). noon is Friday 25 December 2026.
@Suite struct MonthTests {
    private func made(_ days: [String], planned: [String] = [], level: String = "journal") throws -> Log {
        let ids = days.indices.map { "6F9619FF-8B86-4011-B42D-00CF4FC9640\($0 + 1)" }
        let sessions = zip(ids, days).map { session($0, $1) }, entries = zip(ids, days).enumerated().map { entry($0 + 1, in: $1.0, on: $1.1, squat, [set(100, 5)]) }
        let plans = planned.enumerated().map { #"{"id":"00000000-0000-0000-0002-00000000000\#($0 + 1)","planned_on":"\#($1)","kind":"run","title":"","notes":"","routine_id":null,"run_kind":"easy","distance_m":5000,"duration_s":null,"source":"self","status":"planned","steps":[],"created_at":"2026-12-01T10:00:00Z","updated_at":"2026-12-01T10:00:00Z"}"# }
        let more = rest.replacingOccurrences(of: #""profile":null,"runs":[],"planned":[]"#, with: #""profile":{"level":"\#(level)","gym_days":[],"crossfit_days":[],"runs_per_week":0,"weekly_run_m":null,"longest_run_m":null,"goal":"none","goal_on":null,"goal_time_s":null,"watch":"none"},"runs":[],"planned":[\#(plans.joined(separator: ","))]"#)
        return try API.decoder.decode(Log.self, from: Data(#"{"bests":{},\#(more),"exercises":[\#(squat)],"sessions":[\#(sessions.joined(separator: ","))],"entries":[\#(entries.joined(separator: ","))],"results":[]}"#.utf8))
    }

    @Test func aMonthIsWholeWeeks() throws {
        let month = TrainingMonth(try made(["2026-11-30", "2026-12-01", "2026-12-25"]), now: noon)
        #expect(month.month == "2026-12" && month.weeks.count == 5 && month.numbers == [-3, -2, -1, 0, 1])
        #expect(month.weeks.first?.days.first?.day == "2026-11-30" && month.weeks.last?.days.last?.day == "2027-01-03")
        #expect(month.trainedDays == 2) // 30 November is shown, and does not count
    }

    @Test(arguments: [(-1, "2026-11", 6, "2026-10-26"), (1, "2027-01", 5, "2026-12-28"), (2, "2027-02", 4, "2027-02-01"), (-10, "2026-02", 5, "2026-01-26")])
    func otherMonths(offset: Int, name: String, weeks: Int, monday: String) throws {
        let month = TrainingMonth(try made([]), month: offset, now: noon)
        #expect(month.month == name && month.weeks.count == weeks && month.weeks.first?.days.first?.day == monday)
    }

    @Test(arguments: [("2026-12-01", 0), ("2026-12-31", 0), ("2026-11-30", -1), ("2027-01-03", 1), ("2025-12-25", -12), ("nonsense", 0)])
    func aDayKnowsItsMonth(day: String, offset: Int) { #expect(TrainingMonth.offset(of: day, now: noon) == offset) }

    @Test func theLastDayOfAMonthStaysInIt() throws {
        let last = try #require(calendarDate("2026-12-31")), first = try #require(calendarDate("2026-03-31"))
        #expect(TrainingMonth(try made([]), now: last).month == "2026-12")
        #expect(TrainingMonth(try made([]), month: 1, now: last).month == "2027-01")
        #expect(TrainingMonth(try made([]), month: -1, now: first).month == "2026-02") // not 31 February
    }

    @Test func theMonthsYouCanOpen() throws {
        #expect(try made([]).months(now: noon) == 0...0)
        #expect(try made(["2025-11-03"], planned: ["2027-02-14"]).months(now: noon) == -13...2)
        #expect(try made(["2026-12-01"], planned: ["2027-02-14"], level: "lifts").months(now: noon) == 0...0) // no schedule
    }

    @Test func whatIsComingUp() throws {
        let days = ["2026-12-28", "2026-12-24", "2026-12-25", "2026-12-26"]
        #expect(try made([], planned: days).upcoming(now: noon).map(\.body.plannedOn) == ["2026-12-25", "2026-12-26", "2026-12-28"])
        #expect(try made([], planned: days).upcoming(now: noon, limit: 1).count == 1)
        #expect(try made([], planned: days, level: "lifts").upcoming(now: noon).isEmpty)
    }

    @Test func aSessionInOneLine() throws {
        let id = "6F9619FF-8B86-4011-B42D-00CF4FC964F7", day = "2026-12-21", others = (4...6).map { exercise($0, "Lift \($0)") }
        let entries = [entry(1, in: id, on: day, squat, [set(140, 1, warmup: true), set(100, 5)]), entry(2, in: id, on: day, pullUp, [set(0, 8), set(0, 6)]), entry(3, in: id, on: day, squat, [set(110, 3)])]
        let fran = result(1, #""time_s":272,"rounds":null,"reps":null"#).replacingOccurrences(of: monday, with: id)
        func log(_ entries: [String], _ results: [String]) throws -> Log {
            try API.decoder.decode(Log.self, from: Data(#"{"bests":{},\#(rest),"exercises":[\#(([squat, pullUp] + others).joined(separator: ","))],"sessions":[\#(session(id, day))],"entries":[\#(entries.joined(separator: ","))],"results":[\#(results.joined(separator: ","))]}"#.utf8))
        }
        let uuid = UUID(uuidString: id)!
        #expect(try log(entries, [fran]).headline(of: uuid) == "Back squat 110 kg, Pull-up 8 reps, Fran s1") // the warm-up doesn't count, and a lift is named once
        let more = others.enumerated().map { entry($0 + 4, in: id, on: day, $1, [set(50, 5)]) }
        #expect(try log(entries + more, []).headline(of: uuid) == "Back squat 110 kg, Pull-up 8 reps, Lift 4 50 kg, 2 more")
        #expect(try log([], []).headline(of: uuid) == "")
    }
}
