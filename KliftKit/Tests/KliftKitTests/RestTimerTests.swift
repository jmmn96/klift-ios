import Foundation
import Testing
@testable import KliftKit

@Suite struct RestTimerTests {
    func timer(_ seconds: Int = 120) -> RestTimer { RestTimer(seconds: seconds, label: "Set 1", now: noon)! }
    func after(_ seconds: TimeInterval) -> Date { noon.addingTimeInterval(seconds) }

    @Test func runsFromItsEndTime() throws {
        var timer = timer()
        #expect(timer.left(at: after(50)) == 70)
        let reopened = try JSONDecoder().decode(RestTimer.self, from: JSONEncoder().encode(timer))
        #expect(abs(reopened.left(at: after(50)) - 70) < 0.001)
        timer.check(at: after(119))
        #expect(!timer.isOver)
        timer.check(at: after(500))
        #expect(timer.phase == .over(at: after(120))) // when it ended, not when someone looked
        #expect(!timer.isStale(at: after(700)) && timer.isStale(at: after(721)))
    }

    /// Red means "do this now": only the last ten seconds of a rest are red (klift ADR 0061).
    @Test func endsInTheLastTenSeconds() {
        var timer = timer()
        #expect(!timer.isEnding(at: after(0)) && !timer.isEnding(at: after(109)))
        #expect(timer.isEnding(at: after(110)) && timer.isEnding(at: after(119)))
        #expect(timer.level(at: after(60)) == 0.5 && timer.level(at: after(110)) == 1 && timer.level(at: after(115)) == 0.5)
        timer.add(15, at: after(115))
        #expect(!timer.isEnding(at: after(115)))
        timer.check(at: after(500))
        #expect(!timer.isEnding(at: after(500))) // over isn't ending
    }

    @Test func zeroSecondsIsNoTimer() { #expect(RestTimer(seconds: 0, label: "", now: noon) == nil) }

    @Test func addsAndTakesOffTime() {
        var timer = timer()
        timer.add(15, at: after(10))
        #expect(timer.left(at: after(10)) == 125 && timer.total == 125)
        timer.add(-15, at: after(10))
        #expect(timer.left(at: after(10)) == 110 && timer.total == 125) // the bar doesn't jump back
        timer.add(-200, at: after(10))
        #expect(timer.isOver)
        timer.add(-15, at: after(11))
        #expect(timer.isOver)
        timer.add(15, at: after(20))
        #expect(timer.left(at: after(20)) == 15 && timer.total == 15)
    }

    @Test func pausesAndGoesOn() {
        var timer = timer()
        timer.togglePause(at: after(20))
        #expect(timer.isPaused && timer.left(at: after(900)) == 100)
        timer.add(15, at: after(900))
        #expect(timer.isPaused)
        timer.togglePause(at: after(1000))
        #expect(timer.end == after(1115))
        timer.togglePause(at: after(2000)) // it ended meanwhile: nothing to pause
        #expect(timer.isOver)
    }

    @Test func theSpanEndsAtTheEnd() {
        var timer = timer()
        timer.add(15, at: after(10))
        #expect(timer.span == after(10)...after(135))
    }

    @Test func eachSetGetsItsRest() throws {
        var settings = try log().settings // default 120, back squat 180
        var draft = try squatDraft()
        #expect(settings.rest(after: draft.sets[0], of: 1) == 60) // a warm-up
        #expect(settings.rest(after: draft.sets[1], of: 1) == 180)
        #expect(settings.rest(after: draft.sets[1], of: 2) == 120)
        settings.setRest(0, of: 1)
        #expect(settings.rest(after: draft.sets[1], of: 1) == 0)
        settings.setRest(nil, of: 1)
        #expect(settings.rest(after: draft.sets[1], of: 1) == 120)
        draft.toggleWarmup(draft.sets[1].id)
        #expect(settings.rest(after: draft.sets[1], of: 1) == 60)
    }

    @Test func showsMinutesAndSeconds() { #expect([125, 59.2, 0].map(clockText) == ["2:05", "1:00", "0:00"]) }

    @Test func theLockScreenShowsTheNextSet() throws {
        var draft = try squatDraft()
        #expect(draft.status(rest: 180)?.next?.text == "60 kg × 5")
        #expect(draft.status(rest: 180)?.next?.isWarmup == true)
        draft.toggleDone(draft.sets[0].id)
        draft.nudge(draft.next!.set.id, by: 2.5)
        let status = try #require(draft.status(rest: 180))
        #expect(status.next?.number == 2 && status.next?.text == "102.5 kg × 5" && status.toSave == 1 && status.count == 4)
        while let next = draft.next { draft.toggleDone(next.set.id) }
        #expect(draft.status(rest: 180)?.next == nil && draft.status(rest: 180)?.toSave == 4)
        #expect(LiftDraft(editing: try log().entries[0], in: UUID()).status(rest: 180) == nil) // changing an old lift is not training
        #expect(LiftDraft(sessionId: UUID()).status(rest: 180) == nil)
    }
}
