import Foundation
import Testing
@testable import KliftKit

/// noon is Friday 25 December 2026.
private func run(_ n: Int, _ day: String, _ metres: Int, seconds: Int = 1800, start: String = "null", source: String = "manual", external: String = "null") -> String {
    #"{"id":"00000000-0000-0000-0001-00000000000\#(n)","performed_on":"\#(day)","started_at":\#(start),"distance_m":\#(metres),"duration_s":\#(seconds),"kind":"easy","ascent_m":12,"avg_hr":150,"rpe":6.5,"notes":"","source":"\#(source)","external_id":\#(external),"created_at":"\#(day)T10:00:00Z","updated_at":"\#(day)T10:00:00Z"}"#
}
private func planned(_ n: Int, _ day: String, _ kind: String = "run", metres: Int? = 5000, runKind: String = "easy", title: String = "", source: String = "klift", status: String = "planned", steps: String = "") -> String {
    let isRun = kind == "run"
    return #"{"id":"00000000-0000-0000-0002-00000000000\#(n)","planned_on":"\#(day)","kind":"\#(kind)","title":"\#(title)","notes":"","routine_id":null,"run_kind":\#(isRun ? "\"\(runKind)\"" : "null"),"distance_m":\#(isRun ? metres.map(String.init) ?? "null" : "null"),"duration_s":null,"source":"\#(source)","status":"\#(status)","steps":[\#(steps)],"created_at":"\#(day)T10:00:00Z","updated_at":"\#(day)T10:00:00Z"}"#
}
private let profile = #"{"level":"runs","gym_days":[6],"crossfit_days":[1,3,5],"runs_per_week":3,"weekly_run_m":24000,"longest_run_m":12000,"goal":"half","goal_on":"2027-03-28","goal_time_s":6600,"watch":"garmin","updated_at":"2026-12-20T10:00:00Z"}"#
private func json(runs: [String] = [], planned: [String] = [], profile: String = "null") -> String {
    logJSON().replacingOccurrences(of: #""profile":null,"runs":[],"planned":[]"#, with: #""profile":\#(profile),"runs":[\#(runs.joined(separator: ","))],"planned":[\#(planned.joined(separator: ","))]"#)
}
private func log(runs: [String] = [], planned: [String] = [], profile: String = "null") throws -> Log {
    try API.decoder.decode(Log.self, from: Data(json(runs: runs, planned: planned, profile: profile).utf8))
}
private let steps = #"{"block":1,"repeats":1,"kind":"warmup","distance_m":1500,"duration_s":null},{"block":2,"repeats":6,"kind":"work","distance_m":400,"duration_s":null},{"block":2,"repeats":6,"kind":"recovery","distance_m":null,"duration_s":90},{"block":3,"repeats":1,"kind":"cooldown","distance_m":1000,"duration_s":null}"#

@Suite struct RunTests {
    @Test func readsRunsTheScheduleAndTheProfile() throws {
        let log = try log(runs: [run(1, "2026-12-22", 8200, seconds: 2706)], planned: [planned(1, "2026-12-29", runKind: "intervals", steps: steps)], profile: profile)
        #expect(log.runs[0].pace == "5:30 /km" && log.runs[0].avgHr == 150 && kilometres(8200) == "8.2 km" && clock(3725) == "1:02:05")
        #expect(log.planned[0].body.stepText == "Warm-up 1.5 km · 6 × (400 m, 1:30 easy) · Cool-down 1 km" && log.planned[0].body.name == "Intervals 5 km")
        #expect(log.profile?.goal == .half && log.profile?.crossfitDays == [1, 3, 5] && log.showsRuns && log.plansRuns)
        #expect(try !KliftKitTests.log().showsRuns)
        // a kind from a newer server is just a run
        #expect(try API.decoder.decode(Log.self, from: Data(json(runs: [run(1, "2026-12-22", 5).replacingOccurrences(of: "easy", with: "trail")]).utf8)).runs[0].kind == .other)
    }

    @Test func theCopyKeepsThem() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let log = try log(runs: [run(1, "2026-12-22", 8200)], planned: [planned(1, "2026-12-29", steps: steps)], profile: profile)
        try LogCopy(folder: folder).save(log)
        let back = try #require(LogCopy(folder: folder).load())
        #expect(back.runs == log.runs && back.planned == log.planned && back.profile == log.profile)
    }

    @Test func aRunMakesATrainedDayAndAPlanDoesNot() throws {
        let log = try log(runs: [run(1, "2026-12-22", 8000), run(2, "2026-12-26", 21_000), run(3, "2026-12-13", 5000)], planned: [planned(1, "2026-12-24"), planned(2, "2026-12-27")])
        let week = TrainingWeek(log, now: noon)
        #expect(week.days.map(\.isTrained) == [true, true, false, false, true, true, false]) // the 21st and the 25th have a session
        #expect(week.trainedDays == 4 && week.runs == 2 && week.runM == 29_000 && week.minutes == 60)
        #expect(week.days[3].planned.count == 1 && week.days[6].planned.count == 1 && week.groups.map(\.group) == [.legs])
        #expect(TrainingWeek(log, week: -1, now: noon).trainedDays == 0 && log.firstWeek(now: noon) == -2)
        #expect(log.lastWeek(now: noon) == 4)
    }

    @Test func aPlannedDayIsDoneWhenYouTrain() throws {
        let log = try log(runs: [run(1, "2026-12-22", 8000)], planned: [
            planned(1, "2026-12-22"), planned(2, "2026-12-21", "gym"), planned(3, "2026-12-21", "crossfit"), planned(4, "2026-12-26", status: "skipped"), planned(5, "2026-12-28"), planned(6, "2026-12-30"),
        ])
        #expect(log.planned.map(log.isDone) == [true, true, false, false, false, false]) // lifts that day, but no WOD
        #expect(log.toDo(on: "2026-12-21").map(\.body.kind) == [.crossfit] && log.toDo(on: "2026-12-26").isEmpty)
        #expect(log.nextPlanned(now: noon)?.day == "2026-12-28" && log.hasRunPlan(now: noon))
    }

    @Test func anAcceptedPlanReplacesOnlyWhatKliftPlannedAndIsStillToDo() throws {
        var log = try log(planned: [planned(1, "2026-12-24"), planned(2, "2026-12-26"), planned(3, "2026-12-27", source: "self"), planned(4, "2026-12-28", status: "done")])
        let new = try API.decoder.decode(PlannedWorkout.self, from: Data(planned(5, "2026-12-29").utf8))
        log.accept([new], from: "2026-12-25")
        #expect(log.planned.map { $0.id.uuidString.suffix(1) } == ["1", "3", "4", "5"])
    }

    @Test func showsThePaceAndKeepsItWhenOnlyTheDayIsMarked() throws {
        let paced = steps.replacingOccurrences(of: #""kind":"work""#, with: #""kind":"work","pace_fast_s":274,"pace_slow_s":285"#)
        let intervals = try API.decoder.decode(PlannedWorkout.self, from: Data(planned(1, "2026-12-29", runKind: "intervals", steps: paced).utf8)).body
        #expect(intervals.stepText == "Warm-up 1.5 km · 6 × (400 m at 4:34–4:45 /km, 1:30 easy) · Cool-down 1 km" && intervals.pace == nil)
        let json = planned(1, "2026-12-29").replacingOccurrences(of: #""source""#, with: #""pace_fast_s":348,"pace_slow_s":381,"source""#)
        var easy = try API.decoder.decode(PlannedWorkout.self, from: Data(json.utf8)).body
        #expect(easy.pace == "5:48–6:21 /km")
        easy.status = "done"
        let sent = try #require(try JSONSerialization.jsonObject(with: API.encoder.encode(easy.checked())) as? [String: Any])
        #expect(sent["pace_fast_s"] as? Int == 348 && sent["pace_slow_s"] as? Int == 381)
        easy.change(distance: 9000, .easy)
        #expect(easy.pace != nil) // an easy run is as easy when it is longer
        easy.change(distance: 9000, .tempo)
        #expect(easy.pace == nil)
        #expect(try API.decoder.decode(PlannedWorkout.self, from: Data(planned(1, "2026-12-29").utf8)).body.pace == nil) // an older server
    }

    @Test func aGoalPaceIsATimeAndBack() {
        #expect(RunGoal.half.time(atPace: 312) == 6582 && RunGoal.half.pace(forTime: 6582) == 312 && RunGoal.half.pace(forTime: 6600) == 313)
        for goal in RunGoal.allCases where goal.isRace {
            for pace in 180...600 { #expect(goal.time(atPace: pace).flatMap(goal.pace) == pace) } // typed as a pace, it opens as that pace
        }
        #expect(RunGoal.fitness.time(atPace: 300) == nil && !RunGoal.none.isRace)
    }

    @Test func readsTheGoalCheck() async throws {
        let answer = #"{"based_on":"goal","goal_time_s":5400,"estimate_s":6661,"too_fast":true,"paces":{"easy":{"fast_s":300,"slow_s":330},"tempo":{"fast_s":250,"slow_s":260},"intervals":{"fast_s":230,"slow_s":240}},"weekly_m":27000,"longest_m":16000,"from_log":true}"#
        let check = try #require(try await SaveTests().api(FakeHTTP([(answer, 200)])).goalCheck(from: "2026-12-25"))
        #expect(check.tooFast && check.suggestedS == 6720 && check.paces.easy?.text == "5:00–5:30 /km" && check.paces.race == nil && check.weeklyM == 27_000 && check.fromLog == true)
        #expect(try await SaveTests().api(FakeHTTP([("{}", 404)])).goalCheck(from: "2026-12-25") == nil)
    }

    @Test func warnsWhenTheRaceIsOutOfReach() throws {
        func plan(_ long: Int, race: Int = 10_000) -> [PlannedBody] {
            var a = PlannedBody(on: "2027-01-03", .run), b = PlannedBody(on: "2027-02-07", .run)
            (a.runKind, a.distanceM, b.runKind, b.distanceM) = (.long, long, .race, race)
            return [a, b]
        }
        #expect(try log().raceGap(in: plan(3_300), now: noon) == RaceGap(longest: 3_300, race: 10_000))
        #expect(try log().raceGap(in: plan(6_000), now: noon) == nil && log().raceGap(in: Array(plan(3_000).prefix(1)), now: noon) == nil)
        // the last week before the race: the long run is behind you, in the log or in your answers
        #expect(try log(runs: [run(1, "2026-12-06", 18_000)]).raceGap(in: plan(5_000, race: 21_100), now: noon) == nil)
        #expect(try log(runs: [run(1, "2026-10-06", 18_000)], profile: profile).raceGap(in: plan(5_000, race: 21_100), now: noon) != nil)
        #expect(try log(profile: profile.replacingOccurrences(of: "12000", with: "15000")).raceGap(in: plan(5_000, race: 21_100), now: noon) == nil)
    }

    @Test func changingAPlannedRunDropsWhatNoLongerFits() throws {
        var body = try API.decoder.decode(PlannedWorkout.self, from: Data(planned(1, "2026-12-29", runKind: "intervals", title: "6 × 400 m", steps: steps).utf8)).body
        body.change(distance: 5000, .intervals)
        #expect(body.name == "6 × 400 m" && body.steps.count == 4)
        body.change(distance: 7000, .easy)
        #expect(body.name == "Easy run 7 km" && body.steps.isEmpty)
        body.kind = .gym
        #expect(try body.checked().distanceM == nil && body.checked().runKind == nil)
    }

    @Test func aRunOfKliftBecomesYourGymDay() throws {
        let log = try log()
        var saved = try API.decoder.decode(PlannedWorkout.self, from: Data(planned(1, "2026-12-29", runKind: "intervals", title: "6 × 400 m", steps: steps).utf8)).body
        (saved.source, saved.notes) = ("klift", "Fast but even.")
        var body = saved
        body.change(to: .gym, saved: saved, in: log)
        #expect(body.name == "Gym" && body.notes.isEmpty && body.source == "self") // the next run plan would delete one of Klift's
        body.change(to: .crossfit, saved: saved, in: log)
        #expect(body.name == "WOD" && body.source == "self")
        body.change(to: .run, saved: saved, in: log)
        #expect(body == saved)

        // what you wrote stays
        (body.title, body.notes) = ("With Ana", "Bring shoes")
        body.change(to: .gym, saved: saved, in: log)
        #expect(body.title == "With Ana" && body.notes == "Bring shoes")

        // and so does everything of a run you planned
        saved.source = "self"
        body = saved
        body.change(to: .gym, saved: saved, in: log)
        #expect(body.title == "6 × 400 m" && body.notes == "Fast but even.")
    }
}

@Suite struct HealthRunTests {
    let start = noon.addingTimeInterval(-3 * 86_400) // Tuesday the 22nd
    func found(_ id: Int, _ metres: Double, after seconds: Double = 0, minutes: Double = 30) -> HealthRun {
        HealthRun(id: UUID(uuidString: "00000000-0000-0000-0003-00000000000\(id)")!, start: start.addingTimeInterval(seconds), seconds: minutes * 60, metres: metres)
    }

    @Test func aRunComesInOnce() throws {
        let new = try log(planned: [planned(1, calendarDay(start), runKind: "tempo")]).missing([found(1, 6012.4)], ignored: [])
        #expect(new.count == 1 && new[0].distanceM == 6012 && new[0].durationS == 1800 && new[0].source == "health" && new[0].kind == .tempo)
        let known = #""\#(found(1, 1).id.uuidString)""#
        #expect(try log(runs: [run(1, calendarDay(start), 6012, source: "health", external: known)]).missing([found(1, 6012)], ignored: []).isEmpty)
        #expect(try log().missing([found(1, 6012)], ignored: [found(1, 1).id.uuidString]).isEmpty) // deleted in Klift before
    }

    @Test func twoWatchesOrATypedRunAreOneRun() throws {
        #expect(try log().missing([found(1, 6000), found(2, 6050, after: 20)], ignored: []).count == 1)
        #expect(try log().missing([found(1, 6000), found(2, 3000, after: 4000)], ignored: []).count == 2)
        #expect(try log(runs: [run(1, calendarDay(start), 6000)]).missing([found(1, 6200), found(2, 9000, after: 4000)], ignored: []).map(\.distanceM) == [9000])
        #expect(try log().missing([found(1, 20), found(2, 5000, minutes: 0)], ignored: []).isEmpty) // no real run
    }
}

@Suite struct RunSaveTests {
    let made = run(7, "2026-12-25", 8000, seconds: 2700)
    func draft() -> RunDraft {
        var draft = RunDraft(today: "2026-12-25")
        (draft.distance, draft.minutes, draft.rpe) = ("8,0", "45", "6.5")
        return draft
    }

    @Test func saysWhatIsMissing() throws {
        #expect(!RunDraft(today: "2026-12-25").isDirty)
        let cases: [((inout RunDraft) -> Void, String)] = [({ $0.distance = "" }, "Enter the distance in km"), ({ $0.minutes = "" }, "Enter the time"), ({ $0.seconds = "75" }, "Seconds run from 0 to 59"),
                                  ({ $0.rpe = "11" }, "RPE runs from 1 to 10"), ({ $0.heartRate = "12" }, "Check the heart rate")]
        for (change, message) in cases {
            var wrong = draft()
            change(&wrong)
            #expect(throws: DraftProblem(message: message)) { try wrong.body() }
        }
        #expect(try draft().body() == RunBody(performedOn: "2026-12-25", distanceM: 8000, durationS: 2700, rpe: 6.5, feel: 0))
    }

    @Test func editingKeepsWhatYouDontSee() throws {
        let old = try log(runs: [run(1, "2026-12-22", 8250, seconds: 3725, start: #""2026-12-22T06:00:00Z""#)]).runs[0]
        var edit = RunDraft(editing: old)
        let same = try edit.body()
        #expect(same.distanceM == 8250 && same.durationS == 3725 && same.ascentM == 12 && same.startedAt == old.startedAt)
        edit.day = "2026-12-23"
        #expect(try edit.body().startedAt == nil)
    }

    @Test func aLostAnswerDoesNotMakeTwoRuns() async throws {
        let http = FakeHTTP([("{}", 200), ("", 504), (json(runs: [made]), 200), (made, 200)])
        let saved = try await SaveTests().api(http).save(draft(), in: log()) { _ in }
        #expect(saved.distanceM == 8000)
        #expect(await SaveTests().calls(http).filter { $0.hasPrefix("POST") }.count == 1)
    }

    @Test func aLaterTryTakesOnlyARunOfThatDay() async throws {
        actor Kept { var drafts: [RunDraft] = []; func add(_ draft: RunDraft) { drafts.append(draft) } }
        let kept = Kept(), other = run(8, "2026-12-24", 5000)
        _ = try? await SaveTests().api(FakeHTTP([("{}", 200), ("", 504)])).save(draft(), in: log()) { await kept.add($0) }
        var again = try #require(await kept.drafts.last)
        again.distance = "9" // corrected before trying again
        let elsewhere = FakeHTTP([(json(runs: [other]), 200), (made, 201)])
        _ = try await SaveTests().api(elsewhere).save(again, in: log()) { _ in }
        #expect(await SaveTests().calls(elsewhere) == ["GET bootstrap", "POST runs"])
        let arrived = FakeHTTP([(json(runs: [other, made]), 200), (made, 200)])
        _ = try await SaveTests().api(arrived).save(again, in: log()) { _ in }
        #expect(await SaveTests().calls(arrived) == ["GET bootstrap", "PUT 00000000-0000-0000-0001-000000000007"])
    }

    @Test func theProfileGoesBackWhole() async throws {
        let http = FakeHTTP([("{}", 200), (profile, 200)])
        let old = try #require(try log(profile: profile).profile)
        #expect(try await SaveTests().api(http).save(old) == old)
        let data = try #require(await http.asked.last?.httpBody)
        let sent = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(sent["goal_time_s"] as? Int == 6600 && sent["watch"] as? String == "garmin" && sent["weekly_run_m"] as? Int == 24_000 && sent["runs_per_week"] as? Int == 3)
    }

    @Test func asksForAProposalWithTheDayOfThePhone() async throws {
        let body = planned(1, "2026-12-26", steps: steps), http = FakeHTTP([("[\(body)]", 200)])
        #expect(try await SaveTests().api(http).proposal(from: "2026-12-25").map(\.distanceM) == [5000])
        #expect(await http.asked.last?.url?.absoluteString == "https://klift.example/api/v1/plan/runs?start=2026-12-25")
    }
}
