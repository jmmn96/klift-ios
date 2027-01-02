import Foundation
import Testing
@testable import KliftKit

/// Stretching towards a goal (klift ADR 0068). noon is Friday 25 December 2026.
private let friday = "2026-12-25", early = "6F9619FF-8B86-4011-B42D-00CF4FC964E1"
private let row = exercise(5, "Row", primary: ["lats"], secondary: ["biceps"])
private let pushed = entry(1, in: early, on: "2026-12-10", row, [set(80, 5), set(80, 5)])

private func plan(_ goal: String = "toe_touch", days: [Int] = [1, 3, 5], since: String = "2026-12-01") -> String {
    #"{"goal":"\#(goal)","days":\#(days),"started_on":"\#(since)"}"#
}
private func check(_ day: String, _ cm: Double?, goal: String = "toe_touch", left: Double? = nil, right: Double? = nil) -> String {
    func n(_ value: Double?) -> String { value.map { String($0) } ?? "null" }
    return #"{"goal":"\#(goal)","measured_on":"\#(day)","cm":\#(n(cm)),"left_cm":\#(n(left)),"right_cm":\#(n(right))}"#
}
private func stretched(_ n: Int, on day: String = friday, goal: String = "toe_touch", stage: Int = 1, hold: Int = 30, feel: String? = "good", kind: String = "stretching") -> String {
    let done = #"{"goal":"\#(goal)","stage":\#(stage),"hold_s":\#(hold),"feel":\#(feel.map { "\"\($0)\"" } ?? "null")}"#
    return #"{"id":"00000000-0000-0000-0003-0000000000\#(10 + n)","performed_on":"\#(day)","kind":"\#(kind)","title":"","duration_s":480,"rpe":null,"notes":"","created_at":"\#(day)T08:00:00Z","updated_at":"\#(day)T08:00:00Z","stretch":\#(done)}"#
}
private func planned(_ n: Int, _ day: String, _ kind: String = "other", title: String = "Stretching", for weekly: String? = nil, status: String = "planned") -> String {
    let run = kind == "run" ? "\"easy\"" : "null", on = weekly.map { "\"\($0)\"" } ?? "null"
    return #"{"id":"00000000-0000-0000-0002-00000000000\#(n)","planned_on":"\#(day)","kind":"\#(kind)","title":"\#(title)","notes":"","routine_id":null,"run_kind":\#(run),"distance_m":null,"duration_s":null,"source":"self","status":"\#(status)","steps":[],"weekly_on":\#(on)}"#
}
private func made(_ plan: String? = nil, checks: [String] = [], activities: [String] = [], planned: [String] = [], gym: [Int] = [], gymWeek: Bool = false,
                  level: String = "journal", entries: [String] = [pushed], knows: Bool = true, more sessions: [String] = []) throws -> Log {
    let profile = #"{"level":"\#(level)","gym_days":\#(gym),"crossfit_days":[],"runs_per_week":0,"weekly_run_m":null,"longest_run_m":null,"goal":"none","goal_on":null,"goal_time_s":null,"watch":"none"}"#
    let extra = (knows ? #","stretching":{"plan":\#(plan ?? "null"),"checks":[\#(checks.joined(separator: ","))]}"# : "") + (gymWeek ? #","gym_week":[]"# : "")
    let more = rest.replacingOccurrences(of: #""profile":null,"runs":[],"planned":[]"#, with: #""profile":\#(profile),"runs":[],"planned":[\#(planned.joined(separator: ","))],"activities":[\#(activities.joined(separator: ","))]\#(extra)"#)
    let json = #"{"bests":{},\#(more),"exercises":[\#(row)],"sessions":[\#(([session(early, "2026-12-10", title: "Pull")] + sessions).joined(separator: ","))],"entries":[\#(entries.joined(separator: ","))],"results":[]}"#
    return try API.decoder.decode(Log.self, from: Data(json.utf8))
}
private func first(_ log: Log) -> String {
    switch log.firstCard(DueMuscles(log, now: noon), now: noon) {
    case .planned(let plan): "planned \(plan.body.name)"
    case .suggestion(let suggestion): "suggestion \(suggestion.name)"
    case .done: "done"
    case .empty: "empty"
    default: "open"
    }
}
private func also(_ log: Log) -> [String] { log.alsoToday(DueMuscles(log, now: noon), now: noon).map(\.body.name) }

/// Whatever the language, what is stored, sent and compared stays English (klift ADR 0080).
@Suite struct SpanishDataTests {
    @Test func nothingSentChangesWithTheLanguage() throws {
        func sent() throws -> [String] {
            let log = try made(plan(since: "2026-12-23"), planned: [planned(1, friday, "gym", title: ""), planned(2, friday, "run", title: "")])
            let day = log.toDo(on: "2026-12-28")[0], gym = log.planned[0].body, run = log.planned[1].body
            let coder = JSONEncoder()
            coder.outputFormatting = .sortedKeys
            return [String(decoding: try coder.encode(day.body.checked()), as: UTF8.self), gym.apiName, run.apiName]
        }
        let english = try Language.$override.withValue(.english) { try sent() }
        let spanish = try Language.$override.withValue(.spanish) { try sent() }
        #expect(english == spanish)
        #expect(english[0].contains(#""title":"Stretching""#) && english[1] == "Gym" && english[2] == "Easy run")
    }

    @Test func aStretchingDayIsStillOneInSpanish() throws {
        try Language.$override.withValue(.spanish) {
            let today = try made(plan(since: "2026-12-23")).toDo(on: friday)
            #expect(today.map(\.body.isStretching) == [true])
            #expect(today.map(try made(plan(since: "2026-12-23"), activities: [stretched(1)]).isDone) == [true])
        }
    }
}

@Suite struct StretchRuleTests {
    @Test func theStageFollowsWhatIsLeft() {
        #expect([15.1, 15, 5.1, 5, 0].map(StretchGoal.toeTouch.stage) == [1, 2, 2, 3, 3])
        #expect([30.1, 30, 12.1, 12].map(StretchGoal.frontSplit.stage) == [1, 2, 2, 3])
        #expect([40.1, 40, 15.1, 15].map(StretchGoal.middleSplit.stage) == [1, 2, 2, 3])
        #expect(StretchGoal.toeTouch.stretches(stage: 2) == ["calf", "heel_up", "fold"])
        for goal in StretchGoal.allCases { for stage in 1...3 { #expect(goal.stretches(stage: stage).allSatisfy { Stretch.of($0).id == $0 }) } }
        #expect(StretchRoutine.allCases.allSatisfy { $0.stretches.allSatisfy { Stretch.of($0).id == $0 } } && Stretch.all.count == 20)
    }

    @Test func oneStiffDayDoesNotPutYouBack() throws {
        func stage(_ checks: [String]) throws -> Int { try made(checks: checks).stretchStage(of: .toeTouch) }
        #expect(try stage([]) == 1)
        #expect(try stage([check("2026-12-01", 14), check("2026-12-08", 18)]) == 2)
        #expect(try stage([check("2026-12-01", 4), check("2026-12-08", 18), check("2026-12-15", 19)]) == 1) // only the last two
        #expect(try made(checks: [check("2026-12-01", nil, goal: "front_split", left: 10, right: 31)]).stretchStage(of: .frontSplit) == 1) // the side with more to go
    }

    @Test func theSecondsFollowHowItFelt() throws {
        func next(_ history: [String]) throws -> [Int] { let next = try made(activities: history).nextHold(goal: .toeTouch, stage: 1, now: noon); return [next.seconds, next.change] }
        #expect(try next([]) == [30, 0])
        #expect(try next([stretched(1, on: "2026-12-20", hold: 30, feel: "easy")]) == [40, 10])
        #expect(try next([stretched(1, hold: 60, feel: "easy")]) == [60, 0])
        #expect(try next([stretched(1, hold: 40, feel: "too_much")]) == [30, -10])
        #expect(try next([stretched(1, hold: 20, feel: "too_much")]) == [20, 0])
        #expect(try next([stretched(1, hold: 30, feel: "good")]) == [30, 0])
        #expect(try next([stretched(1, on: "2026-12-20", hold: 30), stretched(2, on: "2026-12-23", hold: 30)]) == [40, 10])
        #expect(try next([stretched(1, on: "2026-12-20", hold: 30), stretched(2, on: "2026-12-23", hold: 40)]) == [40, 0])
        #expect(try next([stretched(1, on: "2026-12-04", hold: 50)]) == [50, 0]) // 21 days ago
        #expect(try next([stretched(1, on: "2026-12-03", hold: 50)]) == [30, 0]) // 22
        // Another stage, another goal, no answer or a feel of a newer version: not looked at
        #expect(try next([stretched(1, stage: 2, hold: 50), stretched(2, goal: "front_split", hold: 50), stretched(3, hold: 50, feel: nil), stretched(4, hold: 50, feel: "great")]) == [30, 0])
    }

    @Test func theDonePageSaysWhatAnAnswerDoes() throws {
        let log = try made(activities: [stretched(1, on: "2026-12-23", hold: 30)])
        let session = log.stretchSession(.toeTouch, now: noon)
        #expect(session.stage == 1 && session.holdS == 30)
        #expect(StretchFeel.allCases.map { log.holdChange(after: $0, in: session, now: noon) } == [10, 10, -10]) // good for the second time
        #expect(try made().holdChange(after: .good, in: session, now: noon) == 0)
        #expect(log.holdChange(after: .easy, in: StretchSession(.legs), now: noon) == nil)
    }

    @Test func measuring() throws {
        var draft = StretchCheckDraft(.toeTouch)
        #expect(throws: DraftProblem(message: "Fill in how many cm")) { try draft.check(on: friday) }
        for wrong in ["151", "-1", "ten"] {
            draft.cm = wrong
            #expect(throws: DraftProblem(message: "Between 0 and 150 cm")) { try draft.check(on: friday) }
        }
        draft.cm = "12,45"
        #expect(try draft.check(on: friday).cm == 12.5)
        var split = StretchCheckDraft(.frontSplit)
        split.left = "24"
        #expect(try split.check(on: friday) == StretchCheck(goal: .frontSplit, measuredOn: friday, leftCm: 24))
        #expect(StretchCheckDraft(.middleSplit).isEmpty)
    }

    @Test func progress() throws {
        #expect(try StretchProgress(made(), now: noon) == nil)
        let none = try #require(StretchProgress(made(plan()), now: noon))
        #expect(none.latest == nil && none.toGo.isEmpty && none.closer == nil && none.wantsCheck && none.stage == 1 && !none.isReached)
        let one = try #require(StretchProgress(made(plan(), checks: [check("2026-12-12", 18)]), now: noon))
        #expect(one.closer == nil && !one.wantsCheck && one.toGo.map(\.cm) == [18])
        let two = try #require(StretchProgress(made(plan(), checks: [check("2026-11-03", 18), check("2026-12-11", 0)]), now: noon))
        #expect(two.closer?.map(\.cm) == [18] && two.wantsCheck && two.isReached && two.points.map(\.cm) == [18, 0]) // 14 days old
        let split = try #require(StretchProgress(made(plan("front_split"), checks: [
            check("2026-11-03", nil, goal: "front_split", left: 30), check("2026-12-01", nil, goal: "front_split", left: 27, right: 20),
            check("2026-12-24", nil, goal: "front_split", left: 24, right: 18)]), now: noon))
        #expect(split.toGo.map(\.cm) == [24, 18] && split.closer?.map(\.cm) == [6, 2] && split.points.map(\.cm) == [30, 27, 24])
    }

    @Test func adviceWhenItStandsStill() throws {
        func advice(_ done: Int, days: [Int] = [1, 3, 5], now cm: Double = 17, since: String = "2026-11-01") throws -> StretchProgress.Advice? {
            // Mondays, Wednesdays and Fridays after 27 November up to 25 December: 12 of them
            let all = ["11-30", "12-02", "12-04", "12-07", "12-09", "12-11", "12-14", "12-16", "12-18", "12-21", "12-23", "12-25"]
            let log = try made(plan(days: days, since: since), checks: [check("2026-11-27", 18), check("2026-12-25", cm)],
                               activities: all.prefix(done).enumerated().map { stretched($0.offset, on: "2026-\($0.element)") })
            return StretchProgress(log, now: noon)?.advice
        }
        #expect(try advice(4) == .missed(done: 4, planned: 12))
        #expect(try advice(4)?.text == "You did 4 of the 12 planned sessions. That is most likely why it stands still.")
        #expect(try advice(8) == .missed(done: 8, planned: 12)) // 67%
        #expect(try advice(9) == .addDay(days: 3))
        #expect(try advice(9)?.text == "It stands still with 3 days a week. One day more can help.")
        #expect(try advice(12, days: [1, 2, 3, 4, 5]) == .missed(done: 12, planned: 20))
        #expect(try advice(12, days: [1, 3, 5], now: 16.1) == .addDay(days: 3)) // 1.9 cm
        #expect(try advice(4, now: 16) == nil) // 2 cm closer
        #expect(try advice(4, now: 0) == nil) // reached
        #expect(try advice(4, since: "2026-12-01") == nil) // the plan is younger than the older check
        let close = try made(plan(), checks: [check("2026-11-28", 18), check("2026-12-25", 18)])
        #expect(StretchProgress(close, now: noon)?.advice == nil) // 27 days
        let five = try made(plan(days: [1, 2, 3, 4, 5]), checks: [check("2026-12-25", 18), check("2027-01-22", 18)],
                            activities: (0..<28).map { stretched($0, on: calendarDay(noon, addingDays: $0 + 1)) })
        #expect(StretchProgress(five, now: noon)?.advice == nil) // five days a week: nothing to add
    }
}

