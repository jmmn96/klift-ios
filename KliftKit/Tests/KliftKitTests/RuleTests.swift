import Foundation
import Testing
@testable import KliftKit

func lift(_ kg: Double, _ reps: Int, warmup: Bool = false) -> LiftSet {
    LiftSet(weightKg: kg, reps: reps, rpe: nil, side: nil, isWarmup: warmup)
}
func result(_ n: Int, _ score: String, scale: String = "rx", type: String = "time", capped: Bool = false, wod: Int = 7) -> String {
    #"{"id":"00000000-0000-0000-0001-00000000000\#(n)","session_id":"\#(monday)","performed_on":"2026-12-21","wod_id":\#(wod),"title":"Fran","description":"","score_type":"\#(type)",\#(score),"load_kg":null,"amount":null,"capped":\#(capped),"scale":"\#(scale)","rpe":null,"notes":"","score":"s\#(n)","created_at":"2026-12-21T11:0\#(n):00Z","updated_at":"2026-12-21T11:00:00Z"}"#
}

@Suite struct RecordTests {
    @Test func aRecordBeatsEveryOlderSetOfAtLeastAsManyReps() throws {
        let bests = try #require(try log().bests[1])
        #expect(bests.best(atLeast: 1)?.weightKg == 110 && bests.best(atLeast: 4)?.weightKg == 100)
        #expect(bests.record(in: [lift(111, 1)]) == .weight(lift(111, 1), bests.best(atLeast: 3)!))
        #expect(bests.record(in: [lift(110, 1)]) == nil) // 110 was done for 3
        #expect(bests.record(in: [lift(105, 5), lift(200, 1, warmup: true)]) == .weight(lift(105, 5), bests.best(atLeast: 5)!))
        #expect(bests.record(in: [lift(20, 8)]) == nil) // nothing to beat for 8 reps
        #expect(Bests().record(in: [lift(100, 1)]) == nil)
    }

    @Test func unweightedLiftsCompareReps() {
        var bests = Bests()
        bests.add([lift(0, 8)], on: "2026-12-01")
        #expect(bests.record(in: [lift(0, 10)]) == .reps(10, 8))
        #expect(bests.record(in: [lift(0, 8)]) == nil)
    }

    @Test func aNewLiftJoinsTheBestsAndWarmupsDoNot() throws {
        var log = try log()
        let new = try API.decoder.decode(Entry.self, from: Data(entry(2, in: today, on: "2026-12-25", squat, [set(130, 1, warmup: true), set(105, 5), set(120, 1)]).utf8))
        log.add(new)
        #expect(log.bests[1]?.repMaxes.map(\.weightKg) == [120, 110, 105])
        #expect(log.latestRecord?.set.weightKg == 120)
        #expect(log.topWeights(1) == [110, 120])
    }

    @Test func theTotalNeedsBothLifts() throws {
        #expect(try log().olympic.isEmpty)
        #expect(try log().otherLifts.map(\.name) == ["Back squat"])
    }

