import Foundation
import Testing
@testable import KliftKit

/// What the home page draws (klift ADR 0067). noon is Friday 25 December 2026.
private func training(_ sessions: [String], _ entries: [String], runs: [String] = [], planned: [String] = [], bests: String = "{}", lift: String = squat) throws -> Log {
    let profile = #"{"level":"journal","gym_days":[],"crossfit_days":[],"runs_per_week":0,"weekly_run_m":null,"longest_run_m":null,"goal":"none","goal_on":null,"goal_time_s":null,"watch":"none"}"#
    let more = rest.replacingOccurrences(of: #""profile":null,"runs":[],"planned":[]"#, with: #""profile":\#(profile),"runs":[\#(runs.joined(separator: ","))],"planned":[\#(planned.joined(separator: ","))]"#)
    return try API.decoder.decode(Log.self, from: Data(#"{"me":{},"bests":\#(bests),\#(more),"exercises":[\#(lift),\#(pullUp)],"sessions":[\#(sessions.joined(separator: ","))],"entries":[\#(entries.joined(separator: ","))],"results":[]}"#.utf8))
}
private func id(_ n: Int) -> String { String(format: "6F9619FF-8B86-4011-B42D-%012d", n) }
private func run(_ n: Int, on day: String, seconds: Int) -> String {
    #"{"id":"\#(id(n))","performed_on":"\#(day)","started_at":null,"distance_m":8000,"duration_s":\#(seconds),"kind":"easy","ascent_m":null,"avg_hr":null,"rpe":null,"notes":"","source":"manual","external_id":null,"created_at":"\#(day)T08:00:00Z","updated_at":"\#(day)T08:00:00Z"}"#
}
private func plan(_ n: Int, _ kind: String, on day: String, run: String = "easy", metres: Int = 10_000, steps: String = "[]") -> String {
    #"{"id":"\#(id(n))","planned_on":"\#(day)","kind":"\#(kind)","title":"","notes":"","routine_id":null,"run_kind":\#(kind == "run" ? "\"\(run)\"" : "null"),"distance_m":\#(kind == "run" ? String(metres) : "null"),"duration_s":null,"source":"self","status":"planned","steps":\#(steps),"created_at":"\#(day)T10:00:00Z","updated_at":"\#(day)T10:00:00Z"}"#
}

@Suite struct HomeTests {
    @Test func theWeekIsALoadedBar() throws {
        let timed = session(id(1), "2026-12-21", started: "\"2026-12-21T17:00:00+00:00\"", ended: "\"2026-12-21T18:02:00+00:00\""), untimed = session(id(2), "2026-12-22")
        let log = try training([timed, untimed], [entry(1, in: id(2), on: "2026-12-22", squat, Array(repeating: set(100, 5), count: 5))],
                               runs: [run(3, on: "2026-12-23", seconds: 2400)], planned: [plan(4, "run", on: "2026-12-27")])
        let plates = log.plates(of: TrainingWeek(log, now: noon))
        #expect(plates.map(\.state) == [.done, .done, .done, .rest, .rest, .rest, .planned])
        #expect(plates.map(\.minutes) == [62, 20, 40, 0, 0, 0, 60])
        #expect(plates[0].size > plates[2].size && plates[2].size > plates[1].size && plates[3].size == 0)
        #expect(WeekPlate(day: "", state: .done, minutes: 400).size == 1)
    }

    @Test func theLiftThatGrewMost() throws {
        let days = ["2026-10-01", "2026-11-05", "2026-11-26", "2026-12-17"], kilos = [100.0, 105, 102.5, 110]
        let sessions = days.enumerated().map { session(id($0.offset), $0.element) }
        let entries = days.enumerated().map { entry($0.offset, in: id($0.offset), on: $0.element, squat, [set(kilos[$0.offset], 5)]) }
        let bests = #"{"1":{"rep_maxes":[{"reps":5,"weight_kg":110,"performed_on":"2026-12-17","rpe":null}],"best_reps_bodyweight":null}}"#
        let trend = try #require(try training(sessions, entries, bests: bests).bestTrend(now: noon))
        #expect(trend.gain == 10 && trend.reps == 5)
        #expect(trend.points.map(\.kg) == [100, 105, 105, 110]) // a lighter day doesn't take the best away
        // Not done for a month, or too few days: no line
        #expect(try training(Array(sessions.prefix(3)), Array(entries.prefix(3)), bests: bests).bestTrend(now: noon) == nil)
        #expect(try training([], []).bestTrend(now: noon) == nil)
    }

    @Test func theNextRace() throws {
        let log = try training([], [], planned: [plan(1, "run", on: "2027-03-21", run: "race"), plan(2, "run", on: "2026-12-26"), plan(3, "run", on: "2026-12-01", run: "race")])
        #expect(log.nextRace(now: noon)?.daysLeft(now: noon) == 86)
        #expect(daysBetween("2026-12-31", "2027-01-01") == 1)
    }

    @Test func partsOfARun() throws {
        let steps = #"[{"block":1,"repeats":1,"kind":"warmup","distance_m":1500,"duration_s":null},{"block":2,"repeats":3,"kind":"work","distance_m":400,"duration_s":null},{"block":2,"repeats":3,"kind":"recovery","distance_m":200,"duration_s":null}]"#
        let plans = try training([], [], planned: [plan(1, "run", on: "2026-12-26", run: "intervals", steps: steps), plan(2, "run", on: "2026-12-27")]).planned
        #expect(plans[0].body.runParts.map(\.metres) == [1500, 400, 200, 400, 200, 400, 200])
        #expect(plans[0].body.runParts.map(\.effort) == [.easy, .hard, .rest, .hard, .rest, .hard, .rest])
        #expect(plans[1].body.runParts == [RunPart(metres: 10_000, effort: .easy)])
    }

    @Test func namesOfASession() {
        func line(_ n: Int, _ name: String, _ weight: Double = 0, _ reps: Int = 5) -> PreviewLine { PreviewLine(id: n, name: name, exercise: nil, sets: 3, weight: weight, reps: reps) }
        let all = [line(1, "Pull-up"), line(2, "Deadlift", 140), line(3, "Row", 70), line(4, "Row", 60)]
        #expect(all.names == "Pull-up, Deadlift and Row")
        #expect(all.main?.name == "Deadlift")
        #expect((all + [line(5, "Plank")]).names == "Pull-up, Deadlift and 2 more")
        #expect(Array(all.prefix(1)).names == "Pull-up" && [PreviewLine]().names == "" && [PreviewLine]().main == nil)
    }

    // MARK: The month

    @Test func aMonthToLookBackOn() throws {
        let timed = session(id(1), "2026-11-03", started: "\"2026-11-03T17:00:00+00:00\"", ended: "\"2026-11-03T18:02:00+00:00\"")
        let sessions = [session(id(5), "2026-10-20"), timed, session(id(2), "2026-11-10")]
        let entries = [entry(1, in: id(5), on: "2026-10-20", squat, [set(95, 5)]), entry(2, in: id(1), on: "2026-11-03", squat, [set(100, 5), set(100, 5)]),
                       entry(3, in: id(2), on: "2026-11-10", squat, [set(90, 5)])]
        let log = try training(sessions, entries, runs: [run(6, on: "2026-11-10", seconds: 2400), run(7, on: "2026-11-30", seconds: 2400), run(8, on: "2026-12-01", seconds: 2400)], planned: [plan(9, "run", on: "2026-12-27")])
        let november = MonthReview(log, month: -1, now: noon)
        #expect(november.month == "2026-11" && november.days.count == 30 && november.blanks == 6) // 1 November is a Sunday
        #expect(november.trainedDays == 3 && november.before == 1 && november.isOver)
        #expect(november.minutes == 62 + 40 + 40) // the session without a time isn't in it
        #expect(november.kilos == 1450 && november.runM == 16_000)
        #expect(november.records == 1 && november.days.filter(\.hasRecord).map(\.day) == ["2026-11-03"])
        let december = MonthReview(log, month: 0, now: noon)
        #expect(december.trainedDays == 1 && december.before == nil && !december.isOver) // a plan is not training
        #expect(MonthReview(log, month: -2, now: noon).before == nil) // there was no log before October
    }

    @Test func theMonthIsOfferedInItsFirstWeek() throws {
        let log = try training([session(id(1), "2026-12-21")], [])
        func now(_ day: String) throws -> Date { try #require(calendarDate(day)) }
        #expect(log.monthToOffer(now: try now("2027-01-01")) == "2026-12")
        #expect(log.monthToOffer(now: try now("2027-01-07")) == "2026-12")
        #expect(log.monthToOffer(now: try now("2027-01-08")) == nil)
        #expect(log.monthToOffer(now: try now("2027-02-02")) == nil)
    }

    // MARK: The widgets

    @Test func whatTheWidgetsShow() throws {
        let done = session(id(1), "2026-12-25", started: "\"2026-12-25T07:00:00+00:00\"", ended: "\"2026-12-25T08:00:00+00:00\"")
        let log = try training([done], [entry(1, in: id(1), on: "2026-12-25", squat, [set(100, 5), set(110, 3)])],
                               planned: [plan(2, "run", on: "2026-12-27", metres: 8000), plan(3, "run", on: "2027-01-02", run: "race", metres: 21_097), plan(4, "gym", on: "2026-12-24")])
        let glance = Glance(log, me: Me(name: "Alex", colour: .pink), now: noon)
        let today = glance.days[0]
        #expect(today.title.hasSuffix(" done") && today.number == "110" && today.unit == "kg × 3" && today.figure == .stand)
        // Tomorrow is free, and says what comes after it
        let tomorrow = try #require(glance.tomorrow(after: "2026-12-25"))
        #expect(tomorrow.title == "Nothing planned" && tomorrow.number.isEmpty && tomorrow.detail.hasPrefix("Next: "))
        let sunday = glance.days[2]
        #expect(sunday.number == "8" && sunday.unit == "km" && sunday.figure == nil && sunday.parts.map(\.metres) == [8000])
        // A weekday only says enough for the coming week
        let race = try training([], [], planned: [plan(1, "run", on: "2027-03-06", run: "race", metres: 21_097)])
        #expect(Glance(race, me: Me(), now: noon).days[1].detail.contains("6"))
        #expect(glance.ahead(on: "2027-01-01") == nil && glance.tomorrow(after: "2027-01-01") == nil) // the app wasn't opened for a week
        #expect(glance.ahead(on: "2026-12-24") == nil && glance.tomorrow(after: "2026-12-24") == nil)
        // The race counts down by itself, and stops after the day
        let next = try #require(glance.race)
        #expect(next.daysLeft(on: "2026-12-25") == 8 && next.daysLeft(on: "2027-01-02") == 0 && next.daysLeft(on: "2027-01-03") == nil)
        // A plan of a day that is over has no plate, and the next week follows on Monday
        #expect(try #require(glance.plates(on: "2026-12-25")).map(\.state) == [.rest, .rest, .rest, .rest, .done, .rest, .planned])
        #expect(try #require(glance.plates(on: "2026-12-28")).map(\.state) == [.rest, .rest, .rest, .rest, .rest, .planned, .rest])
        #expect(glance.plates(on: "2027-01-04") == nil)
    }

    @Test func thePlanOfTheWidget() throws {
        let log = try training([], [],
                               planned: [plan(1, "gym", on: "2026-12-25"), plan(2, "run", on: "2026-12-27", metres: 8000), plan(3, "gym", on: "2026-12-27"),
                                         plan(4, "run", on: "2027-01-01"), plan(5, "run", on: "2027-01-06")])
        let glance = Glance(log, me: Me(), now: noon)
        #expect(glance.days.count == 14)
        // Seven days from the day it is asked, not from the day it was written. Rest days aren't in it
        #expect(try #require(glance.ahead(on: "2026-12-25")).map(\.day) == ["2026-12-25", "2026-12-27"])
        #expect(try #require(glance.ahead(on: "2026-12-26")).map(\.day) == ["2026-12-27", "2027-01-01"])
        #expect(try #require(glance.ahead(on: "2026-12-31")).map(\.day) == ["2027-01-01", "2027-01-06"])
        // A day with two plans has the second one by name
        let two = glance.days[2]
        #expect(two.also.count == 1 && Set([two.title] + two.also).count == 2 && glance.days[0].also.isEmpty)
        // Tomorrow on a free day says so, and what comes next
        let free = try #require(glance.tomorrow(after: "2026-12-25"))
        #expect(free.title == "Nothing planned" && free.detail.hasPrefix("Next: ") && !free.isPlan)
        // And on the sixth day after it was written
        #expect(glance.tomorrow(after: "2026-12-31")?.day == "2027-01-01" && glance.tomorrow(after: "2026-12-31")?.isPlan == true)
        // A suggestion is not a plan
        let legs = exercise(1, "Back squat", primary: ["quads"])
        let suggested = Glance(try training([session(id(9), "2026-12-15", title: "Leg day")], [entry(1, in: id(9), on: "2026-12-15", legs, [set(100, 5)])], lift: legs), me: Me(), now: noon)
        #expect(suggested.days[0].title == "Leg day" && !suggested.days[0].isPlan && suggested.ahead(on: "2026-12-25") == [])
    }

    @Test func theExercisesOfARoutine() throws {
        let routine = #"{"id":"\#(id(20))","name":"Legs","items":[{"exercise_id":1,"wod_id":null,"sets":[{"sets":1,"reps":5,"weight_kg":60,"is_warmup":true},{"sets":3,"reps":5,"weight_kg":100,"is_warmup":false}]},{"exercise_id":3,"wod_id":null,"sets":[{"sets":1,"reps":8,"weight_kg":null,"is_warmup":false}]},{"exercise_id":null,"wod_id":7,"sets":[]}],"created_at":"2026-12-01T10:00:00Z","updated_at":"2026-12-01T10:00:00Z"}"#
        let gym = plan(1, "gym", on: "2026-12-26").replacingOccurrences(of: #""routine_id":null"#, with: #""routine_id":"\#(id(20))""#)
        var log = try training([], [], planned: [gym, plan(2, "run", on: "2026-12-27"), plan(3, "gym", on: "2026-12-28")])
        log.routines = try API.decoder.decode([Routine].self, from: Data("[\(routine)]".utf8))
        let glance = Glance(log, me: Me(), now: noon), tomorrow = try #require(glance.tomorrow(after: "2026-12-25"))
        let preview = log.preview(log.plan(of: log.routines[0]), now: try #require(calendarDate("2026-12-26")))
        #expect(tomorrow.lines.map(\.name) == ["Back squat", "Pull-up", "Fran"])
        #expect(tomorrow.lines.map(\.sets) == [3, 1, 0]) // warm-ups don't count
        #expect(tomorrow.lines.map(\.top) == preview.map(\.top) && tomorrow.lines[0].top == "100 kg × 5" && tomorrow.lines[2].top.isEmpty)
        // A run, a gym day without a routine and a suggestion have none
        #expect(glance.days[2].isPlan && glance.days[2].lines.isEmpty && glance.days[3].isPlan && glance.days[3].lines.isEmpty)
        // Today the same routine is only a suggestion
        let legs = exercise(1, "Back squat", primary: ["quads"])
        var due = try training([session(id(9), "2026-12-15")], [entry(1, in: id(9), on: "2026-12-15", legs, [set(100, 5)])], lift: legs)
        due.routines = log.routines
        let suggested = Glance(due, me: Me(), now: noon).days[0]
        #expect(suggested.title == "Legs" && !suggested.isPlan && suggested.lines.isEmpty)
        let text = String(decoding: try JSONEncoder().encode(glance), as: UTF8.self)
        #expect(!text.contains(id(20)) && !text.contains("exercise"))
    }

    /// What an older version left has no `also` and no `isPlan`: it doesn't open, and the widget asks for Klift.
    @Test func anOlderGlanceDoesNotOpen() throws {
        func day(_ more: String) -> Data { Data(#"{"day":"2026-12-25","title":"Pull day","number":"","unit":"","detail":"","parts":[],"lines":[]\#(more)}"#.utf8) }
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(Glance.Day.self, from: day("")) }
        #expect(try JSONDecoder().decode(Glance.Day.self, from: day(#","also":[],"isPlan":true"#)).isPlan)
    }

    /// Other than the log, a widget can read it: it holds what a widget shows, and nothing that says who you are.
    @Test func theWidgetsGetNothingElse() throws {
        let log = try training([session(id(1), "2026-12-25")], [entry(1, in: id(1), on: "2026-12-25", squat, [set(100, 5)])])
        let glance = Glance(log, me: Me(name: "Alex", colour: .green), now: noon), data = try JSONEncoder().encode(glance)
        #expect(try JSONDecoder().decode(Glance.self, from: data) == glance)
        let text = String(decoding: data, as: UTF8.self)
        #expect(!text.contains("Alex") && !text.lowercased().contains(id(1).lowercased()))
        #expect(Set(try #require(JSONSerialization.jsonObject(with: data) as? [String: Any]).keys).isSubset(of: ["colour", "days", "weeks", "race"]))
    }

    /// The tokens go to the first group of the app, and that is never the one that the widgets can read.
    @Test func theWidgetsCannotReadTheTokens() throws {
        func groups(_ file: String) throws -> [String] {
            let config = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../Config/\(file).entitlements")
            let list = try PropertyListSerialization.propertyList(from: Data(contentsOf: config), format: nil) as? [String: Any]
            return try #require(list?["keychain-access-groups"] as? [String])
        }
        let app = try groups("Klift"), widgets = try groups("Widgets")
        #expect(app.first == "$(AppIdentifierPrefix)$(PRODUCT_BUNDLE_IDENTIFIER)")
        #expect(widgets == ["$(AppIdentifierPrefix)$(KLIFT_GLANCE_GROUP)"] && app.last == widgets.first && app.count == 2)
    }
}