@Suite struct StretchClockTests {
    private let session = StretchSession(.toeTouch, stage: 1, holdS: 30)
    private func at(_ seconds: Double) -> Date { noon.addingTimeInterval(seconds) }

    @Test func theOrder() {
        #expect(session.holds.map { "\($0.stretch) \($0.side?.rawValue ?? "-") \($0.round)" }.prefix(5) == ["calf L 1", "calf R 1", "calf L 2", "calf R 2", "strap L 1"])
        #expect(session.holds.count == 10 && session.stretches.map(\.id) == ["calf", "strap", "soft_fold"])
        #expect((0..<10).map(session.ready(before:)) == [10, 5, 5, 5, 10, 5, 5, 5, 10, 5])
        #expect(session.seconds == 365 && session.minutes == 7)
        #expect(Stretch.of("calf").text(of: .left) == "Left leg back" && Stretch.of("chest").text(of: .right) == "Right hand on the wall" && Stretch.of("fold").text(of: nil) == nil)
    }

    @Test func thePhasesFollowTheClock() {
        let clock = StretchClock(session, now: noon)
        #expect(clock.phase(at: noon) == .ready(0, left: 10))
        #expect(clock.phase(at: at(9.5)) == .ready(0, left: 1))
        #expect(clock.phase(at: at(10)) == .hold(0, left: 30))
        #expect(clock.phase(at: at(39.9)) == .hold(0, left: 1))
        #expect(clock.phase(at: at(40)) == .ready(1, left: 5))
        #expect(clock.phase(at: at(365)) == .done && clock.seconds(at: at(5000)) == 365 && clock.held(at: at(5000)) == 10)
        #expect(clock.held(at: at(39.9)) == 0 && clock.held(at: at(40)) == 1)
        #expect(clock.part(at: at(73)) == 0.2)
    }

