import Foundation
import Testing
@testable import KliftKit

/// From one lift to the next without going back to the session (klift ADR 0067). noon is Friday 25 December 2026.
private let now = "6F9619FF-8B86-4011-B42D-00CF4FC964E1", old = "6F9619FF-8B86-4011-B42D-00CF4FC964E2"
private func training(_ entries: [String] = [], bests: String = "{}") throws -> Log {
    let sessions = [session(now, "2026-12-25", started: "\"2026-12-25T11:00:00+00:00\"", title: "Legs"), session(old, "2026-12-18")]
    return try API.decoder.decode(Log.self, from: Data(#"{"me":{},"bests":\#(bests),\#(rest),"exercises":[\#(squat),\#(pullUp)],"sessions":[\#(sessions.joined(separator: ","))],"entries":[\#(entries.joined(separator: ","))],"results":[]}"#.utf8))
}
private let id = UUID(uuidString: now)!
private let plan = Plan(sessionId: id, items: [.lift(exercise: 1, lines: [PlannedSets(sets: 3, reps: 5, weightKg: 100, isWarmup: false)]), .lift(exercise: 3, lines: [PlannedSets(sets: 2, reps: 8, weightKg: nil, isWarmup: false)])])
private func draft(_ log: Log, _ exercise: Int, _ lines: [PlannedSets]) -> LiftDraft { log.planned(log.exercise(exercise)!, lines: lines, in: log.session(id)!) }
private let five = [PlannedSets(sets: 3, reps: 5, weightKg: 100, isWarmup: false)], eight = [PlannedSets(sets: 2, reps: 8, weightKg: nil, isWarmup: false)]
private let squats = entry(1, in: now, on: "2026-12-25", squat, [set(100, 5)]), pulls = entry(2, in: now, on: "2026-12-25", pullUp, [set(0, 8)])

@Suite struct FlowTests {
    @Test func whatComesAfterALift() throws {
        let start = try training()
        guard case .next(let step) = start.after(draft(start, 1, five), plan: plan) else { Issue.record("the pull-up is next"); return }
        #expect(step.item == plan.items[1])
        // The other way round: what is left is the squat
        guard case .next(let first) = start.after(draft(start, 3, eight), plan: plan) else { Issue.record("the squat is next"); return }
        #expect(first.item == plan.items[0])
        let last = try training([squats])
        #expect(last.after(draft(last, 3, eight), plan: plan) == .finish)
        // Nothing planned, a plan of another session, a lift added after the plan, and a saved lift that is changed
        #expect(start.after(draft(start, 1, five), plan: nil) == .back)
        #expect(start.after(draft(start, 1, five), plan: Plan(sessionId: UUID(), items: plan.items)) == .back)
        let all = try training([squats, pulls])
        #expect(all.after(draft(all, 3, eight), plan: plan) == .back)
        #expect(last.after(LiftDraft(editing: last.entries[0], in: id), plan: plan) == .back)
        // A lift that isn't in the plan: the plan goes on after it
        guard case .next = last.after(draft(last, 1, five), plan: plan) else { Issue.record("the pull-up is still to do"); return }
    }

    @Test func marksOfTheSession() throws {
        let start = try training()
        var squatting = draft(start, 1, five)
        squatting.toggleDone(squatting.sets[0].id)
        #expect(start.marks(for: squatting, plan: plan).map(\.name) == ["Back squat", "Pull-up"])
        #expect(start.marks(for: squatting, plan: plan).map(\.done) == [1, 0])
        #expect(start.marks(for: squatting, plan: plan).map(\.total) == [3, 2])
        #expect(start.marks(for: squatting, plan: plan).map(\.isCurrent) == [true, false])
        let later = try training([squats]), pulling = draft(later, 3, eight)
        #expect(later.marks(for: pulling, plan: plan).map(\.name) == ["Back squat", "Pull-up"])
        #expect(later.marks(for: pulling, plan: plan).map(\.done) == [1, 0])
        #expect(start.marks(for: squatting, plan: nil).count == 1)
    }

    @Test func theLightsGoOnForANewBestOnly() throws {
        let bests = #"{"1":{"rep_maxes":[{"reps":5,"weight_kg":97.5,"performed_on":"2026-12-18","rpe":null}],"best_reps_bodyweight":null}}"#
        let log = try training(bests: bests)
        var lift = draft(log, 1, five)
        #expect(!log.isRecord(lastSetOf: lift) && !log.isRecord(lift)) // nothing done yet
        lift.toggleDone(lift.sets[0].id)
        #expect(log.isRecord(lastSetOf: lift) && log.isRecord(lift))
        lift.toggleDone(lift.sets[1].id)
        #expect(!log.isRecord(lastSetOf: lift) && log.isRecord(lift)) // the same again is no new best, but the lift has one
        lift.nudge(lift.sets[2].id, by: 2.5)
        lift.toggleDone(lift.sets[2].id)
        #expect(log.isRecord(lastSetOf: lift))
        // Lighter than the best, a warm-up, and a lift that was never done before: no lights
        var light = draft(log, 1, [PlannedSets(sets: 1, reps: 5, weightKg: 95, isWarmup: false)]), warm = draft(log, 1, [PlannedSets(sets: 1, reps: 5, weightKg: 120, isWarmup: true)]), first = draft(try training(), 1, five)
        light.toggleDone(light.sets[0].id); warm.toggleDone(warm.sets[0].id); first.toggleDone(first.sets[0].id)
        let nothing = try training()
        #expect(!log.isRecord(lastSetOf: light) && !log.isRecord(lastSetOf: warm) && !nothing.isRecord(lastSetOf: first) && !nothing.isRecord(first))
    }

    /// The questions of the first day come once, and never to someone with a log (klift ADR 0067).
    @Test func theFirstDay() throws {
        func log(_ sessions: String = "", profile: String = "null") throws -> Log {
            let more = rest.replacingOccurrences(of: #""profile":null"#, with: #""profile":\#(profile)"#)
            return try API.decoder.decode(Log.self, from: Data(#"{"me":{},"bests":{},\#(more),"exercises":[\#(squat)],"sessions":[\#(sessions)],"entries":[],"results":[]}"#.utf8))
        }
        let id = "6F9619FF-8B86-4011-B42D-00CF4FC964E1", new = try log()
        #expect(new.isFirstDay)
        #expect(!(try log(session(id, "2026-12-20")).isFirstDay))
        #expect(!(try log(profile: #"{"level":"lifts","gym_days":[],"crossfit_days":[],"runs_per_week":0,"weekly_run_m":null,"longest_run_m":null,"goal":"none","goal_on":null,"goal_time_s":null,"watch":"none"}"#).isFirstDay))
        let sets = try FirstSet(new.exercises[0], weightKg: 102.5, reps: 5, day: "2026-12-18").lift(in: UUID(uuidString: id)!).setsToSave()
        #expect(sets == [LiftSet(weightKg: 102.5, reps: 5, rpe: nil, side: nil, isWarmup: false)])
    }
}
