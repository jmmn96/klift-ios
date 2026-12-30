import Foundation
import Testing
@testable import KliftKit

/// Exercises that are counted in seconds (klift ADR 0052): the number is in `reps`, and the exercise says what it is.
@Suite struct TimedTests {
    let maker = RoutineMakerTests()
    func plank(_ log: Log) -> Exercise { log.exercises.first { $0.name == "Plank" }! }

    @Test func theExerciseSaysIt() throws {
        let log = try maker.log([("2026-12-20", "Plank", [set(0, 45), set(10, 40), set(0, 20, warmup: true)])])
        let plank = plank(log), sitUp = log.exercises.first { $0.name == "Sit-up" }!
        #expect(plank.timed && !sitUp.timed && log.exercises.count(where: \.timed) == 1)
        #expect(plank.count(45) == "45 s" && sitUp.count(20) == "20 reps" && plank.text(10, 40) == "10 kg × 40 s" && sitUp.text(10, 12) == "10 kg × 12")
        #expect(log.entries[0].summary == "45 s, 10×40 s · +1 warm-up")
        #expect(boardParts("45 s").filter(\.isNumber).map(\.text) == ["45"]) // the number large, the unit small
        // a server or a copy from before says nothing: reps
        #expect(try !API.decoder.decode(Exercise.self, from: Data(exercise(9, "Plank").utf8)).timed)
    }

    @Test func theLongestHoldIsTheRecord() throws {
        var bests = Bests()
        bests.add([LiftSet(weightKg: 0, reps: 45, rpe: nil, side: nil, isWarmup: false)], on: "2026-12-01")
        let log = try maker.log([("2026-12-20", "Plank", [set(0, 60)])]), won = try #require(Celebration(log.entries[0], before: bests))
        #expect([won.big, won.unit, won.gain, won.old] == ["60", "s", "+15 s", "45 s"])
        #expect(log.work(of: plank(log).id, now: noon).weeks.allSatisfy { $0.kg == 0 }) // no kg × seconds
    }

    @Test func aDraftCountsInSeconds() throws {
        let log = try maker.log([("2026-12-20", "Plank", [set(0, 45)])])
        var draft = LiftDraft(sessionId: UUID())
        draft.pick(plank(log), lastTime: log.entries[0])
        draft.type("50", in: .reps, of: draft.sets[0].id)
        #expect(draft.sets[0].reps == "50" && draft.status(rest: 60)?.next?.text == "50 s")
        draft.toggleDone(draft.sets[0].id)
        #expect(try draft.setsToSave() == [LiftSet(weightKg: 0, reps: 50, rpe: nil, side: nil, isWarmup: false)]) // no weight needed
        var empty = LiftDraft(sessionId: UUID())
        empty.pick(plank(log), lastTime: nil)
        #expect(throws: DraftProblem(message: "Add seconds to at least one set")) { try empty.setsToSave() }
    }

    @Test func routinesPlanSeconds() throws {
        let log = try maker.log()
        var draft = RoutineDraft()
        draft.add(plank(log), lastTime: nil)
        #expect(draft.items[0].lines.map(\.reps) == ["30"])
        // a weight follows a hold that was at most 10 seconds shorter
        func weight(after seconds: Int) -> String {
            [PlannedSets(sets: 1, reps: 40, weightKg: nil, isWarmup: false)].sets(for: plank(log), lastTime: [LiftSet(weightKg: 10, reps: seconds, rpe: nil, side: nil, isWarmup: false)])[0].weight
        }
        #expect(weight(after: 30) == "10" && weight(after: 29) == "")
        // and a made routine can have it, in seconds
        let all = RoutineMaker.choices(.init(["core"], setup: .none), log: log, now: noon).flatMap(\.items)
        #expect(all.first { $0.exercise.name == "Plank" }.map { $0.text.hasSuffix("× 30 s") } == true)
    }

    @Test func aNewExerciseSaysIt() throws {
        var new = NewExercise(name: "Wall sit")
        new.timed = true
        #expect(String(decoding: try API.encoder.encode(new), as: UTF8.self).contains(#""timed":true"#))
    }
}