    @Test func aPauseStopsItAlsoOverMidnight() throws {
        var clock = StretchClock(session, now: noon)
        clock.pause(at: at(20))
        #expect(clock.isPaused && clock.phase(at: at(86_400)) == .hold(0, left: 20) && clock.seconds(at: at(86_400)) == 20)
        clock = try JSONDecoder().decode(StretchClock.self, from: JSONEncoder().encode(clock)) // as kept on the phone
        clock.resume(at: at(86_400))
        #expect(clock.phase(at: at(86_420)) == .ready(1, left: 5) && clock.held(at: at(86_420)) == 1 && clock.seconds(at: at(86_420)) == 40)
    }

    @Test func aClosedAppLosesOneHoldAtMost() throws {
        var clock = StretchClock(session, now: noon)
        clock.keep(at: at(40.1)) // the first hold is over
        #expect(!clock.isPaused && clock.phase(at: at(60)) == .hold(1, left: 15) && clock.held(at: at(60)) == 1 && clock.seconds(at: at(60)) == 60)
        // iOS closed it at 60 s, and it opens an hour later
        clock = try JSONDecoder().decode(StretchClock.self, from: JSONEncoder().encode(clock))
        clock.stop()
        #expect(clock.isPaused && clock.phase(at: at(3600)) == .ready(1, left: 5) && clock.held(at: at(3600)) == 1 && clock.seconds(at: at(3600)) == 40)
        clock.keep(at: at(3700)) // paused: nothing happens
        #expect(clock.isPaused && clock.seconds(at: at(3700)) == 40)
    }

