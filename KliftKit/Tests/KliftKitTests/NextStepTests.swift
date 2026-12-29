import Foundation
import Testing
@testable import KliftKit

private let bench = exercise(4, "DB bench press", "dumbbell"), pulldown = exercise(5, "Lat pulldown", "machine")

/// A log with this lift once in each session, the oldest first, three days apart until 2026-12-22, and the draft that opens on the 25th.
private func draft(_ lift: String, _ sessions: [[String]], plan: [PlannedSets] = [], lastDay: Int = 22) throws -> LiftDraft {
    let entries = sessions.enumerated().map { i, sets in entry(i + 1, in: UUID().uuidString, on: String(format: "2026-12-%02d", lastDay - 3 * (sessions.count - 1 - i)), lift, sets) }
    let log = try log(entries), exercise = try API.decoder.decode(Exercise.self, from: Data(lift.utf8))
    var draft = LiftDraft(sessionId: UUID(uuidString: today)!)
    log.pick(exercise, planned: plan, in: &draft, on: "2026-12-25")
    return draft
}
private func plan(_ sets: Int, _ reps: Int, _ kg: Double? = nil, warmup: Bool = false) -> PlannedSets { PlannedSets(sets: sets, reps: reps, weightKg: kg, isWarmup: warmup) }
private func three(_ kg: Double, _ reps: Int, rpe: String = "null") -> [String] { Array(repeating: set(kg, reps, rpe: rpe), count: 3) }
/// "62.5×8 62.5×8 +2.5 kg"
private func text(_ draft: LiftDraft) -> String { (draft.sets.map { "\($0.weight)×\($0.reps)" } + [draft.stepToShow?.text ?? "same"]).joined(separator: " ") }

@Suite struct NextStepTests {
    @Test func aSmallJumpAddsWeight() throws {
        #expect(try text(draft(pulldown, [[set(60, 8), set(60, 8)]])) == "62.5×8 62.5×8 +2.5 kg")
        #expect(try text(draft(squat, [three(100, 5)], plan: [plan(3, 5)])) == "102.5×5 102.5×5 102.5×5 +2.5 kg")
        #expect(try text(draft(squat, [three(50, 5)])).hasSuffix("+2.5 kg")) // exactly 5%
        #expect(try text(draft(squat, [three(47.5, 5)])).hasSuffix("+1 rep"))
    }

    @Test func aBigJumpAddsRepsFirst() throws {
        let ten = [plan(3, 10)]
        #expect(try text(draft(bench, [three(24, 10)], plan: ten)) == "24×11 24×11 24×11 +1 rep")
        #expect(try text(draft(bench, [three(24, 11)], plan: ten)) == "24×12 24×12 24×12 +1 rep")
        #expect(try text(draft(bench, [three(24, 12)], plan: ten)) == "26×10 26×10 26×10 +2 kg")
        #expect(try text(draft(bench, [[set(24, 12), set(24, 12), set(24, 11)]], plan: ten)) == "24×12 24×12 24×12 +1 rep") // the weakest set decides
    }

    @Test func withoutAPlanTheFirstSessionAtThisWeightSaysWhatWasAsked() throws {
        #expect(try text(draft(bench, [three(24, 10)])) == "24×11 24×11 24×11 +1 rep")
        #expect(try text(draft(bench, [three(22, 12), three(24, 10), three(24, 11), three(24, 12)])) == "26×10 26×10 26×10 +2 kg")
    }

    @Test func missedRepsAreRepeatedAndGoDownAfterThreeInARow() throws {
        let short = [set(100, 5), set(100, 5), set(100, 4)], five = [plan(3, 5)]
        #expect(try text(draft(squat, [short], plan: five)) == "100×5 100×5 100×5 same")
        #expect(try text(draft(squat, [short, short], plan: five)) == "100×5 100×5 100×5 same")
        #expect(try text(draft(squat, [short, short, short], plan: five)) == "90×5 90×5 90×5 −10 kg")
        #expect(try text(draft(squat, [short, short, short, short], plan: five)) == "100×5 100×5 100×5 same") // it was turned down
        #expect(try text(draft(squat, [short, short, three(100, 5), short], plan: five)) == "100×5 100×5 100×5 same") // not in a row
        #expect(try text(draft(squat, [short])) == "100×5 100×5 100×4 same") // without a plan: as it was
        #expect(try text(draft(squat, [[set(20, 5), set(20, 4)], [set(20, 5), set(20, 4)], [set(20, 5), set(20, 4)]])).hasSuffix("same")) // no less than the bar
    }

