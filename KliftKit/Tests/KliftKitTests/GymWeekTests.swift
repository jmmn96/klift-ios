import Foundation
import Testing
@testable import KliftKit

/// Gym days that repeat every week (klift ADR 0056). noon is Friday 25 December 2026.
private let legs = "00000000-0000-0000-0005-000000000001", push = "00000000-0000-0000-0005-000000000002"
private let routines = [(legs, "Legs"), (push, "Push")].map { #"{"id":"\#($0)","name":"\#($1)","items":[{"exercise_id":1,"wod_id":null,"sets":[]}]}"# }.joined(separator: ",")

private func planned(_ n: Int, _ day: String, _ kind: String = "gym", for weekly: String? = nil, title: String = "", runKind: String = "easy", status: String = "planned") -> String {
    let run = kind == "run" ? "\"\(runKind)\"" : "null", on = weekly.map { "\"\($0)\"" } ?? "null"
    return #"{"id":"00000000-0000-0000-0002-00000000000\#(n)","planned_on":"\#(day)","kind":"\#(kind)","title":"\#(title)","notes":"","routine_id":null,"run_kind":\#(run),"distance_m":null,"duration_s":null,"source":"self","status":"\#(status)","steps":[],"weekly_on":\#(on)}"#
}

private func week(_ days: [(Int, String?)], source: String = "self", since: String = "2026-12-01") -> String {
    "[" + days.map { #"{"weekday":\#($0),"routine_id":\#($1.map { "\"\($0)\"" } ?? "null"),"source":"\#(source)","starts_on":"\#(since)"}"# }.joined(separator: ",") + "]"
}

private func made(_ planned: [String] = [], gym: [Int] = [1, 3], crossfit: [Int] = [], gymWeek: String? = week([(1, legs), (3, nil), (6, push)]), level: String = "runs", entries: [String] = [], sets: String = "[]") throws -> Log {
    let profile = #"{"level":"\#(level)","gym_days":\#(gym),"crossfit_days":\#(crossfit),"runs_per_week":0,"weekly_run_m":null,"longest_run_m":null,"goal":"none","goal_on":null,"goal_time_s":null,"watch":"none"}"#
    let more = rest.replacingOccurrences(of: #""profile":null,"runs":[],"planned":[]"#, with: #""profile":\#(profile),"runs":[],"planned":[\#(planned.joined(separator: ","))]\#(gymWeek.map { ",\"gym_week\":\($0)" } ?? "")"#)
        .replacingOccurrences(of: #""routines":[]"#, with: #""routines":[\#(routines.replacingOccurrences(of: #""sets":[]"#, with: #""sets":\#(sets)"#))]"#)
    return try API.decoder.decode(Log.self, from: Data(#"{"bests":{},\#(more),"exercises":[\#(lift)],"sessions":[\#(session(early, "2026-12-10", title: "Old"))],"entries":[\#(entries.joined(separator: ","))],"results":[]}"#.utf8))
}
private let early = "6F9619FF-8B86-4011-B42D-00CF4FC964E1"
private let lift = exercise(1, "Back squat", primary: ["quads"])

private func text(_ workouts: [PlannedWorkout]) -> [String] { workouts.map { "\($0.body.plannedOn.suffix(5)) \($0.body.name)" } }

@Suite struct GymWeekTests {
    @Test func gymDaysRepeatEveryWeek() throws {
        let log = try made()
        #expect(text(log.upcoming(now: noon)) == ["12-28 Legs", "12-30 Gym", "01-04 Legs", "01-06 Gym", "01-11 Legs", "01-13 Gym", "01-18 Legs", "01-20 Gym"]) // Saturday has a routine but is no gym day
        #expect(log.toDo(on: "2027-06-07").map(\.body.name) == ["Legs"] && log.nextGym(now: noon)?.body.plannedOn == "2026-12-28")
        #expect(log.nextPlanned(now: noon)?.day == "2026-12-28" && log.months(now: noon) == 0...1)
        #expect(log.toDo(on: "2026-12-28")[0].id == log.toDo(on: "2026-12-28")[0].id && log.toDo(on: "2026-12-28")[0].id != log.toDo(on: "2026-12-30")[0].id)
        let days = TrainingWeek(log, now: noon).days
        #expect(days.allSatisfy { $0.planned.isEmpty }) // Monday and Wednesday of this week are over: nobody knows if they were planned then
        #expect(TrainingWeek(log, week: 1, now: noon).days.map(\.planned.count) == [1, 0, 1, 0, 0, 0, 0])
    }

    @Test func oneDateCanBeDifferent() throws {
        let log = try made([planned(1, "2026-12-29", for: "2026-12-28", title: "Legs"), planned(2, "2026-12-30", for: "2026-12-30", status: "skipped"), planned(3, "2027-01-04", title: "Heavy singles")])
        #expect(text(Array(log.upcoming(now: noon).prefix(4))) == ["12-29 Legs", "01-04 Heavy singles", "01-06 Gym", "01-11 Legs"]) // moved, skipped, and one of your own
        #expect(log.skipped(on: "2026-12-30").count == 1 && log.skipped(on: "2026-12-28").isEmpty)
        #expect(!log.toDo(on: "2026-12-29")[0].isWeekly && log.toDo(on: "2027-01-11")[0].isWeekly)
        // moved to a day that is a gym day too: both stay
        #expect(try text(made([planned(1, "2026-12-30", for: "2026-12-28", title: "Legs")]).toDo(on: "2026-12-30")) == ["12-30 Legs", "12-30 Gym"])
    }

    @Test func crossFitDaysToo() throws {
        let log = try made([planned(1, "2026-12-28", "crossfit", for: "2026-12-28", status: "skipped")], crossfit: [1, 2])
        #expect(text(Array(log.upcoming(now: noon).prefix(3))) == ["12-28 Legs", "12-29 CrossFit", "12-30 Gym"])
    }

    @Test func whoOnlyLiftsHasGymDaysButNoRuns() throws {
        let log = try made([planned(1, "2026-12-26", "run")], level: "lifts")
        #expect(!log.showsRuns && log.hasSchedule && log.nextPlanned(now: noon)?.day == "2026-12-28")
        #expect(text(Array(log.upcoming(now: noon).prefix(1))) == ["12-28 Legs"] && log.toDo(on: "2026-12-26").isEmpty)
        #expect(try !made(gym: [], level: "lifts").hasSchedule)
    }

    @Test func anOlderServerHasNone() throws {
        let log = try made(gymWeek: nil)
        #expect(!log.hasGymWeek && log.upcoming(now: noon).isEmpty)
    }

    /// Legs before an easy run, and a long or hard run before everything (klift ADR 0064). Monday has the routine Legs: a squat without planned sets is 3 sets.
    @Test func legsGoBeforeAnEasyRun() throws {
        let day = "2026-12-28"
        func order(_ runKind: String, sets: String = #"[{"sets":4,"reps":5,"weight_kg":null,"is_warmup":false}]"#) throws -> [String] {
            let log = try made([planned(1, day, "run", title: "Run", runKind: runKind)], sets: sets)
            #expect(text(log.upcoming(now: noon)).prefix(2).map { String($0.dropFirst(6)) } == log.toDo(on: day).map(\.body.name)) // the Calendar says the same
            return log.toDo(on: day).map(\.body.name)
        }
        #expect(try order("easy") == ["Legs", "Run"])
        for kind in ["long", "tempo", "intervals", "race"] { #expect(try order(kind) == ["Run", "Legs"], "\(kind)") }
        #expect(try order("easy", sets: "[]") == ["Run", "Legs"]) // 3 sets: hardly a leg day
        #expect(try order("easy", sets: #"[{"sets":5,"reps":5,"weight_kg":null,"is_warmup":true},{"sets":3,"reps":5,"weight_kg":null,"is_warmup":false}]"#) == ["Run", "Legs"]) // warm-ups don't count
        // a gym day without a routine, or a WOD, stays where it was
        #expect(try made([planned(1, "2026-12-30", "run", title: "Run")]).toDo(on: "2026-12-30").map(\.body.name) == ["Run", "Gym"])
    }

    @Test func todayStartsWithIt() throws {
        func first(_ log: Log) -> String {
            switch log.firstCard(DueMuscles(log, now: noon), now: noon) {
            case .planned(let plan): "planned \(plan.body.name)"
            case .suggestion(let suggestion): "suggestion \(suggestion.name)"
            case .done: "done"
            default: "other"
            }
        }
        let old = entry(1, in: early, on: "2026-12-10", lift, [set(100, 5)])
        #expect(try first(made(gym: [5], gymWeek: week([(5, legs)]), entries: [old])) == "planned Legs")
        #expect(try first(made(gym: [5], gymWeek: week([]), entries: [old])) .hasPrefix("suggestion")) // no routine for today: what is due
        #expect(try first(made(gym: [5], gymWeek: week([]))) == "planned Gym")
        #expect(try made(gym: [5], entries: [entry(1, in: early, on: "2026-12-25", lift, [set(100, 5)])]).toDoToday(now: noon).isEmpty) // trained
    }

    @Test func anotherRoutineForOneDate() throws {
        let log = try made()
        var body = log.toDo(on: "2026-12-28")[0].body
        body.choose(log.routines[1], in: log)
        #expect(body.name == "Push" && body.routineId == log.routines[1].id && body.weeklyOn == "2026-12-28")
        body.title = "Heavy"
        body.choose(nil, in: log)
        #expect(body.name == "Heavy" && body.routineId == nil)
        let sent = try #require(JSONSerialization.jsonObject(with: API.encoder.encode(body.checked())) as? [String: Any])
        #expect(sent["weekly_on"] as? String == "2026-12-28")
        body.kind = .run
        #expect(try body.checked().weeklyOn == nil)
    }

    @Test func fourWeeksAreOver() throws {
        func wants(_ source: String, _ since: String) throws -> Bool {
            let json = String(data: try API.encoder.encode(made(gymWeek: week([(1, legs)], source: source, since: since))), encoding: .utf8)!
            let groups = #""routine_groups":[{"key":"legs","name":"Legs","muscles":[],"picks":[]}]"#
            return try API.decoder.decode(Log.self, from: Data(json.replacingOccurrences(of: #""routine_groups":[]"#, with: groups).utf8)).wantsNewGymWeek(now: noon)
        }
        #expect(try wants("klift", "2026-11-27") && !wants("klift", "2026-11-28") && !wants("self", "2026-11-01"))
    }

    @Test func aRunPlanLeavesTheGymDays() throws {
        var log = try made([planned(1, "2026-12-29", for: "2026-12-28").replacingOccurrences(of: "\"self\"", with: "\"klift\"")])
        log.accept([], from: "2026-12-25")
        #expect(log.planned.count == 1)
    }
}

/// The routines Klift makes for a week, with the real list of the server.
@Suite struct GymWeekMakerTests {
    private let maker = RoutineMakerTests()
    private func plan(_ days: Set<Int>, _ log: Log, minutes: Int = 60, setup: RoutineMaker.Setup = .gym, isNew: Bool = false) -> GymWeekPlan {
        GymWeekPlan(days, .init(minutes: minutes, setup: setup, isNew: isNew), log: log, now: noon)
    }

    @Test func moreDaysAreDividedMore() throws {
        let log = try maker.log()
        func names(_ days: Set<Int>) -> [String] { plan(days, log).days.map { "\($0.weekday) \($0.name)" } }
        #expect(names([]) == [] && names([4]) == ["4 Full body"])
        #expect(names([1, 3, 5]) == ["1 Full body A", "3 Full body B", "5 Full body C"])
        #expect(names([1, 2, 4, 5]) == ["1 Upper body A", "2 Lower body A", "4 Upper body B", "5 Lower body B"])
        #expect(names([1, 2, 3, 5, 6]) == ["1 Upper body", "2 Lower body", "3 Chest and shoulders", "5 Back and arms", "6 Legs and core"])
        #expect(names(Set(1...7)) == ["1 Chest and shoulders A", "2 Back and arms A", "3 Legs and core A", "4 Chest and shoulders B", "5 Back and arms B", "6 Legs and core B", "7 "])
    }

    @Test(arguments: 1...6, RoutineMaker.times)
    func theLimitsHoldForEveryWeek(count: Int, minutes: Int) throws {
        let log = try maker.log()
        for setup in RoutineMaker.Setup.allCases {
            for isNew in [false, true] {
                let week = plan(Set(1...count), log, minutes: minutes, setup: setup, isNew: isNew), what = "\(count) \(minutes) \(setup) \(isNew)"
                #expect(week.days.map(\.weekday) == Array(1...count), "\(what)")
                for day in week.days {
                    for choice in day.choices {
                        #expect(choice.routine.minutes <= minutes + 2 && !choice.routine.items.isEmpty, "\(what)")
                        var sets: [Muscle: Double] = [:]
                        for item in choice.routine.items { for (muscle, count) in item.work { sets[muscle, default: 0] += count } }
                        #expect(sets.values.allSatisfy { $0 <= 11 }, "\(what)")
                    }
                }
                #expect(Set(week.days.map(\.name)).count == count || setup != .gym, "\(what)")
                #expect(week.sets.values.allSatisfy { $0 <= 30 }, "\(what) \(week.sets.filter { $0.value > 30 })")
            }
        }
    }

    @Test func everyBigMuscleGetsWork() throws {
        let log = try maker.log()
        for count in 2...6 {
            let sets = plan(Set(1...count), log).sets
            for muscle in [Muscle.quads, .hamstrings, .glutes, .chest, .lats, .upperBack, .frontDelts] { #expect(sets[muscle, default: 0] >= 4, "\(count) \(muscle)") }
        }
    }

    @Test func otherExercisesForOneDayOnly() throws {
        let log = try maker.log()
        var week = plan([1, 3], log)
        let before = week.days.map { $0.made?.routine.items.map(\.id) ?? [] }, id = week.days[0].made?.id
        #expect(Set(before[0]).intersection(before[1]).count <= 1) // Monday and Wednesday are different
        week.change(1)
        #expect(week.days[0].made?.routine.items.map(\.id) != before[0] && week.days[1].made?.routine.items.map(\.id) == before[1] && week.days[0].made?.id != id)
        #expect(plan([1, 3], log).days.map { $0.made?.routine.items.map(\.id) ?? [] } == before) // the same answers, the same week
    }

    @Test func legDaysKeepAwayFromTheDayBeforeALongRun() {
        let kinds = GymWeekPlan.kinds(4)
        #expect(GymWeekPlan.inOrder(kinds, on: [1, 2, 4, 5], around: []) == kinds)
        #expect(GymWeekPlan.inOrder(kinds, on: [1, 2, 4, 6], around: [7]) == [.lower, .upper, .lower, .upper]) // legs on Saturday before the long run on Sunday
        #expect(GymWeekPlan.inOrder(kinds, on: [1, 2, 4, 7], around: [1]) == [.lower, .upper, .lower, .upper]) // over the weekend too
    }

    @Test func itIsSentWithNewRoutines() throws {
        let log = try maker.log(), week = plan([2, 4], log)
        let sent = try #require(JSONSerialization.jsonObject(with: API.encoder.encode(GymWeekBody(week, in: log, from: "2026-12-25"))) as? [String: Any])
        let days = try #require(sent["days"] as? [[String: Any]]), first = try #require(days[0]["routine"] as? [String: Any])
        #expect(days.map { $0["weekday"] as? Int } == [2, 4] && days[0]["source"] as? String == "klift" && days[0]["starts_on"] as? String == "2026-12-25")
        #expect(first["name"] as? String == "Full body A" && (first["id"] as? String).flatMap(UUID.init) == week.days[0].made?.id && (first["items"] as? [Any])?.isEmpty == false)
    }

    /// After four weeks the routines are saved ones, so the next ones are others with another name.
    @Test func theNextFourWeeksAreDifferent() throws {
        let empty = try maker.log(), first = plan([1, 4], empty)
        let saved = first.days.map { day in
            #"{"id":"\#(day.made!.id)","name":"\#(day.name)","items":["# + day.made!.routine.items.map { #"{"exercise_id":\#($0.id),"wod_id":null,"sets":[]}"# }.joined(separator: ",") + "]}"
        }
        let next = plan([1, 4], try maker.log(routines: "[\(saved.joined(separator: ","))]"))
        #expect(next.days.map(\.name) == ["Full body A 2", "Full body B 2"])
        for (old, new) in zip(first.days, next.days) { #expect(old.made!.routine.items.map(\.id) != new.made!.routine.items.map(\.id)) }
    }
}
