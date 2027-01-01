import Foundation
import Testing
@testable import KliftKit

/// Today is Tuesday 22 December 2026, with a WOD on Monday, Wednesday and Friday unless a test says otherwise.
private let tuesday = noon.addingTimeInterval(-3 * 86_400)
private func id(_ n: Int) -> String { "00000000-0000-0000-0002-" + String(format: "%012d", n) }
private func plan(_ n: Int, _ day: String, _ kind: String, _ metres: Int, title: String = "", steps: String = "", source: String = "klift", status: String = "planned") -> String {
    let pace = steps.isEmpty ? ("350", "380") : ("null", "null")
    return #"{"id":"\#(id(n))","planned_on":"\#(day)","kind":"run","title":"\#(title)","notes":"","routine_id":null,"run_kind":"\#(kind)","distance_m":\#(metres),"duration_s":null,"pace_fast_s":\#(pace.0),"pace_slow_s":\#(pace.1),"source":"\#(source)","status":"\#(status)","steps":[\#(steps)],"created_at":"\#(day)T10:00:00Z"}"#
}
private func ran(_ n: Int, _ day: String, _ metres: Int) -> String {
    #"{"id":"\#(id(900 + n))","performed_on":"\#(day)","started_at":null,"distance_m":\#(metres),"duration_s":3000,"kind":"easy","ascent_m":null,"avg_hr":null,"rpe":null,"notes":"","source":"manual","external_id":null,"created_at":"\#(day)T10:00:00Z"}"#
}
private let raceFinish = #"{"block":1,"repeats":1,"kind":"work","distance_m":12000,"duration_s":null,"pace_fast_s":350,"pace_slow_s":380},{"block":2,"repeats":1,"kind":"work","distance_m":3000,"duration_s":null,"pace_fast_s":310,"pace_slow_s":320}"#
private let tempoSteps = #"{"block":1,"repeats":1,"kind":"warmup","distance_m":1500,"duration_s":null,"pace_fast_s":350,"pace_slow_s":380},{"block":2,"repeats":1,"kind":"work","distance_m":5500,"duration_s":null,"pace_fast_s":300,"pace_slow_s":310}"#
/// A run four weeks ago, so that the log counts and not the answers.
private let old = ran(0, "2026-11-25", 5000)

