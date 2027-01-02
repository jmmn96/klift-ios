import Foundation
@testable import KliftKit
import Testing

// `noon` is Friday 25 December 2026
private func run(_ n: Int, _ day: String, _ metres: Int) -> String {
    #"{"id":"00000000-0000-0000-0001-00000000000\#(n)","performed_on":"\#(day)","started_at":null,"distance_m":\#(metres),"duration_s":1800,"kind":"easy","ascent_m":null,"avg_hr":null,"rpe":null,"notes":"","source":"manual","external_id":null,"created_at":"\#(day)T10:00:00Z"}"#
}
private func planned(_ n: Int, _ day: String, _ kind: String = "run", metres: Int = 5000, status: String = "planned") -> String {
    let isRun = kind == "run"
    return #"{"id":"00000000-0000-0000-0002-00000000000\#(n)","planned_on":"\#(day)","kind":"\#(kind)","title":"","notes":"","routine_id":null,"run_kind":\#(isRun ? "\"easy\"" : "null"),"distance_m":\#(isRun ? String(metres) : "null"),"duration_s":null,"source":"klift","status":"\#(status)","steps":[]}"#
}
private func log(runs: [String] = [], planned: [String] = []) throws -> Log {
    let json = logJSON().replacingOccurrences(of: #""runs":[],"planned":[]"#, with: #""runs":[\#(runs.joined(separator: ","))],"planned":[\#(planned.joined(separator: ","))]"#)
    return try API.decoder.decode(Log.self, from: Data(json.utf8))
}

@Suite struct RunWeekTests {
    @Test func showsWhatWasRunPlannedAndMissed() throws {
        let log = try log(runs: [run(1, "2026-12-21", 8_000)], planned: [
            planned(1, "2026-12-21", metres: 8_000), planned(2, "2026-12-23", metres: 6_000), planned(3, "2026-12-26", metres: 5_000), planned(4, "2026-12-27", metres: 14_000, status: "skipped"),
            planned(5, "2026-12-27", "gym"), planned(6, "2026-12-29", metres: 7_000)])
        let week = RunWeek(log, now: noon)
        #expect(week.days.map(\.day).first == "2026-12-21" && week.days.count == 7)
        #expect(week.days.map(\.runs.count) == [1, 0, 0, 0, 0, 0, 0] && week.days.map(\.plans.count) == [0, 0, 1, 0, 0, 1, 0]) // Wednesday was missed
        #expect(week.doneM == 8_000 && week.toDoM == 5_000)
        #expect(RunWeek(log, week: 1, now: noon).days.map(\.plans.count) == [0, 1, 0, 0, 0, 0, 0] && RunWeek(log, week: -1, now: noon).toDoM == 0)
    }

    @Test func aMovingRunIsOnItsNewDayAtOnce() throws {
        let log = try log(planned: [planned(1, "2026-12-23", metres: 6_000), planned(2, "2026-12-26")]), missed = log.planned[0].id
        let week = RunWeek(log, now: noon, moving: [missed: "2026-12-27"])
        #expect(week.days.map(\.plans.count) == [0, 0, 0, 0, 0, 1, 1] && week.days[6].plans[0].id == missed && week.toDoM == 11_000)
    }

    @Test func movesToADayThatIsStillToCome() throws {
        let log = try log(runs: [run(1, "2026-12-25", 8_000)], planned: [planned(1, "2026-12-23"), planned(2, "2026-12-27", "gym"), planned(3, "2026-12-27", status: "skipped")])
        let (missed, gym, skipped) = (log.planned[0], log.planned[1], log.planned[2])
        #expect(!log.canMove(missed, to: "2026-12-24", now: noon) && log.canMove(missed, to: "2026-12-26", now: noon))
        #expect(!log.canMove(missed, to: "2026-12-25", now: noon) && log.canMove(gym, to: "2026-12-25", now: noon)) // you ran today: another run would count as done
        #expect(!log.canMove(gym, to: "2026-12-27", now: noon) && !log.canMove(skipped, to: "2026-12-28", now: noon))
        #expect(log.daysToMove(missed, now: noon) == (1...7).map { calendarDay(noon, addingDays: $0) } && log.daysToMove(gym, now: noon).count == 7)
    }

    // MARK: The week as bars (klift-ios #152)

    @Test func aRunStandsAsHighAsItIsLong() throws {
        let week = RunWeek(try log(runs: [run(1, "2026-12-21", 8_000), run(2, "2026-12-21", 2_000)], planned: [planned(1, "2026-12-26", metres: 500), planned(2, "2026-12-27", metres: 20_000)]), now: noon)
        #expect(week.height(20_000, in: 160, least: 36) == 160 && week.height(8_000, in: 160, least: 36) == 64)
        #expect(week.height(500, in: 160, least: 36) == 36 && week.height(nil, in: 160, least: 36) == 36) // still room for a finger
        #expect(week.days.map(\.label) == ["2 runs", "", "", "", "", "Easy", "Easy"])
        #expect(RunWeek(try log(runs: [run(1, "2026-12-21", 5_000)]), now: noon).height(5_000, in: 160, least: 36) == 80) // 5 km is no big week
        #expect(RunWeek(try log(runs: []), now: noon).height(nil, in: 160, least: 36) == 36)
    }

    @Test func showsADayBeforeYouChooseOne() throws {
        func first(_ runs: [String], _ plans: [String], _ week: Int = 0) throws -> String? { RunWeek(try log(runs: runs, planned: plans), week: week, now: noon).firstDay(now: noon) }
        let monday = run(1, "2026-12-21", 8_000), missed = planned(1, "2026-12-23"), today = planned(2, "2026-12-25"), sunday = planned(3, "2026-12-27")
        #expect(try first([monday], [missed, today, sunday]) == "2026-12-25")
        #expect(try first([monday, run(2, "2026-12-25", 5_000)], [sunday]) == "2026-12-25") // done today
        #expect(try first([monday], [missed, sunday]) == "2026-12-27")
        #expect(try first([monday], [missed]) == "2026-12-21")
        #expect(try first([], [missed]) == "2026-12-23")
        #expect(try first([], []) == nil)
        #expect(try first([], [planned(1, "2026-12-29"), planned(2, "2026-12-31")], 1) == "2026-12-29")
        #expect(try first([run(1, "2026-12-15", 8_000), run(2, "2026-12-19", 8_000)], [], -1) == "2026-12-19")
    }
}