    @Test func aVeryHardSetIsRepeated() throws {
        #expect(try text(draft(squat, [three(100, 5, rpe: "9.5")])) == "100×5 100×5 100×5 same")
        #expect(try text(draft(squat, [three(100, 5, rpe: "9")])).hasSuffix("+2.5 kg"))
        #expect(try text(draft(bench, [three(24, 11, rpe: "10")], plan: [plan(3, 10)])) == "24×11 24×11 24×11 same") // the extra rep stays
    }

    @Test func aSetThatWasLeftOutIsNoReasonToGoUpOrDown() throws {
        let two = [set(100, 5), set(100, 5)]
        #expect(try text(draft(squat, [two, two, two], plan: [plan(3, 5)])) == "100×5 100×5 100×5 same")
    }

    @Test func afterALongBreakItStartsFromLastTime() throws {
        let old = [entry(1, in: monday, on: "2026-11-26", squat, three(100, 5))], older = [entry(1, in: monday, on: "2026-11-27", squat, three(100, 5))]
        for (entries, expected) in [(old, "same"), (older, "+2.5 kg")] {
            let log = try log(entries)
            var draft = LiftDraft(sessionId: UUID(uuidString: today)!)
            log.pick(log.exercises[1], in: &draft, on: "2026-12-25")
            #expect(text(draft).hasSuffix(expected))
        }
    }

