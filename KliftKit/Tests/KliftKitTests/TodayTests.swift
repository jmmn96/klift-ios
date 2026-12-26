import Foundation
import Testing
@testable import KliftKit

/// The first card of the app and the summary of a session (klift ADR 0037). noon is Friday 25 December 2026.
private let friday = "2026-12-25", early = "6F9619FF-8B86-4011-B42D-00CF4FC964E1", late = "6F9619FF-8B86-4011-B42D-00CF4FC964E2"
private let row = exercise(5, "Row", primary: ["lats"], secondary: ["biceps"]), bench = exercise(4, "Bench press", primary: ["chest"], secondary: ["triceps"])

private func planned(_ n: Int, _ kind: String, on day: String = friday, status: String = "planned") -> String {
    #"{"id":"00000000-0000-0000-0002-00000000000\#(n)","planned_on":"\#(day)","kind":"\#(kind)","title":"","notes":"","routine_id":null,"run_kind":\#(kind == "run" ? "\"easy\"" : "null"),"distance_m":null,"duration_s":null,"source":"self","status":"\#(status)","steps":[],"created_at":"\#(day)T10:00:00Z","updated_at":"\#(day)T10:00:00Z"}"#
}
private func run(on day: String = friday) -> String {
    #"{"id":"00000000-0000-0000-0001-000000000001","performed_on":"\#(day)","started_at":null,"distance_m":8000,"duration_s":2600,"kind":"easy","ascent_m":null,"avg_hr":null,"rpe":null,"notes":"","source":"manual","external_id":null,"created_at":"\#(day)T08:00:00Z","updated_at":"\#(day)T08:00:00Z"}"#
}
private func training(_ sessions: [String], _ entries: [String] = [], results: [String] = [], planned: [String] = [], runs: [String] = [], level: String? = "journal", bests: String = "{}") throws -> Log {
    let profile = level.map { #"{"level":"\#($0)","gym_days":[],"crossfit_days":[],"runs_per_week":0,"weekly_run_m":null,"longest_run_m":null,"goal":"none","goal_on":null,"goal_time_s":null,"watch":"none"}"# } ?? "null"
    let more = rest.replacingOccurrences(of: #""profile":null,"runs":[],"planned":[]"#, with: #""profile":\#(profile),"runs":[\#(runs.joined(separator: ","))],"planned":[\#(planned.joined(separator: ","))]"#)
    let json = #"{"me":{},"bests":\#(bests),\#(more),"exercises":[\#(squat),\#(pullUp),\#(bench),\#(row)],"sessions":[\#(sessions.joined(separator: ","))],"entries":[\#(entries.joined(separator: ","))],"results":[\#(results.joined(separator: ","))]}"#
    return try API.decoder.decode(Log.self, from: Data(json.utf8))
}
private let push = session(early, "2026-12-10", title: "Push"), pushed = entry(1, in: early, on: "2026-12-10", bench, [set(80, 5), set(80, 5)])

@Suite struct FirstCardTests {
    private func name(_ log: Log) -> String {
        switch log.firstCard(DueMuscles(log, now: noon), now: noon) {
        case .open(let session): "open \(session.title)"
        case .forgotten(let session, _): "forgotten \(session.title)"
        case .planned(let plan): "planned \(plan.body.kind.rawValue)"
        case .suggestion(let suggestion): "suggestion \(suggestion.name)"
        case .done(let sessions, let runs, let others): "done \(sessions.count) \(runs.count)" + (others.isEmpty ? "" : " \(others.count)")
        case .empty: "empty"
        }
    }

    @Test func thePlanComesBeforeTheSuggestion() throws {
        #expect(name(try training([push], [pushed])) == "suggestion Push")
        #expect(name(try training([push], [pushed], planned: [planned(1, "gym")])) == "planned gym")
        #expect(name(try training([push], [pushed], planned: [planned(1, "run"), planned(2, "gym")])) == "planned run") // a run counts the same: the schedule's order
        #expect(name(try training([push], [pushed], planned: [planned(1, "gym", on: "2026-12-26"), planned(2, "run", status: "skipped")])) == "suggestion Push")
        #expect(name(try training([])) == "empty")
    }

    @Test func weightsOnlyHasNoSchedule() throws {
        #expect(name(try training([push], [pushed], planned: [planned(1, "run")], level: "lifts")) == "suggestion Push")
        #expect(name(try training([push], [pushed], planned: [planned(1, "run")], level: nil)) == "suggestion Push")
    }

    @Test func anOpenSessionComesFirst() throws {
        let open = session(late, friday, started: "\"2026-12-25T11:00:00+00:00\"", title: "Pull")
        #expect(name(try training([push, open], [pushed], planned: [planned(1, "run")])) == "open Pull")
    }

    @Test func aDayThatIsDoneGetsNoSuggestion() throws {
        let closed = session(late, friday, started: "\"2026-12-25T08:00:00+00:00\"", ended: "\"2026-12-25T09:00:00+00:00\"")
        let rowed = entry(2, in: late, on: friday, row, [set(60, 8)])
        #expect(name(try training([push, closed], [pushed, rowed])) == "done 1 0")
        #expect(name(try training([push], [pushed], runs: [run()])) == "done 0 1")
        #expect(name(try training([push, closed], [pushed])) == "suggestion Push") // nothing in it: not training
        // The gym is done, the run is not
        #expect(name(try training([push, closed], [pushed, rowed], planned: [planned(1, "gym"), planned(2, "run")])) == "planned run")
    }

    @Test func aPreviewShowsTheWorkingSetsFromLastTime() throws {
        let log = try log()
        let lines = log.preview([.lift(exercise: 1, lines: []), .lift(exercise: 1, lines: [PlannedSets(sets: 4, reps: 3, weightKg: 105, isWarmup: false)]),
                                 .wod(7), .lift(exercise: 2, lines: []), .lift(exercise: 99, lines: [])], now: noon)
        #expect(lines.map(\.name) == ["Back squat", "Back squat", "Fran", "Front squat"]) // an exercise that is gone is left out
        #expect(lines.map(\.sets) == [3, 4, 0, lines[3].sets])
        #expect(lines.map(\.top).prefix(3) == ["112.5 kg × 3", "105 kg × 3", ""]) // the next step (klift ADR 0058), but never for a weight you typed
        #expect(lines.map { $0.step?.text } == ["+2.5 kg", nil, nil, nil])
    }

    @Test func progressCountsWhatThePlanStillHas() throws {
        let log = try KliftKitTests.log(), session = try #require(log.session(UUID(uuidString: monday)!))
        #expect(log.progress(of: session, steps: []) == (3, 3)) // the warm-up doesn't count
        let step = Plan.Step(id: 0, item: .lift(exercise: 2, lines: [PlannedSets(sets: 1, reps: 5, weightKg: 40, isWarmup: true), PlannedSets(sets: 5, reps: 5, weightKg: 60, isWarmup: false)]))
        #expect(log.progress(of: session, steps: [step, Plan.Step(id: 1, item: .wod(7))]) == (3, 8))
    }
}

@Suite struct SummaryTests {
    private let start = "\"2026-12-25T10:00:00+00:00\"", end = "\"2026-12-25T10:57:00+00:00\""
    private func bests(_ kg: Double, on day: String = friday, reps: Int = 5) -> String { #"{"4":{"rep_maxes":[{"reps":\#(reps),"weight_kg":\#(kg),"performed_on":"\#(day)","rpe":null}],"best_reps_bodyweight":null}}"# }
    private var today: String { session(late, friday, started: start, ended: end, title: "Push") }
    private let benched = entry(2, in: late, on: friday, bench, [set(40, 5, warmup: true), set(80, 5), set(82.5, 5)])
    private var id: UUID { UUID(uuidString: late)! }

    @Test func countsTheSessionAlone() throws {
        let log = try training([push, today], [pushed, benched, entry(3, in: late, on: friday, row, [set(60, 8)])], runs: [run(on: "2026-12-22")], bests: bests(82.5))
        let summary = try #require(SessionSummary(id, in: log))
        #expect(summary.session.minutes == 57)
        #expect((summary.lifts, summary.sets, summary.wods) == (2, 3, 0))
        #expect(summary.work.sets == [.chest: 2, .triceps: 1, .lats: 1, .biceps: 0.5])
        #expect(summary.work.target == 3) // one or two sets are not full red
        #expect(summary.groups == [.chest, .back, .arms])
        #expect(summary.dayOfWeek == 2) // the run on Tuesday was the first
    }

    @Test func aRecordIsARealOne() throws {
        let log = try training([push, today], [pushed, benched], bests: bests(82.5))
        let records = try #require(SessionSummary(id, in: log)).records
        #expect(records.map(\.title) == ["Bench press"])
        #expect(records.first?.big == "82.5" && records.first?.gain == "+2.5 kg" && records.first?.old == "80 kg × 5")
    }

    @Test func aFirstLiftIsNoRecord() throws {
        #expect(try #require(SessionSummary(id, in: try training([today], [benched], bests: bests(82.5)))).records.isEmpty)
    }

    @Test func anOlderLiftThatIsNotOnThePhoneStillCounts() throws {
        // The log on the phone stops at 2000 lifts. `bests` knows of 90 kg, and of 82.5 kg done before
        #expect(try #require(SessionSummary(id, in: try training([push, today], [pushed, benched], bests: bests(90, on: "2024-03-01")))).records.isEmpty)
        #expect(try #require(SessionSummary(id, in: try training([push, today], [pushed, benched], bests: bests(82.5, on: "2024-03-01")))).records.isEmpty)
    }

    @Test func theSameLiftTwiceIsOneRecord() throws {
        let again = entry(3, in: late, on: friday, bench, [set(85, 5)])
        let records = try #require(SessionSummary(id, in: try training([push, today], [pushed, benched, again], bests: bests(85)))).records
        #expect(records.map(\.big) == ["85"])
    }

    @Test func aFasterWodIsARecord() throws {
        func fran(_ n: Int, _ session: String, _ day: String, _ time: Int, _ scale: String = "rx") -> String {
            result(n, #""time_s":\#(time),"rounds":null,"reps":null"#, scale: scale).replacingOccurrences(of: monday, with: session).replacingOccurrences(of: "2026-12-21", with: day)
        }
        let before = [fran(1, early, "2026-12-10", 300), fran(2, early, "2026-12-10", 200, "scaled")]
        let faster = try #require(SessionSummary(id, in: try training([push, today], results: before + [fran(3, late, friday, 270)])))
        #expect(faster.records.map(\.gain) == ["0:30 faster"] && faster.wods == 1 && faster.sets == 0)
        #expect(try #require(SessionSummary(id, in: try training([push, today], results: before + [fran(3, late, friday, 310)]))).records.isEmpty)
    }

    @Test func anEmptySessionHasNoSummary() throws {
        #expect(SessionSummary(id, in: try training([today])) == nil)
        #expect(SessionSummary(UUID(), in: try training([today], [benched])) == nil)
    }
}
