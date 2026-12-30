import Foundation
import Testing
@testable import KliftKit

/// Adding a lifting day (klift-ios #127). noon is Friday 25 December 2026.
private let friday = "2026-12-25", saturday = "2026-12-26", sunday = "2026-12-27"

private func planned(_ n: Int, _ day: String, _ kind: String, run: String = "easy", title: String = "", for weekly: String? = nil, status: String = "planned") -> String {
    let runKind = kind == "run" ? "\"\(run)\"" : "null", on = weekly.map { "\"\($0)\"" } ?? "null"
    return #"{"id":"00000000-0000-0000-0002-0000000000\#(10 + n)","planned_on":"\#(day)","kind":"\#(kind)","title":"\#(title)","notes":"","routine_id":null,"run_kind":\#(runKind),"distance_m":null,"duration_s":null,"source":"self","status":"\#(status)","steps":[],"weekly_on":\#(on)}"#
}
private func stretching(_ n: Int, _ day: String) -> String { planned(n, day, "other", title: "Stretching") }
private func made(_ plans: [String] = [], level: String = "journal", gym: [Int] = [], entries: [String] = []) throws -> Log {
    let profile = #"{"level":"\#(level)","gym_days":\#(gym),"crossfit_days":[],"runs_per_week":0,"weekly_run_m":null,"longest_run_m":null,"goal":"none","goal_on":null,"goal_time_s":null,"watch":"none"}"#
    let more = rest.replacingOccurrences(of: #""profile":null,"runs":[],"planned":[]"#, with: #""profile":\#(profile),"runs":[],"planned":[\#(plans.joined(separator: ","))]\#(gym.isEmpty ? "" : #","gym_week":[]"#)"#)
    let json = #"{"bests":{},\#(more),"exercises":[\#(squat)],"sessions":[\#(session(monday, friday))],"entries":[\#(entries.joined(separator: ","))],"results":[]}"#
    return try API.decoder.decode(Log.self, from: Data(json.utf8))
}

@Suite struct LiftingDayTests {
    @Test func offeredWhereThereIsNoLifting() throws {
        let log = try made([planned(1, friday, "run"), planned(2, saturday, "gym")])
        #expect(log.canAddLifting(on: friday, now: noon) && log.canAddLifting(on: sunday, now: noon))
        #expect(!log.canAddLifting(on: saturday, now: noon)) // a gym day already
        #expect(!log.canAddLifting(on: "2026-12-24", now: noon)) // over
        #expect(try !made(entries: [entry(1, in: monday, on: friday, squat, [set(100, 5)])]).canAddLifting(on: friday, now: noon))
        #expect(try !made(level: "lifts").canAddLifting(on: friday, now: noon)) // nothing planned ahead for who only lifts
        #expect(try made(level: "lifts", gym: [1]).canAddLifting(on: friday, now: noon))
    }

    @Test func aWeeklyGymDayThatMovedLeavesTheDayFree() throws {
        #expect(try !made(gym: [5]).canAddLifting(on: friday, now: noon))
        #expect(try made([planned(1, saturday, "gym", for: friday)], gym: [5]).canAddLifting(on: friday, now: noon))
        #expect(try made([planned(1, friday, "gym", for: friday, status: "skipped")], gym: [5]).canAddLifting(on: friday, now: noon))
    }

    @Test func startsOnAFreeDayThenOnOneWithAnEasyRun() throws {
        #expect(try made([planned(1, friday, "run"), stretching(2, saturday)]).nextDayForLifting(now: noon) == saturday)
        let full = (0..<7).map { planned($0, calendarDay(noon, addingDays: $0), "run", run: $0 == 2 ? "easy" : "long") }
        #expect(try made(full).nextDayForLifting(now: noon) == sunday)
        #expect(try made((0..<7).map { planned($0, calendarDay(noon, addingDays: $0), "gym") }).nextDayForLifting(now: noon) == nil)
    }

    @Test func todayOffersItUnderARunOrStretching() throws {
        func offers(_ plans: [String]) throws -> Bool { let log = try made(plans); return log.offersLiftingToday(DueMuscles(log, now: noon), now: noon) }
        #expect(try offers([planned(1, friday, "run")]))
        #expect(try offers([stretching(1, friday)]))
        #expect(try !offers([planned(1, friday, "run"), planned(2, friday, "gym")]))
        #expect(try !offers([planned(1, friday, "crossfit")]))
        #expect(try !offers([]))
    }

    /// The run went to Sunday, stretching is on Friday, and lifting is added there: it comes first.
    @Test func theNewGymDayComesBeforeStretching() throws {
        let log = try made([planned(1, sunday, "run"), stretching(2, friday), planned(3, friday, "gym")])
        #expect(log.toDo(on: friday).map(\.body.kind) == [.gym, .other])
        #expect(log.upcoming(now: noon).map(\.body.kind) == [.gym, .other, .run])
        guard case .planned(let first) = log.firstCard(DueMuscles(log, now: noon), now: noon) else { Issue.record("no plan"); return }
        #expect(first.body.kind == .gym && log.alsoToday(DueMuscles(log, now: noon), now: noon).map(\.body.kind) == [.other])
        let day = TrainingMonth(log, month: 0, now: noon).weeks.flatMap(\.days).first { $0.day == friday }
        #expect(day?.planned.map(\.body.kind) == [.gym, .other])
    }
}