private func schedule(_ planned: [String], runs: [String] = [old], wods: String = "1,3,5", longest: String = "null", weekly: String = "null") throws -> Log {
    let profile = #"{"level":"runs","gym_days":[],"crossfit_days":[\#(wods)],"runs_per_week":3,"weekly_run_m":\#(weekly),"longest_run_m":\#(longest),"goal":"half","goal_on":null,"watch":"none"}"#
    let json = logJSON().replacingOccurrences(of: #""profile":null,"runs":[],"planned":[]"#, with: #""profile":\#(profile),"runs":[\#(runs.joined(separator: ","))],"planned":[\#(planned.joined(separator: ","))]"#)
    return try API.decoder.decode(Log.self, from: Data(json.utf8))
}
private var tired: CheckIn { var me = CheckIn(); me.isTired = true; return me }

@Suite struct NextRunsTests {
    /// What follows when today's run, the first of the plan, is skipped.
    private func next(_ log: Log, _ change: RunChange = .rest, _ me: CheckIn = tired) -> [NextRun] { log.nextRuns(after: change, of: log.planned[0], me, now: tuesday) }
    private let today = plan(1, "2026-12-22", "easy", 6000)

    @Test func aHardRunTomorrowWaitsForAFreeDay() throws {
        let tempo = plan(2, "2026-12-23", "tempo", 7000, title: "Tempo 5.5 km", steps: tempoSteps)
        let moved = try next(schedule([today, tempo]))
        #expect(moved.map(\.change) == [.move("2026-12-24")] && moved[0].after.steps.count == 2 && moved[0].after.title == "Tempo 5.5 km")
        // No day without a WOD left: an easy run on its own day
        let eased = try next(schedule([today, tempo], wods: "1,2,3,4,5,6,7"))
        #expect(eased.map(\.change) == [.easier(7000)] && eased[0].after.runKind == .easy && eased[0].after.steps.isEmpty && eased[0].after.plannedOn == "2026-12-23")
        // Also when today's run is only shorter; not when the only reason is the time there is, and not for a hard run later in the week
        #expect(try next(schedule([today, tempo]), .shorter(4200)).count == 1)
        var short = CheckIn()
        short.minutes = 20
        #expect(try next(schedule([today, tempo]), .shorter(3000), short).isEmpty)
        #expect(try next(schedule([today, plan(2, "2026-12-24", "tempo", 7000, steps: tempoSteps)])).isEmpty)
    }

    @Test func aBadNightCountsAsTired() throws {
        let log = try schedule([today, plan(2, "2026-12-23", "tempo", 7000, steps: tempoSteps)])
        for change in [{ $0.sleep = 4.5 }, { $0.sleep = 5.8 }, { $0.soreness = .very }, { $0.isIll = true }, { $0.hasPain = true }] as [(inout CheckIn) -> Void] {
            var me = CheckIn()
            change(&me)
            #expect(next(log, .rest, me).count == 1)
        }
    }

    /// On Sunday there is no day left this week, but a run on Monday has its own week.
    @Test func fromSundayToMonday() throws {
        let log = try schedule([plan(1, "2026-12-27", "easy", 6000), plan(2, "2026-12-28", "intervals", 6000, steps: tempoSteps)])
        #expect(log.nextRuns(after: .rest, of: log.planned[0], tired, now: noon.addingTimeInterval(2 * 86_400)).map(\.change) == [.move("2026-12-29")])
    }

    @Test func longRunsGrowFromWhatYouRun() throws {
        let before = (1...3).map { ran($0, "2026-12-\(String(format: "%02d", $0 * 5))", 14_000) }
        let week = [plan(1, "2026-12-22", "long", 15_000), plan(2, "2026-12-29", "long", 16_000, title: "Long run 16 km"), plan(3, "2027-01-05", "long", 17_000), plan(4, "2027-01-12", "long", 12_000)]
        // 14 km is the longest: 7% more is 14.98, then 15.5
        #expect(try next(schedule(week, runs: [old] + before)).map(\.change) == [.shorter(14_500), .shorter(15_500)])
        #expect(try next(schedule(week, runs: [old] + before))[0].after.title == "Long run 14.5 km")
        // Someone who ran 16 km two weeks ago didn't need today's run for it
        #expect(try next(schedule(week, runs: [old, ran(1, "2026-12-08", 16_000)])).isEmpty)
        // A longer part of today's run takes less off
        #expect(try next(schedule(week, runs: [old] + before), .shorter(14_500)).map(\.change) == [.shorter(15_500), .shorter(16_500)])
    }

    @Test func theRacePaceAtTheEndStays() throws {
        let before = ran(1, "2026-12-15", 13_000)
        let log = try schedule([plan(1, "2026-12-22", "long", 14_000), plan(2, "2026-12-29", "long", 15_000, title: "Long run 15 km, last 3 at race pace", steps: raceFinish)], runs: [old, before])
        let run = try #require(next(log).first).after
        #expect(run.distanceM == 13_500 && run.title == "Long run 13.5 km, last 3 at race pace" && run.steps.map(\.distanceM) == [10_500, 3000])
    }

    @Test func nextWeekGetsLighterButNotTheWeeksAfter() throws {
        // 20 km a week, 22 this week and 24 in the next: without 6 km of today it can be 22
        let before = (0..<3).flatMap { w in [ran(w * 2, "2026-12-\(String(format: "%02d", 1 + w * 7))", 10_000), ran(w * 2 + 1, "2026-12-\(String(format: "%02d", 3 + w * 7))", 10_000)] }
        let plans = [today, plan(2, "2026-12-26", "long", 10_000), plan(3, "2026-12-24", "easy", 6000), plan(4, "2026-12-29", "easy", 7000), plan(5, "2026-12-31", "easy", 7000), plan(6, "2027-01-02", "long", 10_000), plan(7, "2027-01-05", "easy", 9000)]
        #expect(try next(schedule(plans, runs: [old] + before)).map(\.change) == [.shorter(6000), .shorter(6000)])
        // Never more than 30% off an easy run
        let one = try next(schedule([plan(1, "2026-12-22", "easy", 9000), plan(2, "2026-12-24", "easy", 8000), plan(3, "2026-12-29", "easy", 9500), plan(4, "2027-01-02", "long", 8500)], runs: [old, ran(1, "2026-12-16", 10_000)]))
        #expect(one.map(\.change) == [.shorter(6500)])
    }

    /// Before the log goes back three weeks, your answers say what you run.
    @Test func yourAnswersCountAtTheStart() throws {
        let plans = [plan(1, "2026-12-22", "long", 10_000), plan(2, "2026-12-29", "long", 10_500)]
        #expect(try next(schedule(plans, runs: [], longest: "10000", weekly: "25000")).isEmpty)
        #expect(try next(schedule(plans, runs: [], longest: "9000", weekly: "25000")).map(\.change) == [.shorter(9500)])
    }

    @Test func racesAndYourOwnRunsStay() throws {
        let plans = [plan(1, "2026-12-22", "long", 15_000), plan(2, "2026-12-23", "tempo", 7000, source: "self"), plan(3, "2026-12-29", "long", 16_000, source: "self"), plan(4, "2027-01-03", "race", 21_100)]
        #expect(try next(schedule(plans)).isEmpty)
        // A race you don't run was never part of the training
        #expect(try next(schedule([plan(1, "2026-12-22", "race", 21_100), plan(2, "2026-12-29", "long", 16_000)])).isEmpty)
    }

    @Test func aRunThatIsKeptOrMovedChangesNothing() throws {
        let log = try schedule([plan(1, "2026-12-22", "long", 15_000), plan(2, "2026-12-23", "tempo", 7000, steps: tempoSteps), plan(3, "2026-12-29", "long", 16_000)])
        #expect(next(log, .keep).isEmpty && next(log, .move("2026-12-27")).isEmpty && !next(log, .rest).isEmpty)
    }

    /// Over many weeks and ways to change today: nothing longer, faster, harder or earlier.
    @Test func neverLongerFasterHarderOrEarlier() throws {
        for (first, growth) in [(4000, 1.1), (9000, 1.1), (14_000, 1.07)] {
            var plans: [String] = [], long = Double(first)
            for week in 0..<8 {
                let monday = calendarDate("2026-12-21")!, metres = Int(long) / 100 * 100
                for (n, (day, kind, share)) in [(1, "easy", 0.5), (2, "tempo", 0.5), (5, "long", 1.0)].enumerated() {
                    plans.append(plan(1 + week * 3 + n, calendarDay(monday, addingDays: week * 7 + day), kind, Int(Double(metres) * share) / 100 * 100, steps: kind == "tempo" ? tempoSteps : ""))
                }
                long *= week % 4 == 2 ? 0.75 : week % 4 == 3 ? growth / 0.75 : growth
            }
            for base in [nil, first / 2, first] as [Int?] {
                let log = try schedule(plans, runs: [old] + (base.map { [ran(1, "2026-12-19", $0)] } ?? []))
                for index in [0, 2] {
                    let workout = log.planned[index], now = calendarDate(workout.body.plannedOn)!, metres = workout.body.distanceM!
                    for change in [.rest, .shorter(metres * 7 / 10), .easier(metres)] as [RunChange] {
                        for run in log.nextRuns(after: change, of: workout, tired, now: now) {
                            let (was, now) = (run.before.body, run.after)
                            #expect(now.distanceM! <= was.distanceM! && now.distanceM! > 0 && now.plannedOn >= was.plannedOn && !(now.isHard && !was.isHard))
                            #expect((now.paceFastS ?? 999) >= (was.paceFastS ?? 350) && now != was)
                            #expect(now.steps.isEmpty || now.steps.reduce(0) { $0 + ($1.distanceM ?? 0) } == was.steps.reduce(0) { $0 + ($1.distanceM ?? 0) } - was.distanceM! + now.distanceM!)
                        }
                    }
                }
            }
        }
    }
}
