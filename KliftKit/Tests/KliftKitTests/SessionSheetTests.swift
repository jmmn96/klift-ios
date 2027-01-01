import Foundation
import Testing
@testable import KliftKit

/// The open session as one list of lifts (klift ADR 0069). noon is Friday 25 December 2026.
private let now = "6F9619FF-8B86-4011-B42D-00CF4FC964E1", old = "6F9619FF-8B86-4011-B42D-00CF4FC964E2"
private func training(_ entries: [String] = [], bests: String = "{}") throws -> Log {
    let sessions = [session(now, "2026-12-25", started: "\"2026-12-25T11:00:00+00:00\"", title: "Legs"), session(old, "2026-12-18")]
    return try API.decoder.decode(Log.self, from: Data(#"{"me":{},"bests":\#(bests),\#(rest),"exercises":[\#(squat),\#(pullUp)],"sessions":[\#(sessions.joined(separator: ","))],"entries":[\#(entries.joined(separator: ","))],"results":[]}"#.utf8))
}
private let id = UUID(uuidString: now)!
private let items: [PlanItem] = [.lift(exercise: 1, lines: [PlannedSets(sets: 3, reps: 5, weightKg: 100, isWarmup: false)]),
                                 .lift(exercise: 3, lines: [PlannedSets(sets: 2, reps: 8, weightKg: nil, isWarmup: false)])]
private let squats = entry(1, in: now, on: "2026-12-25", squat, [set(100, 5)]), pulls = entry(2, in: now, on: "2026-12-25", pullUp, [set(0, 8)])

private func sheet(_ log: Log, _ plan: [PlanItem] = items, unsent: [Unsent] = []) -> SessionSheet { SessionSheet(log.session(id)!, items: plan, in: log, unsent: unsent) }

extension SessionSheet {
    /// Ticks set `set` of lift `lift`, counted from 0.
    fileprivate mutating func tick(_ lift: Int, _ set: Int, in log: Log? = nil) { toggleDone(lifts[lift].draft.sets[set].id, of: lifts[lift].id, in: log, now: noon) }
}

@Suite struct SessionSheetTests {
    @Test func startsFromThePlanAndWhatIsLogged() throws {
        let start = sheet(try training())
        #expect(start.lifts.map { $0.draft.exercise?.name } == ["Back squat", "Pull-up"] && start.progress == (0, 5))
        #expect(start.lifts.allSatisfy { $0.draft.entryId == nil && $0.draft.liftId == $0.id })
        #expect(start.toSend(all: true).isEmpty) // nothing is saved before it is ticked
        // Once one is logged, it comes in done, and the plan has one less
        let later = sheet(try training([squats]))
        #expect(later.lifts.map { $0.draft.exercise?.name } == ["Back squat", "Pull-up"] && later.progress == (1, 3))
        #expect(later.lifts[0].isComplete && later.lifts[0].draft.entryId != nil && !later.lifts[0].draft.needsSending)
    }

    @Test func followsWhatAnotherDeviceDid() throws {
        var mine = sheet(try training([squats]))
        // Logged on the web: it comes in, done
        mine.match(try training([squats, pulls]))
        #expect(mine.lifts.count == 3 && mine.lifts[2].isComplete && mine.lifts[2].draft.exercise?.name == "Pull-up")
        // Changed there, with nothing here to send: theirs
        let lift = mine.lifts[0].id
        mine.match(try training([entry(1, in: now, on: "2026-12-25", squat, [set(105, 5)]), pulls]))
        #expect(mine.lifts[0].draft.sets[0].weight == "105" && mine.lifts[0].id == lift)
        // A change here that isn't sent yet stays
        mine.edit(lift) { $0.type("110", in: .weight, of: $0.sets[0].id) }
        mine.match(try training([entry(1, in: now, on: "2026-12-25", squat, [set(102.5, 5)]), pulls]))
        #expect(mine.lifts[0].draft.sets[0].weight == "110")
        // Deleted there: gone here, but not what was never sent
        mine.match(try training([]))
        #expect(mine.lifts.map { $0.draft.entryId == nil } == [true])
        // Not while its removal or change is on the way
        var waiting = sheet(try training([squats]), [])
        var draft = waiting.lifts[0].draft
        draft.type("120", in: .weight, of: draft.sets[0].id)
        var unsent: [Unsent] = []
        unsent.queue(draft, savedAt: noon)
        waiting.match(try training(), unsent: unsent)
        #expect(waiting.lifts.count == 1)
    }

    @Test func aLiftThatIsWaitingKeepsItsDraft() throws {
        var mine = sheet(try training())
        mine.tick(0, 0)
        var unsent: [Unsent] = []
        unsent.queue(mine.lifts[0].draft, savedAt: noon)
        let log = try training().with(unsent)
        // The same lift, not a second one, and a sheet made now has it as it waits
        mine.match(log, unsent: unsent)
        #expect(mine.lifts.count == 2)
        let again = sheet(log, unsent: unsent)
        #expect(again.lifts.count == 2 && again.lifts[0].id == mine.lifts[0].id && again.lifts[0].draft.entryId == nil)
    }

    @Test func takesInTheLiftOfAnOlderVersion() throws {
        let log = try training()
        var kept = log.planned(log.exercise(1)!, lines: [PlannedSets(sets: 3, reps: 5, weightKg: 100, isWarmup: false)], in: log.session(id)!)
        kept.toggleDone(kept.sets[0].id)
        var mine = sheet(log)
        mine.adopt(kept, in: log)
        #expect(mine.lifts.count == 2 && mine.progress.done == 1 && mine.current?.number == 2) // in the place of the planned one
        // It was sent, and the answer got lost: one lift, not two
        kept.before = []
        let later = try training([squats])
        var again = sheet(later, [])
        again.adopt(kept, in: later)
        again.match(later)
        #expect(again.lifts.count == 1 && again.lifts[0].draft.entryId == nil)
    }

    @Test func goesOnToTheNextSetAndBackToASkippedOne() throws {
        var mine = sheet(try training())
        let squatting = mine.lifts[0].id, pulling = mine.lifts[1].id
        #expect(mine.current?.lift.id == squatting && mine.current?.number == 1)
        // The pull-up first: it is the one you are at
        mine.tick(1, 0)
        #expect(mine.current?.lift.id == pulling && mine.current?.number == 2)
        mine.tick(1, 1)
        #expect(mine.current?.lift.id == squatting) // back to the one that was skipped
        for set in 0..<3 { mine.tick(0, set) }
        #expect(mine.current == nil && mine.setsNotDone == 0 && mine.status { _ in 120 } == nil)
        #expect(mine.unfinished(after: squatting) == nil)
    }

    @Test func theLockScreenShowsTheSetToDo() throws {
        var mine = sheet(try training([squats]))
        let status = try #require(mine.status { _ in 90 })
        #expect(status.exercise == "Pull-up" && status.next?.number == 1 && status.rest == 90 && status.count == 2)
        mine.addSet(to: mine.lifts[0].id) // one more on a saved lift shows too
        #expect(mine.status { _ in 90 }?.exercise == "Back squat")
    }

    @Test func sendsALiftWhenItIsDoneOrLeft() throws {
        var mine = sheet(try training())
        mine.tick(0, 0)
        #expect(mine.toSend().isEmpty) // half done, and you are at it
        mine.tick(0, 1); mine.tick(0, 2)
        #expect(mine.toSend().map(\.id) == [mine.lifts[0].id]) // done
        var left = sheet(try training())
        left.tick(0, 0)
        left.tick(1, 0)
        #expect(left.toSend().map(\.id) == [left.lifts[0].id]) // another one is ticked now
        #expect(left.toSend(all: true).count == 2)
        #expect(left.toSend(queued: [left.lifts[1].id]).count == 2) // on its way already: the new version follows
        // Typed in another lift, without a tick there: nothing of it goes yet
        var typing = sheet(try training())
        typing.edit(typing.lifts[1].id) { $0.type("5", in: .reps, of: $0.sets[0].id) }
        typing.tick(0, 0)
        #expect(typing.toSend().isEmpty)
        // On the server already: every change goes
        var saved = sheet(try training([squats]))
        saved.edit(saved.lifts[0].id) { $0.type("101", in: .weight, of: $0.sets[0].id) }
        #expect(saved.toSend().map(\.id) == [saved.lifts[0].id])
    }

    @Test func anAddedSetCountsOnlyOnceItIsDone() throws {
        var mine = sheet(try training([squats]), [])
        mine.addSet(to: mine.lifts[0].id)
        #expect(mine.setsNotDone == 1 && mine.toSend(all: true).isEmpty)
        mine.tick(0, 1)
        #expect(try mine.toSend().first?.draft.setsToSave().count == 2)
    }

    @Test func theLightsAreAtTheNewBest() throws {
        let bests = #"{"1":{"rep_maxes":[{"reps":5,"weight_kg":97.5,"performed_on":"2026-12-18","rpe":null}],"best_reps_bodyweight":null}}"#
        let log = try training(bests: bests)
        var mine = sheet(log)
        mine.tick(0, 0, in: log)
        #expect(mine.lifts[0].record == mine.lifts[0].draft.sets[0].id)
        mine.tick(0, 1, in: log)
        #expect(mine.lifts[0].record == mine.lifts[0].draft.sets[0].id) // the same again is no new best
        mine.tick(0, 0, in: log)
        #expect(mine.lifts[0].record == nil)
        mine.edit(mine.lifts[0].id) { $0.nudge($0.sets[2].id, by: 2.5) }
        mine.tick(0, 2, in: log)
        #expect(mine.lifts[0].record == mine.lifts[0].draft.sets[2].id)
        // Lighter than the best, or never done before: no lights
        var light = sheet(log, [.lift(exercise: 1, lines: [PlannedSets(sets: 1, reps: 5, weightKg: 95, isWarmup: false)])]), first = sheet(try training())
        light.tick(0, 0, in: log)
        first.tick(0, 0, in: try training())
        #expect(light.lifts[0].record == nil && first.lifts[0].record == nil)
    }

    @Test func aLiftThatCanNotBeSavedStopsTheFinish() throws {
        var mine = sheet(try training())
        #expect(mine.firstProblem == nil) // untouched ones are no problem
        mine.edit(mine.lifts[0].id) { $0.type("", in: .weight, of: $0.sets[0].id) }
        mine.edit(mine.lifts[0].id) { $0.type("", in: .reps, of: $0.sets[0].id) }
        mine.edit(mine.lifts[0].id) { $0.type("100", in: .weight, of: $0.sets[0].id) }
        #expect(mine.firstProblem?.id == mine.lifts[0].id && mine.firstProblem?.draft.problem == "Add the reps for set 1, or remove it")
        #expect(mine.toSend(all: true).isEmpty)
    }

    @Test func itSurvivesClosingTheApp() throws {
        var mine = sheet(try training())
        mine.tick(0, 0)
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try KeptFile<SessionSheet>("session-sheet", folder: folder).save(mine)
        #expect(try KeptFile<SessionSheet>("session-sheet", folder: folder).load() == mine)
        // A lift kept by an older version of the app has none of the new fields
        let old = #"{"sessionId":"\#(now)","sets":[],"notes":"","sawLights":true}"#
        let draft = try JSONDecoder().decode(LiftDraft.self, from: Data(old.utf8))
        #expect(draft.liftId == nil && draft.entryId == nil)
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

    // MARK: One set at a time (klift ADR 0072)

    @Test func theMarksAreTheWholeSession() throws {
        var mine = sheet(try training())
        mine.tick(0, 0)
        let marks = mine.marks(results: ["Fran"], wods: ["Cindy"])
        #expect(marks.map(\.name) == ["Back squat", "Pull-up", "Fran", "Cindy"])
        #expect(marks.map(\.sets) == [[true, false, false], [false, false], [true], [false]])
        #expect(marks.map(\.lift) == [mine.lifts[0].id, mine.lifts[1].id, nil, nil] && Set(marks.map(\.id)).count == 4)
    }

    @Test func theLiftOnScreen() throws {
        var mine = sheet(try training())
        let squat = mine.lifts[0].id, pull = mine.lifts[1].id
        #expect(mine.opening == squat && mine.shown(nil)?.id == squat)
        // The one you are at, while it has sets to do
        mine.tick(1, 0)
        #expect(mine.opening == pull)
        // Done: the next set is in another lift, and a lift that is held stays
        mine.tick(1, 1)
        #expect(mine.opening == squat && mine.shown(pull)?.id == pull)
        // A lift that is gone is let go
        mine.remove(pull)
        #expect(mine.shown(pull)?.id == squat)
        // All done: the one you were at
        mine = sheet(try training())
        for set in 0..<2 { mine.tick(1, set) }
        for set in 0..<3 { mine.tick(0, set) }
        #expect(mine.current == nil && mine.opening == mine.lifts[0].id)
        mine.remove(mine.lifts[0].id)
        #expect(mine.opening == mine.lifts[0].id)
        mine.remove(mine.lifts[0].id)
        #expect(mine.opening == nil && mine.shown(nil) == nil && mine.marks().isEmpty)
    }

    @Test func aStepBackAndOn() throws {
        var mine = sheet(try training())
        let squat = mine.lifts[0], pull = mine.lifts[1], sets = squat.draft.sets.map(\.id), pulls = pull.draft.sets.map(\.id)
        // By set, then by lift
        #expect(mine.back(from: sets[1], of: squat.id) == .set(sets[0], number: 1) && mine.forward(from: sets[1], of: squat.id) == .set(sets[2], number: 3))
        #expect(mine.forward(from: sets[2], of: squat.id) == .lift(pull.id, name: "Pull-up") && mine.back(from: pulls[0], of: pull.id) == .lift(squat.id, name: "Back squat"))
        // It ends where the session does
        #expect(mine.back(from: sets[0], of: squat.id) == nil && mine.forward(from: pulls[1], of: pull.id) == nil)
        // From a finished lift, which has its sets on the screen: the lift before
        #expect(mine.back(from: nil, of: pull.id) == .lift(squat.id, name: "Back squat") && mine.back(from: nil, of: squat.id) == nil)
        // Done or not makes no difference, and a lift that is gone leads nowhere
        mine.tick(0, 0)
        #expect(mine.back(from: sets[1], of: squat.id) == .set(sets[0], number: 1))
        mine.remove(squat.id)
        #expect(mine.back(from: pulls[0], of: pull.id) == nil && mine.back(from: sets[1], of: squat.id) == nil)
    }

    @Test func whatComesAfterALift() throws {
        var mine = sheet(try training())
        let squat = mine.lifts[0].id, pull = mine.lifts[1].id
        #expect(mine.next(after: squat, wods: [7]) == .lift(pull))
        // Round to one that was skipped
        for set in 0..<2 { mine.tick(1, set) }
        #expect(mine.next(after: pull, wods: [7]) == .lift(squat))
        for set in 0..<3 { mine.tick(0, set) }
        #expect(mine.next(after: squat, wods: [7]) == .wod(7) && mine.next(after: squat) == .finish)
        #expect(mine.next(after: nil, wods: [7]) == .wod(7))
    }

    @Test func repsAndEffortDoNotCountAsDoing() throws {
        var mine = sheet(try training())
        let lift = mine.lifts[0].id, set = mine.lifts[0].draft.sets[0].id
        mine.edit(lift) { $0.nudgeReps(set, by: 1); $0.rate(set, rpe: 8.5) }
        #expect(mine.lifts[0].draft.sets[0].reps == "6" && mine.lifts[0].draft.sets[0].rpe == "8.5" && mine.lifts[0].draft.countToSave == 0)
        mine.edit(lift) { $0.rate(set, rpe: 8.5); $0.nudgeReps(set, by: -20) }
        #expect(mine.lifts[0].draft.sets[0].rpe.isEmpty && mine.lifts[0].draft.sets[0].reps == "1")
    }

    @Test func saysWhatASetStillNeeds() throws {
        let mine = sheet(try training(), [.lift(exercise: 1, lines: [PlannedSets(sets: 1, reps: 5, weightKg: nil, isWarmup: false)])])
        var draft = mine.lifts[0].draft
        let set = draft.sets[0].id
        #expect(draft.missing(set) == "Add the weight first")
        draft.type("100", in: .weight, of: set)
        #expect(draft.missing(set) == nil)
        draft.type("", in: .reps, of: set)
        #expect(draft.missing(set) == "Add the reps first")
    }
}