    @Test func skipAndBack() {
        var clock = StretchClock(session, now: noon)
        clock.skip(at: at(5)) // from "get ready"
        #expect(clock.phase(at: at(5)) == .ready(1, left: 5) && clock.held(at: at(5)) == 0 && clock.seconds(at: at(5)) == 5)
        clock.skip(at: at(15)) // in the hold
        #expect(clock.phase(at: at(15)) == .ready(2, left: 5) && clock.held(at: at(15)) == 0 && clock.seconds(at: at(15)) == 15)
        clock.back(at: at(18)) // 3 s in: the start of this one
        #expect(clock.phase(at: at(18)) == .ready(2, left: 5))
        clock.back(at: at(20.9)) // within its first 3 s: the one before
        #expect(clock.phase(at: at(20.9)) == .ready(1, left: 5))
        clock.back(at: at(20.9))
        clock.back(at: at(20.9))
        #expect(clock.phase(at: at(20.9)) == .ready(0, left: 10)) // no earlier one
        #expect(clock.held(at: at(60.9)) == 1) // held to its end after all
        clock.pause(at: at(60.9))
        for _ in 0..<12 { clock.skip(at: at(70)) }
        #expect(clock.phase(at: at(70)) == .done && clock.held(at: at(70)) == 1 && clock.isPaused)
        clock.back(at: at(70))
        #expect(clock.phase(at: at(70)) == .ready(9, left: 5) && clock.held(at: at(70)) == 1)
    }
}

