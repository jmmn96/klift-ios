import Foundation
import Testing
@testable import KliftKit

/// noon is Friday 25 December 2026. These tests use Tuesday the 22nd as today, with CrossFit on Monday, Wednesday and Friday.
private let tuesday = noon.addingTimeInterval(-3 * 86_400)
private func run(_ n: Int, _ day: String, _ kind: String, _ metres: Int, steps: String = "", status: String = "planned") -> String {
    #"{"id":"00000000-0000-0000-0002-00000000000\#(n)","planned_on":"\#(day)","kind":"run","title":"T","notes":"","routine_id":null,"run_kind":"\#(kind)","distance_m":\#(metres),"duration_s":null,"pace_fast_s":\#(steps.isEmpty ? "350" : "null"),"pace_slow_s":\#(steps.isEmpty ? "380" : "null"),"source":"klift","status":"\#(status)","steps":[\#(steps)],"created_at":"\#(day)T10:00:00Z"}"#
}
private let hardSteps = #"{"block":1,"repeats":1,"kind":"warmup","distance_m":1500,"duration_s":null,"pace_fast_s":350,"pace_slow_s":380},{"block":2,"repeats":1,"kind":"work","distance_m":4500,"duration_s":null,"pace_fast_s":300,"pace_slow_s":310}"#
private func plans(_ planned: [String], entries: [String] = [], results: [String] = [], exercises: [String] = []) throws -> Log {
    let profile = #"{"level":"runs","gym_days":[],"crossfit_days":[1,3,5],"runs_per_week":3,"goal":"half","goal_on":null,"watch":"none"}"#
    var json = logJSON(entries, results: results).replacingOccurrences(of: #""profile":null,"runs":[],"planned":[]"#, with: #""profile":\#(profile),"runs":[],"planned":[\#(planned.joined(separator: ","))]"#)
    if !exercises.isEmpty { json = json.replacingOccurrences(of: #""exercises":["#, with: #""exercises":[\#(exercises.joined(separator: ",")),"#) }
    return try API.decoder.decode(Log.self, from: Data(json.utf8))
}
private func me(_ change: (inout CheckIn) -> Void) -> CheckIn { var c = CheckIn(); c.usualSleep = 7.4; c.sleep = 7.4; change(&c); return c }

@Suite struct CheckInTests {
    let hard = run(1, "2026-12-22", "tempo", 7000, steps: hardSteps), long = run(1, "2026-12-22", "long", 16_000), easy = run(1, "2026-12-22", "easy", 6000)
    let saturday = run(2, "2026-12-26", "long", 16_000)

    func advice(_ today: String, _ others: [String] = [], _ me: CheckIn) throws -> Advice {
        let log = try plans([today] + others)
        return log.advice(for: log.planned[0], me, now: tuesday)
    }

    /// Today asks once for each run and day (#111).
    @Test func asksOnce() throws {
        let log = try plans([easy, run(2, "2026-12-22", "easy", 4000)]), first = log.planned[0], second = log.planned[1]
        var checked = CheckedIn()
        #expect(!checked.has(first))
        checked.add(first)
        #expect(checked.has(first) && !checked.has(second))
        checked.add(second)
        #expect(checked.has(first) && checked.has(second))
        #expect(try JSONDecoder().decode(CheckedIn.self, from: JSONEncoder().encode(checked)) == checked) // after the app was closed
        checked.remove(first)
        #expect(!checked.has(first) && checked.has(second))
        // The same run on the next day is a new question, and yesterday's answers go
        let moved = try plans([run(1, "2026-12-23", "easy", 6000)]).planned[0]
        checked.add(first)
        #expect(!checked.has(moved))
        checked.add(moved)
        #expect(checked.has(moved) && !checked.has(first))
    }

    /// The mornings of the experiment (helpers/coach.swift), as far as rules can know them. "move" is not possible here: with a long run on
    /// Saturday and CrossFit on Wednesday and Friday, Thursday and Sunday are the free days, and Thursday has a run.
    @Test func theTwentyMornings() throws {
        let thursday = run(3, "2026-12-24", "easy", 5000), week = [thursday, saturday]
        #expect(try advice(hard, week, me { _ in }).change == .keep)
        #expect(try advice(long, [thursday], me { $0.sleep = 7.9 }).change == .keep)
        #expect(try advice(easy, week, me { $0.sleep = 5.9 }).change == .keep)                                   // one short night, easy run
        #expect(try advice(hard, week, me { $0.sleep = 5.2 }).change == .easier(7000))
        #expect(try advice(long, week, me { $0.sleep = 4.1 }).change == .shorter(11_200))
        #expect(try advice(hard, week, me { $0.legs = .heavy; $0.soreness = .some }).change == .easier(7000))
        #expect(try advice(easy, week, me { $0.legs = .heavy; $0.soreness = .some }).change == .keep)
        #expect(try advice(hard, week, me { $0.legs = .light }).change == .keep)
        #expect(try advice(long, week, me { $0.soreness = .very; $0.legs = .medium }).change == .shorter(11_200))
        #expect(try advice(easy, week, me { $0.soreness = .very }).change == .shorter(4200))
        #expect(try advice(hard, week, me { $0.sleep = 4.8; $0.soreness = .very; $0.legs = .heavy }).change == .rest)
        #expect(try advice(easy, week, me { $0.minutes = 30 }).change == .shorter(4700))                         // 30 minutes at 6:20
        #expect(try advice(easy, week, me { $0.minutes = 60 }).change == .keep)
    }

    @Test func painAndIllnessAlwaysMeanRest() throws {
        for run in [hard, long, easy, run(1, "2026-12-22", "race", 10_000)] {
            for ill in [true, false] {
                let advice = try advice(run, [], me { $0.isIll = ill; $0.hasPain = !ill; $0.sleep = 9 })
                #expect(advice.change == .rest && !advice.others.contains(.keep))
            }
        }
    }

    @Test func movesToAFreeDayWithADayBetween() throws {
        // Thursday is free, and Friday has CrossFit but no run: the hard run fits there
        #expect(try advice(hard, [saturday], me { $0.legs = .heavy }).change == .move("2026-12-24"))
        #expect(try advice(hard, [run(2, "2026-12-25", "long", 16_000)], me { $0.legs = .heavy }).change == .move("2026-12-27")) // not next to Friday's
        // an easy run may go on a CrossFit day
        #expect(try advice(easy, [], me { $0.isIll = true }).others == [.move("2026-12-23")])
        // not with a race in five days, and not into the next week
        #expect(try advice(hard, [run(2, "2026-12-27", "race", 10_000)], me { $0.legs = .heavy }).change == .easier(7000))
        let sunday = noon.addingTimeInterval(2 * 86_400), log = try plans([run(1, "2026-12-27", "long", 16_000)])
        #expect(log.advice(for: log.planned[0], me { $0.soreness = .very }, now: sunday).change == .shorter(11_200))
    }

    @Test func neverLongerFasterOrHarder() throws {
        for today in [hard, long, easy] {
            let log = try plans([today, saturday]), body = log.planned[0].body
            for sore in Soreness.allCases { for legs in LegLoad.allCases { for sleep in [4.0, 5.5, 7.4] { for tired in [true, false] { for minutes in [nil, 5, 20, 45] as [Int?] {
                let advice = log.advice(for: log.planned[0], me { $0.soreness = sore; $0.legs = legs; $0.sleep = sleep; $0.isTired = tired; $0.minutes = minutes }, now: tuesday)
                for change in [advice.change] + advice.others {
                    let after = body.after(change)
                    #expect((after.distanceM ?? 0) <= (body.distanceM ?? 0) && !(after.isHard && !body.isHard))
                    #expect((after.paceFastS ?? 999) >= (body.paceFastS ?? 350))
                    #expect(after.plannedOn >= body.plannedOn && after.plannedOn <= "2026-12-27")
                }
                #expect(!advice.why.isEmpty && !advice.others.contains(advice.change))
            } } } } }
        }
    }

    @Test func anEasierRunHasTheEasyPace() throws {
        let body = try plans([hard]).planned[0].body, after = body.after(.easier(7000))
        #expect(after.name == "Easy run 7 km" && after.pace == "5:50–6:20 /km" && after.steps.isEmpty && after.status == "planned")
        #expect(body.after(.rest).status == "skipped" && body.after(.move("2026-12-24")).steps.count == 2 && body.after(.keep) == body)
    }

    @Test func heavyIsAgainstYourOwnLegDays() throws {
        let legs = exercise(11, "Leg press", "machine", primary: ["quads"]), arms = exercise(12, "Curl", "dumbbell", primary: ["biceps"])
        func day(_ n: Int, _ day: String, _ lift: String, _ sets: Int, rpe: String = "null") -> String { entry(n, in: monday, on: day, lift, Array(repeating: set(100, 5, rpe: rpe), count: sets)) }
        func load(_ entries: [String], results: [String] = []) throws -> LegLoad { try plans([], entries: entries, results: results, exercises: [legs, arms]).legLoad(now: tuesday) }
        let usual = [day(1, "2026-12-01", legs, 8), day(2, "2026-12-08", legs, 8), day(3, "2026-12-15", legs, 8)]
        #expect(try load(usual) == .none)
        #expect(try load(usual + [day(4, "2026-12-21", legs, 10)]) == .heavy && load(usual + [day(4, "2026-12-21", legs, 8)]) == .medium && load(usual + [day(4, "2026-12-21", legs, 4)]) == .light)
        #expect(try load(usual + [day(4, "2026-12-21", legs, 3, rpe: "9")]) == .heavy)
        #expect(try load(usual + [day(4, "2026-12-21", arms, 20, rpe: "9")]) == .none)
        #expect(try load([day(4, "2026-12-21", legs, 10)]) == .heavy && load([day(4, "2026-12-21", legs, 5)]) == .medium) // not enough leg days to compare with
        let wod = result(1, #""time_s":272,"rounds":null,"reps":null"#).replacing(#/"performed_on":"[0-9-]+"/#, with: #""performed_on":"2026-12-21""#)
        #expect(try load([], results: [wod]) == .medium && load(usual + [day(4, "2026-12-21", legs, 10)], results: [wod]) == .heavy)
    }
}

@Suite struct SleepTests {
    var utc: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = .gmt; return c }
    func night(_ back: Int, from: Double, hours: Double) -> DateInterval { // from: hours after midnight, UTC
        let midnight = utc.startOfDay(for: noon).addingTimeInterval(Double(-back) * 86_400)
        return DateInterval(start: midnight.addingTimeInterval(from * 3600), duration: hours * 3600)
    }

    @Test func countsANightOnceAndComparesItWithYourOwn() {
        let before = (1...7).map { night($0, from: -1, hours: 7.5) }
        let nights = SleepNights(asleep: before + [night(0, from: 0, hours: 3), night(0, from: 3.5, hours: 2), night(0, from: 1, hours: 2)], now: noon, calendar: utc)
        #expect(nights.last == 5 && abs((nights.usual ?? 0) - 7.5) < 0.001) // awake for half an hour, and a second watch
        #expect(SleepNights(asleep: [night(0, from: 13, hours: 0.5)], now: noon, calendar: utc).last == nil)
        #expect(SleepNights(asleep: Array(before.prefix(4)), now: noon, calendar: utc) == SleepNights(asleep: [], now: noon, calendar: utc)) // too few to know what is usual
    }

    @Test func theModelAddsButNeverTakesAway() {
        var me = CheckIn()
        me.hasPain = true
        me.soreness = .very
        me.add(Feeling(hasPain: false, isIll: false, isTired: true, soreness: .some, minutes: 30), from: "give me 30 km")
        #expect(me.hasPain && me.soreness == .very && me.isTired && me.minutes == nil)
        me.add(Feeling(hasPain: false, isIll: false, isTired: false, soreness: nil, minutes: 45), from: "solo tengo 45 minutos")
        #expect(me.minutes == 45 && me.isTired)
    }
}