    @Test func whatNeverGoesUp() throws {
        func lift(_ name: String, _ category: String) -> String { exercise(6, name).replacingOccurrences(of: #""category":"X""#, with: #""category":"\#(category)""#) }
        for (name, category) in [("Hang snatch", "Snatch"), ("Clean", "Clean"), ("Clean & jerk", "Clean & jerk"), ("Push jerk", "Jerk"), ("Jerk dip squat", "Jerk"), ("Clean pull", "Pull")] {
            #expect(try text(draft(lift(name, category), [three(80, 2)])) == "80×2 80×2 80×2 same")
        }
        #expect(try text(draft(lift("Strict press", "Jerk"), [three(60, 5)])).hasSuffix("+2.5 kg"))
        #expect(try text(draft(pullUp, [three(0, 8)])) == "×8 ×8 ×8 same")
        #expect(try text(draft(bench.replacingOccurrences(of: #""unilateral""#, with: #""timed":true,"unilateral""#), [three(60, 45)])).hasSuffix("same"))
        #expect(try text(draft(squat, [three(100, 5)], plan: [plan(3, 5, 100)])) == "100×5 100×5 100×5 same") // typed into the routine
        #expect(try text(draft(squat, [three(120, 3)], plan: [plan(3, 10)])) == "×10 ×10 ×10 same") // says nothing about ten reps
    }

    /// The same lift with 10 reps on one day and 5 on another (klift ADR 0065).
    @Test func aPlanFollowsTheSessionWithAboutAsManyReps() throws {
        let ten = three(80, 10), five = three(100, 5)
        #expect(try text(draft(squat, [five, ten], plan: [plan(3, 5)])) == "102.5×5 102.5×5 102.5×5 +2.5 kg")
        #expect(try text(draft(squat, [ten, five], plan: [plan(3, 10)])) == "82.5×10 82.5×10 82.5×10 +2.5 kg")
        #expect(try text(draft(squat, [five, ten])) == "82.5×10 82.5×10 82.5×10 +2.5 kg") // without a plan: the last one, as before
        // missed reps are counted over those sessions only
        let short = [set(100, 5), set(100, 5), set(100, 4)]
        #expect(try text(draft(squat, [short, ten, short, ten, short, ten], plan: [plan(3, 5)])) == "90×5 90×5 90×5 −10 kg")
        // one set to the limit at the end is still a session of 5
        #expect(try text(draft(squat, [[set(100, 5), set(100, 5), set(100, 9)]], plan: [plan(3, 5)])).hasSuffix("+2.5 kg"))
        #expect(try text(draft(squat, [three(100, 8)], plan: [plan(3, 5)])).hasPrefix("102.5×5"))
    }

    @Test func aHeavySetDoesNotGetALightWeight() throws {
        #expect(try text(draft(squat, [three(80, 10)], plan: [plan(3, 5)])) == "×5 ×5 ×5 same")
        #expect(try text(draft(squat, [three(80, 9)], plan: [plan(3, 5)])) == "×5 ×5 ×5 same")
        #expect(try text(draft(squat, [three(60, 15)], plan: [plan(3, 10)])).hasPrefix("62.5×10")) // only for few reps
        #expect(try text(draft(squat, [[set(60, 5, warmup: true)] + three(80, 10)], plan: [plan(1, 5, warmup: true), plan(3, 5)])) == "60×5 ×5 ×5 ×5 same")
        #expect(try text(draft(squat, [three(80, 10)], plan: [plan(3, 5, 95)])) == "95×5 95×5 95×5 same") // typed into the routine
        #expect(try text(draft(pullUp, [three(0, 12)], plan: [plan(3, 5)])) == "×5 ×5 ×5 same")
    }

    @Test func aSessionFromLongAgoSaysLess() throws {
        for (day, expected) in [("2026-11-14", "100×5 100×5 100×5 same"), ("2026-11-12", "×5 ×5 ×5 same")] { // 41 and 43 days: about as many reps, or too light
            let log = try log([entry(1, in: monday, on: day, squat, three(100, 5)), entry(2, in: UUID().uuidString, on: "2026-12-20", squat, three(80, 10))])
            var draft = LiftDraft(sessionId: UUID(uuidString: today)!)
            log.pick(log.exercises[1], planned: [plan(3, 5)], in: &draft, on: "2026-12-25")
            #expect(text(draft) == expected, "\(day)")
        }
    }

    @Test func itSaysWhichSessionTheNumbersAreFrom() throws {
        let log = try log([entry(1, in: monday, on: "2026-12-18", squat, three(100, 5)), entry(2, in: UUID().uuidString, on: "2026-12-20", squat, three(80, 10))])
        let session = log.session(UUID(uuidString: today)!)!
        #expect(log.source(of: log.planned(log.exercises[1], lines: [plan(3, 5)], in: session), before: session)?.performedOn == "2026-12-18")
        #expect(log.source(of: log.planned(log.exercises[1], lines: [], in: session), before: session)?.performedOn == "2026-12-20")
    }

    @Test func warmUpsAndLighterSetsStay() throws {
        let lift = try draft(squat, [[set(60, 5, warmup: true), set(100, 5), set(110, 3), set(90, 8)]])
        #expect(text(lift) == "60×5 100×5 112.5×3 90×8 +2.5 kg" && lift.sets.map(lift.hasStep) == [false, false, true, false])
    }

    @Test func bothSidesHaveToDoTheReps() throws {
        let row = exercise(6, "Single-arm DB row", "dumbbell").replacingOccurrences(of: #""unilateral":false"#, with: #""unilateral":true"#)
        func sides(_ left: Int, _ right: Int) -> [String] { [set(44, 10, side: "\"L\""), set(44, 10, side: "\"R\""), set(44, left, side: "\"L\""), set(44, right, side: "\"R\"")] }
        #expect(try text(draft(row, [sides(10, 10)], plan: [plan(2, 10)])) == "46×10 46×10 46×10 46×10 +2 kg")
        #expect(try text(draft(row, [sides(10, 9)], plan: [plan(2, 10)])) == "44×10 44×10 44×10 44×10 same")
    }

    @Test func oneTapBringsBackLastTime() throws {
        var lift = try draft(bench, [three(24, 12)], plan: [plan(3, 10)])
        #expect(lift.countToSave == 0 && !lift.isDirty) // still only a suggestion
        lift.toggleDone(lift.sets[0].id)
        lift.useLastTime()
        #expect(text(lift) == "26×10 24×12 24×12 same") // the set that was done stays
        #expect(lift.countToSave == 1)
    }

    @Test func theStepGoesAwayWhenYouChangeIt() throws {
        var lift = try draft(squat, [three(100, 5)])
        lift.nudge(lift.sets[0].id, by: 2.5) // the later sets follow
        #expect(text(lift) == "105×5 105×5 105×5 same")
    }

    @Test func itIsKeptOnThePhone() throws {
        let lift = try draft(squat, [three(100, 5)])
        #expect(try JSONDecoder().decode(LiftDraft.self, from: JSONEncoder().encode(lift)) == lift)
        // a lift kept by an app from before this
        var old = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(lift)) as? [String: Any])
        old["nextStep"] = nil
        #expect(try JSONDecoder().decode(LiftDraft.self, from: JSONSerialization.data(withJSONObject: old)).stepToShow == nil)
    }
}