@Suite struct StretchDayTests {
    @Test func aLogWithoutItOrWithANewerGoalStillOpens() throws {
        let old = try made(level: "lifts", knows: false)
        #expect(old.stretching == nil && !old.knowsStretching && !old.hasSchedule)
        let newer = try made(plan("back_bend"), checks: [check("2026-12-01", 9, goal: "back_bend"), check("2026-12-02", 14)],
                             activities: [stretched(1, goal: "back_bend", feel: "great")])
        #expect(newer.knowsStretching && newer.stretchPlan == nil && newer.stretching?.checks.map(\.toGo) == [14])
        #expect(newer.activities[0].stretch == StretchDone(goal: nil, stage: 1, holdS: 30, feel: nil))
    }

    @Test func theCopyOnThePhoneKeepsIt() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let log = try made(plan("front_split"), checks: [check("2026-12-02", nil, goal: "front_split", right: 14.5)], activities: [stretched(1, feel: nil)])
        try LogCopy(folder: folder).save(log)
        let copy = try #require(LogCopy(folder: folder).load())
        #expect(copy.stretching == log.stretching && copy.activities == log.activities)
    }

    @Test func theDaysRepeatEveryWeek() throws {
        let log = try made(plan(since: "2026-12-23"))
        #expect(log.hasSchedule && !log.hasGymWeek)
        #expect(log.toDo(on: "2026-12-21").isEmpty) // before it started
        #expect(log.toDo(on: "2026-12-23").map(\.body.name) == ["Stretching"] && log.toDo(on: "2026-12-24").isEmpty)
        #expect(log.upcoming(now: noon).prefix(3).map(\.body.plannedOn) == ["2026-12-25", "2026-12-28", "2026-12-30"])
        #expect(log.nextPlanned(now: noon)?.day == "2026-12-28" && log.months(now: noon) == 0...1)
        let today = log.toDo(on: friday)[0]
        #expect(today.isWeekly && today.body.isStretching && today.body.weeklyOn == friday && today.id.uuidString.hasPrefix("00000000-0000-4000-8003-"))
        #expect(try today.body.checked().weeklyOn == friday)
        var yoga = today.body
        yoga.title = "Yoga"
        #expect(try yoga.checked().weeklyOn == nil)
    }

    @Test func oneDateCanBeDifferent() throws {
        func days(_ row: String) throws -> [String] { try made(plan(), planned: [row]).upcoming(now: noon).prefix(2).map { "\($0.body.plannedOn.suffix(5)) \($0.body.name)" } }
        #expect(try days(planned(1, "2026-12-26", for: friday)) == ["12-26 Stretching", "12-28 Stretching"]) // moved
        #expect(try days(planned(1, friday, for: friday, status: "skipped")) == ["12-28 Stretching", "12-30 Stretching"])
        #expect(try days(planned(1, friday, for: friday, status: "done")) == ["12-28 Stretching", "12-30 Stretching"])
        #expect(try days(planned(1, friday, title: "Yoga")) == ["12-25 Yoga", "12-25 Stretching"]) // another activity doesn't take its place
        #expect(try made(plan(), planned: [planned(1, friday, for: friday, status: "skipped")]).skipped(on: friday).count == 1)
        #expect(try made(plan(), activities: [stretched(1)]).toDo(on: friday).isEmpty) // done by a logged one
    }

    @Test func stretchingGoesLastAndTakesTheCardOnlyAlone() throws {
        let gymRow = planned(1, friday, "gym", title: "Legs"), alone = try made(plan())
        #expect(try made(plan(), planned: [planned(2, friday), gymRow]).toDo(on: friday).map(\.body.name) == ["Legs", "Stretching"])
        let both = try made(plan(), planned: [gymRow])
        #expect(first(both) == "planned Legs" && also(both) == ["Stretching"] && both.stretchLater(now: noon))
        // Nothing but stretching, and nothing trained: what to lift comes first
        #expect(first(alone) == "suggestion Pull" && also(alone) == ["Stretching"] && !alone.stretchLater(now: noon))
        #expect(first(try made(plan(), entries: [])) == "planned Stretching") // nothing to suggest
        #expect(first(try made(plan(), gym: [1], gymWeek: true)) == "planned Stretching") // a gym week says it is a rest day
        let late = "6F9619FF-8B86-4011-B42D-00CF4FC964E2"
        let trained = try made(plan(), entries: [pushed, entry(2, in: late, on: friday, row, [set(80, 5)])], more: [session(late, friday)])
        #expect(first(trained) == "planned Stretching" && also(trained).isEmpty)
        // A gym day without a routine: the suggestion takes its place, and stretching stays
        let gymDay = try made(plan(), gym: [5], gymWeek: true)
        #expect(first(gymDay) == "suggestion Pull" && also(gymDay) == ["Stretching"])
        // The widget has both days in its plan: today doesn't drop out because the card has a suggestion
        let onlyStretching = Glance(alone, me: Me(), now: noon).days[0], filledIn = Glance(gymDay, me: Me(), now: noon).days[0]
        #expect(onlyStretching.isPlan && onlyStretching.title == "Stretching" && onlyStretching.also.isEmpty)
        #expect(filledIn.isPlan && filledIn.title == "Pull" && filledIn.also == ["Stretching"])
    }

    @Test func itIsNotATrainedDay() throws {
        let log = try made(activities: [stretched(1, on: "2026-10-02"), stretched(2, on: "2026-12-22")], entries: [])
        let week = TrainingWeek(log, now: noon)
        #expect(week.trainedDays == 0 && week.activities == 0 && week.stretches == 1 && week.minutes == 0 && week.days[1].hasLog && !week.days[1].isTrained)
        #expect(log.plates(of: week)[1].state == .rest)
        #expect(log.months(now: noon).lowerBound == -2 && log.firstWeek(now: noon) == -12 && log.monthToOffer(now: noon) == nil)
        #expect(MonthReview(log, month: 0, now: noon).minutes == 0 && MonthReview(log, month: 0, now: noon).trainedDays == 1) // the session of the 10th
        #expect(first(try made(activities: [stretched(1)], entries: [])) == "empty") // not "done"
        // A planned stretching day is no planned plate either
        let ahead = try made(plan(), entries: [])
        #expect(ahead.plates(of: TrainingWeek(ahead, week: 1, now: noon)).allSatisfy { $0.state == .rest })
        #expect(Glance(ahead, me: Me(), now: noon).days[0].title == "Stretching" && Glance(ahead, me: Me(), now: noon).days[3].title == "Stretching")
    }

    @Test func theActivityKeepsWhatItWas() throws {
        let log = try made(activities: [stretched(1, hold: 40, feel: "easy")])
        var draft = ActivityDraft(editing: log.activities[0])
        #expect(try draft.body().stretch == StretchDone(goal: .toeTouch, stage: 1, holdS: 40, feel: .easy) && log.activities[0].name == "Stretching")
        draft.kind = .yoga
        #expect(try draft.body().stretch == nil)
        #expect(ActivityKind(named: "stretching") == .stretching && !ActivityKind.stretching.asksAboutLegs)
    }

    @Test func whatIsSent() async throws {
        let sent = try #require(String(data: API.encoder.encode(StretchDone(goal: nil, stage: nil, holdS: 30, feel: nil)), encoding: .utf8))
        #expect(sent.contains(#""hold_s":30"#) && sent.contains(#""goal":null"#) && sent.contains(#""feel":null"#))
        let planned = try #require(String(data: API.encoder.encode(StretchPlan(goal: .frontSplit, days: [5, 1], startedOn: friday)), encoding: .utf8))
        #expect(planned.contains(#""goal":"front_split""#) && planned.contains(#""days":[1,5]"#) && planned.contains(#""started_on":"2026-12-25""#))
    }
}