    @Test func wodResultsRankAsOnTheServer() throws {
        let log = try log(results: [
            result(1, #""time_s":300,"rounds":null,"reps":null"#), result(2, #""time_s":272,"rounds":null,"reps":null"#),
            result(3, #""time_s":null,"rounds":null,"reps":80"#, capped: true), result(4, #""time_s":200,"rounds":null,"reps":null"#, scale: "scaled"),
        ])
        #expect(log.bestResults(of: 7).map(\.score) == ["s2", "s4"]) // Rx first, then scaled
        #expect(log.results[0].isBetter(than: log.results[2])) // finished beats capped
    }
}

@Suite struct PlateTests {
    @Test func loadsTheHeaviestPlatesFirst() {
        #expect(PlateLoad(total: 142.5, bar: 20)?.plates == [25, 25, 10, 1.25])
        #expect(PlateLoad(total: 20, bar: 20)?.plates == [])
        #expect(PlateLoad(total: 15, bar: 20) == nil)
        #expect(PlateLoad(total: 100.6, bar: 20)?.left == 0.6)
    }
}

@Suite struct MuscleTests {
    let snatch = exercise(1, "Back squat", primary: ["quads", "new_key"], secondary: ["abs"])

    @Test func countsWorkingSetsAndHalves() throws {
        let json = logJSON([entry(1, in: monday, on: "2026-12-21", squat, [set(60, 5, warmup: true), set(100, 5), set(100, 5, side: "\"L\""), set(100, 5, side: "\"R\"")])])
            .replacingOccurrences(of: exercise(1, "Back squat", "barbell", ["squat"]), with: snatch)
        let log = try API.decoder.decode(Log.self, from: Data(json.utf8))
        let work = MuscleWork(log, days: 7, until: noon)
        #expect(work.sets == [.quads: 2, .abs: 1])
        #expect(work.sources[.abs]?.first?.isPrimary == false)
        #expect(work.sources[.quads]?.first?.exerciseId == 1) // a lift's row can open its page
        #expect(MuscleWork(log, days: 4, until: noon).ranked.isEmpty)
        #expect(MuscleWork(log, days: 4, until: noon).sets.isEmpty) // the 21st is 4 days before the 25th
        #expect(!MuscleWork(log, days: 5, until: noon).sets.isEmpty)
    }

    @Test func aWodCountsForItsMuscles() throws {
        let time = #""time_s":272,"rounds":null,"reps":null"#, mine = #","primary_muscles":["chest"],"secondary_muscles":["lats"]"#
        // Fran three times with the muscles of the named one, whatever its result says; then a class WOD with its own, and one with none
        let results = [result(1, time), result(2, time, scale: "scaled"), result(3, time).replacingOccurrences(of: #""notes":"""#, with: #""notes":""\#(mine)"#),
                       result(4, time).replacingOccurrences(of: #""wod_id":7,"title":"Fran""#, with: #""wod_id":null,"title":"Class""#).replacingOccurrences(of: #""notes":"""#, with: #""notes":""\#(mine)"#),
                       result(5, time).replacingOccurrences(of: #""wod_id":7,"title":"Fran""#, with: #""wod_id":null,"title":"Monday""#)]
        let json = logJSON([], results: results).replacingOccurrences(of: #""time_cap_s":null"#, with: #""time_cap_s":null,"primary_muscles":["quads","lats"],"secondary_muscles":["abs"]"#)
        let log = try API.decoder.decode(Log.self, from: Data(json.utf8)), work = MuscleWork(log, days: 7, until: noon)
        #expect(work.sets == [.quads: 9, .lats: 10.5, .abs: 4.5, .chest: 3])
        #expect(work.ranked == [.lats, .quads, .abs, .chest]) // most first, and none that did nothing
        #expect(work.sources[.lats]?.map(\.name) == ["Fran", "Class"] && work.sources[.lats]?.allSatisfy { $0.kind == .wod } == true)
        #expect(work.sources[.lats]?.allSatisfy { $0.exerciseId == nil } == true)
        #expect(work.unmapped == ["Monday"])
        #expect(MuscleWork(log, session: UUID(uuidString: monday)!).sets == work.sets && MuscleWork(log, days: 4, until: noon).sets.isEmpty)
        #expect(DueMuscles(log, now: noon).muscles == [.chest, .abs])
        let week = TrainingWeek(log, now: noon)
        #expect(week.groups.map(\.group) == [.back, .legs, .core, .chest] && week.groups.map(\.sets) == [10.5, 9, 4.5, 3] && week.sets == 0)
    }

    @Test func aRunCountsForTheLegsByItsTime() throws {
        func run(_ n: Int, _ minutes: Int, _ kind: String = "easy", rpe: String = "null", on day: String = "2026-12-22") -> String {
            #"{"id":"00000000-0000-0000-0002-00000000000\#(n)","performed_on":"\#(day)","started_at":null,"distance_m":8000,"duration_s":\#(minutes * 60),"kind":"\#(kind)","ascent_m":null,"avg_hr":null,"rpe":\#(rpe),"notes":"","source":"manual","external_id":null,"created_at":"2026-12-22T10:00:00Z"}"#
        }
        func log(_ runs: [String]) throws -> Log {
            try API.decoder.decode(Log.self, from: Data(logJSON([]).replacingOccurrences(of: #""runs":[]"#, with: #""runs":[\#(runs.joined(separator: ","))]"#).utf8))
        }
        let all = try log([run(1, 45), run(2, 90, "long"), run(3, 150, "long"), run(4, 45, "tempo"), run(5, 90, "race"), run(6, 30, rpe: "9"), run(7, 30, "other", rpe: "8")])
        #expect(all.runs.map(all.sets) == [1.5, 3, 3, 3, 4, 2, 1])
        // The week of someone who runs three times: 40 easy, 40 tempo, 90 long
        let week = try log([run(1, 40), run(2, 40, "tempo", on: "2026-12-23"), run(3, 90, "long", on: "2026-12-24"), run(4, 60, on: "2026-12-10")])
        let work = MuscleWork(week, days: 7, until: noon)
        #expect(work.ranked == [.calves, .quads, .glutes, .hamstrings] && abs((work.sets[.quads] ?? 0) - 7) < 0.001 && abs((work.sets[.glutes] ?? 0) - 3.5) < 0.001)
        #expect(work.sources[.quads]?.map(\.name) == ["Long run", "Tempo run", "Easy run"] && work.sources[.quads]?.first?.kind.label == "Run")
        #expect(work.sources[.quads]?.allSatisfy { $0.exerciseId == nil } == true)
        let days = TrainingWeek(week, now: noon)
        #expect(days.groups.map(\.group) == [.legs] && days.groups[0].days == 3 && days.sets == 0 && days.days[1].groups == [.legs])
        #expect(DueMuscles(week, now: noon).muscles == [.glutes, .hamstrings, .calves]) // running alone is not enough work for the legs; three are named
    }

    @Test func aLongOrHardWodIsMoreSets() throws {
        func sets(_ score: String, rpe: String = "null", type: String = "time", capped: Bool = false, cap: String = "null", named: Bool = true) throws -> Double {
            let one = result(1, score, type: type, capped: capped).replacingOccurrences(of: #""rpe":null"#, with: #""rpe":\#(rpe)"#)
                .replacingOccurrences(of: #""wod_id":7"#, with: #""wod_id":\#(named ? "7" : "null")"#)
            let json = logJSON([], results: [one]).replacingOccurrences(of: #""time_cap_s":null"#, with: #""time_cap_s":\#(cap)"#)
            let log = try API.decoder.decode(Log.self, from: Data(json.utf8))
            return log.sets(of: log.results[0])
        }
        func time(_ minutes: Int) -> String { #""time_s":\#(minutes * 60),"rounds":null,"reps":null"# }
        let rounds = #""time_s":null,"rounds":12,"reps":0"#
        #expect(try [3, 30, 45, 60, 150].map { try sets(time($0)) } == [3, 3, 4.5, 6, 6])
        #expect(try sets(time(4), rpe: "8.5") == 4 && sets(time(4), rpe: "8") == 3)
        #expect(try sets(time(35), rpe: "9") == 4 && sets(time(45), rpe: "9") == 4.5 && sets(time(90), rpe: "10") == 6)
        #expect(try sets(rounds, type: "rounds_reps", cap: "1200") == 3 && sets(rounds, type: "rounds_reps", cap: "2400") == 4)
        #expect(try sets(rounds, type: "rounds_reps") == 3 && sets(rounds, type: "rounds_reps", cap: "2400", named: false) == 3) // typed in: no time known
        #expect(try sets(#""time_s":null,"rounds":null,"reps":80"#, capped: true, cap: "2700") == 4.5)
    }

    @Test func aServerWithoutTheMusclesOfWodsStillWorks() throws {
        let log = try log(results: [result(1, #""time_s":272,"rounds":null,"reps":null"#)])
        #expect(log.wods[0].primaryMuscles == nil && MuscleWork(log, session: UUID(uuidString: monday)!).unmapped.contains("Fran"))
    }

    @Test func namesLiftsWithoutMuscles() throws {
        #expect(MuscleWork(try log(), days: 7, until: noon).unmapped == ["Back squat"])
    }

    @Test func monthsHaveTheirOwnTarget() throws {
        #expect(MuscleWork(try log(), days: 7, until: noon).target == 15)
        #expect(Muscle.frontDelts.name == "Front delts" && Muscle.allCases.count == 18)
    }
}

@Suite struct BodyweightTests {
    func trend(_ values: [(String, Double)]) -> WeightTrend { WeightTrend(values.map { WeighIn(measuredOn: $0.0, weightKg: $0.1) }) }

    @Test func averagesTheLastSevenDays() {
        let trend = trend([("2026-12-08", 90), ("2026-12-01", 80), ("2026-12-07", 84)])
        #expect(trend.points.map(\.average) == [80, 82, 87]) // the 1st is 7 days before the 8th: out
        #expect(trend.fourWeekChange == nil)
    }

    @Test func comparesWithFourWeeksEarlier() {
        #expect(trend([("2026-11-01", 90), ("2026-11-10", 88), ("2026-12-08", 86)]).fourWeekChange == -2)
    }
}

@Suite struct PlanTests {
    let id = UUID(uuidString: today)!

    @Test func anItemLeavesTheListWhenItIsLogged() throws {
        let twice = Plan(sessionId: id, items: [.lift(exercise: 1, lines: []), .lift(exercise: 1, lines: []), .wod(7), .lift(exercise: 99, lines: [])])
        #expect(twice.steps(in: try log()).map(\.id) == [0, 1, 2]) // exercise 99 is gone
        let done = try log([mondaySquat, entry(2, in: today, on: "2026-12-25", squat, [set(100, 5)])])
        #expect(twice.steps(in: done).map(\.id) == [1, 2])
        var plan = twice
        plan.skip(plan.steps(in: done)[0])
        #expect(plan.steps(in: done).map(\.item) == [.wod(7)])
    }

    @Test func repeatsNamedSessionsOldestFirst() throws {
        let json = logJSON().replacingOccurrences(of: #""performed_on":"2026-12-21","title":"""#, with: #""performed_on":"2026-12-21","title":"Leg day""#)
        let log = try API.decoder.decode(Log.self, from: Data(json.utf8))
        #expect(log.repeatable(at: noon).map(\.title) == ["Leg day"])
        #expect(log.repeatable(at: noon.addingTimeInterval(50 * 86400)).isEmpty)
        #expect(log.planToRepeat(UUID(uuidString: monday)!) == [.lift(exercise: 1, lines: [])])
    }
}

@Suite struct PlannedSetTests {
    func line(_ sets: Int, _ reps: Int, _ kg: Double? = nil, warmup: Bool = false) -> PlannedSets { PlannedSets(sets: sets, reps: reps, weightKg: kg, isWarmup: warmup) }

    @Test func aLineWithoutAWeightFollowsLastTime() throws {
        var draft = LiftDraft(sessionId: UUID())
        let log = try log() // last time: 60 warm-up, 100, 100, 110
        draft.pick(log.exercises[1], lastTime: log.entries[0], planned: [line(2, 3, warmup: true), line(4, 5), line(1, 1, 120)])
        #expect(draft.sets.map(\.weight) == ["60", "60", "100", "100", "110", "110", "120"])
        #expect(draft.sets.map(\.reps) == ["3", "3", "5", "5", "5", "5", "1"])
        #expect(draft.countToSave == 0)
    }

    @Test func aPlannedSetWithoutAnyWeightCannotBeSaved() throws {
        var draft = LiftDraft(sessionId: UUID())
        draft.pick(try log().exercises[1], lastTime: nil, planned: [line(1, 5)])
        draft.toggleDone(draft.sets[0].id)
        #expect(throws: DraftProblem(message: "Add the weight for set 1")) { try draft.setsToSave() }
    }

    @Test func oneSidedLiftsGetBothSides() throws {
        let json = exercise(9, "Split squat", "dumbbell").replacingOccurrences(of: #""unilateral":false"#, with: #""unilateral":true"#)
        let split = try API.decoder.decode(Exercise.self, from: Data(json.utf8))
        #expect([line(2, 8)].sets(for: split, lastTime: []).map(\.side) == [.left, .right, .left, .right])
        #expect([line(2, 8)].sets(for: split, lastTime: [lift(20, 8)]).map(\.side) == [nil, nil])
    }
}

@Suite struct BarChangeTests {
    @Test func saysWhatToChangeOnTheBar() {
        #expect(weightChange(from: 100, to: 102.5, isBarbell: true) == "1.25 kg more on each side")
        #expect(weightChange(from: 24, to: 20, isBarbell: false) == "4 kg less")
        #expect(weightChange(from: 100, to: 100, isBarbell: true) == "Same weight")
    }
}

@Suite struct DayTests {
    @Test func theWeekStartsOnMonday() {
        #expect(thisWeek(noon).first == "2026-12-21" && thisWeek(noon).last == "2026-12-27")
        #expect(thisWeek(noon.addingTimeInterval(2 * 86400)).first == "2026-12-21") // Sunday belongs to it
    }

    @Test func historyFiltersByNameOrByLift() throws {
        #expect(try log().history().map(\.session.performedOn) == ["2026-12-25", "2026-12-21"])
        #expect(try log().history("squat").map(\.entries.count) == [1])
        #expect(try log().history("bench").isEmpty)
    }

    @Test func anOldDraftWithoutMusclesStillOpens() throws {
        let old = #"{"id":1,"name":"Snatch","category":"Snatch","equipment":"barbell","unilateral":false,"aliases":[]}"#
        #expect(try JSONDecoder().decode(Exercise.self, from: Data(old.utf8)).primaryMuscles.isEmpty)
    }
}
