import Foundation
import Testing
@testable import KliftKit

/// noon is Friday 25 December 2026. klift ADR 0053.
private func run(_ n: Int, _ day: String, _ metres: Int, _ seconds: Int = 1800, _ kind: String = "easy", title: String? = nil) -> String {
    let id = String(format: "00000000-0000-0000-0004-%012d", n)
    return #"{"id":"\#(id)","performed_on":"\#(day)","started_at":null,"distance_m":\#(metres),"duration_s":\#(seconds),"kind":"\#(kind)","ascent_m":null,"avg_hr":null,"rpe":null,\#(title.map { #""title":"\#($0)","# } ?? "")"notes":"","source":"manual","external_id":null,"created_at":"\#(day)T10:00:00Z","updated_at":"\#(day)T10:00:00Z"}"#
}
private func planned(_ n: Int, _ day: String, _ metres: Int, _ kind: String = "easy", title: String = "", source: String = "klift", status: String = "planned") -> String {
    let id = String(format: "00000000-0000-0000-0005-%012d", n)
    return #"{"id":"\#(id)","planned_on":"\#(day)","kind":"run","title":"\#(title)","notes":"","routine_id":null,"run_kind":"\#(kind)","distance_m":\#(metres),"duration_s":null,"source":"\#(source)","status":"\#(status)","steps":[],"created_at":"\#(day)T10:00:00Z","updated_at":"\#(day)T10:00:00Z"}"#
}
private let journal = #"{"level":"journal","gym_days":[],"crossfit_days":[],"runs_per_week":0,"weekly_run_m":null,"longest_run_m":null,"goal":"none","goal_on":null,"goal_time_s":null,"watch":"none","updated_at":"2026-12-20T10:00:00Z"}"#
private func json(runs: [String] = [], older: [String]? = nil, planned: [String] = []) -> String {
    let old = older.map { #""older_races":[\#($0.joined(separator: ","))],"# } ?? ""
    return logJSON().replacingOccurrences(of: #""profile":null,"runs":[],"planned":[]"#, with: #""profile":\#(journal),"runs":[\#(runs.joined(separator: ","))],\#(old)"planned":[\#(planned.joined(separator: ","))]"#)
}
private func log(runs: [String] = [], older: [String]? = nil, planned: [String] = []) throws -> Log {
    try API.decoder.decode(Log.self, from: Data(json(runs: runs, older: older, planned: planned).utf8))
}
private let races = #"""
{"checked_on":"2026-12-25","cities":[{"id":"leeds","name":"Leeds","country":"GB"},{"id":"malaga","name":"Málaga","country":"ES"}],"races":[
{"id":"b","city":"leeds","held_on":"2027-06-13","starts_at":null,"name":"Leeds 10K","place":"Leeds","distances_m":[10000],"url":"https://example.org/b"},
{"id":"a","city":"leeds","held_on":"2027-03-28","starts_at":"09:00:00","name":"Leeds Running Festival","place":"Roundhay Park","distances_m":[5000,10000,21097],"url":"https://example.org/a"},
{"id":"c","city":"malaga","held_on":"2026-12-31","starts_at":null,"name":"San Silvestre","place":"Calle Mark Twain","distances_m":[2000,10000],"url":"https://example.org/c"}]}
"""#
private func list() throws -> RaceList { try API.decoder.decode(RaceList.self, from: Data(races.utf8)) }

@Suite struct RaceListTests {
    @Test func readsTheListOfACity() async throws {
        let http = FakeHTTP([(races, 200)])
        let list = try #require(try await SaveTests().api(http).races())
        #expect(await http.asked.last?.url?.absoluteString == "https://klift.example/api/v1/races") // no city in it: the server never learns which one
        #expect(list.races(in: "leeds").map(\.id) == ["a", "b"] && list.races(in: "paris").isEmpty && list.checkedOn == "2026-12-25")
        #expect(list.races(in: "leeds")[0].start == DateComponents(hour: 9, minute: 0) && list.races(in: "leeds")[1].start == nil)
        #expect(list.months(in: "leeds", now: noon) == 0...6 && list.months(in: "malaga", now: noon) == 0...0 && list.months(in: "paris", now: noon) == 0...0)
        #expect(try await SaveTests().api(FakeHTTP([("{}", 404)])).races() == nil) // an older server
    }

    @Test func aMonthIsWholeWeeks() {
        let december = MonthDays(0, now: noon), february = MonthDays(2, now: noon)
        #expect(december.month == "2026-12" && december.weeks.first?.first == "2026-11-30" && december.weeks.last?.last == "2027-01-03" && december.weeks.count == 5)
        #expect(february.month == "2027-02" && february.weeks.count == 4 && february.weeks[0][0] == "2027-02-01" && february.contains("2027-02-28") && !february.contains("2027-03-01"))
        #expect((-14...14).allSatisfy { MonthDays($0, now: noon).weeks.allSatisfy { $0.count == 7 } })
    }

    @Test func aRaceGoesIntoThePlanOnce() throws {
        let race = try list().races(in: "leeds")[0], body = race.plan(21_097)
        #expect(body.name == "Leeds Running Festival" && body.runKind == .race && body.plannedOn == "2027-03-28" && body.distanceM == 21_097 && body.source == "self" && body.notes == "Roundhay Park")
        #expect(try !log().isPlanned(race) && log(planned: [planned(1, "2027-03-28", 21_097, "race", title: "Leeds Running Festival", source: "self")]).isPlanned(race))
        #expect(try !log(planned: [planned(1, "2027-03-28", 21_097, "race", title: "Leeds Running Festival", source: "self", status: "skipped")]).isPlanned(race))
    }

    @Test func yourRaceTakesThePlaceOfTheOneKliftPlanned() throws {
        let klifts = planned(1, "2027-03-28", 21_100, "race"), long = planned(2, "2027-03-21", 16_000, "long"), mine = planned(3, "2027-03-28", 21_097, "race", title: "Leeds Running Festival", source: "self")
        #expect(try log(planned: [klifts, long]).kliftRace(on: "2027-03-28")?.body.distanceM == 21_100)
        #expect(try log(planned: [mine, long]).kliftRace(on: "2027-03-28") == nil && log(planned: [klifts]).kliftRace(on: "2027-03-21") == nil)
        // and a new proposal doesn't bring a second one
        let proposal = try log(planned: [klifts, long]).planned.map(\.body)
        let split = try log(planned: [mine]).split(proposal)
        #expect(split.plan.map(\.runKind) == [.long] && split.own.map(\.distanceM) == [21_100])
        #expect(try log().split(proposal).plan.count == 2 && log().split(proposal).own.isEmpty)
    }

    @Test func theRacePaceStaysForTheSameDistance() throws {
        let paced = planned(1, "2027-03-28", 21_100, "race").replacingOccurrences(of: #""source""#, with: #""pace_fast_s":310,"pace_slow_s":316,"source""#)
        let race = try list().races(in: "leeds")[0], log = try log(planned: [paced])
        let half = log.plan(for: race, 21_097), ten = log.plan(for: race, 10_000)
        #expect(half.body.pace == "5:10–5:16 /km" && half.body.source == "self" && half.body.title == race.name && half.replacing == log.planned[0].id)
        #expect(ten.body.pace == nil && ten.replacing == log.planned[0].id) // another distance, but still one race that day
        let empty = try KliftKitTests.log().plan(for: race, 21_097)
        #expect(empty.replacing == nil && empty.body.pace == nil)
    }

    @Test func theNextRaceIsTheFirstOneStillToRun() throws {
        let log = try log(runs: [run(1, "2026-12-25", 5_000, 1500, "race")], planned: [
            planned(1, "2026-12-25", 5_000, "race"), planned(2, "2027-04-04", 21_097, "race", title: "Reading Half"), planned(3, "2027-01-10", 10_000, "race"), planned(4, "2026-12-28", 6_000)])
        #expect(log.nextRace(now: noon)?.body.plannedOn == "2027-01-10")
        #expect(try KliftKitTests.log().nextRace(now: noon) == nil)
    }
}

@Suite struct ScoreboardOfRacesTests {
    @Test func everyRaceCountsForEver() throws {
        let log = try log(runs: [run(1, "2026-10-04", 10_000, 2900, "race"), run(2, "2026-12-01", 10_000, 2400, "tempo")], older: [run(3, "2019-05-12", 21_097, 6600, "race", title: "Old half")])
        #expect(log.races.map(\.performedOn) == ["2026-10-04", "2019-05-12"] && log.races[1].name == "Old half" && log.races[0].name == "Race")
        #expect(log.raceBests.map(\.distance) == [.ten, .half] && log.raceBests[0].run.durationS == 2900) // the faster tempo run was no race
        #expect(try KliftKitTests.log().races.isEmpty && KliftKitTests.log().olderRaces == nil) // an older server sends none
    }

    @Test func theBestIsARealTimeAtThatDistance() throws {
        let log = try log(runs: [
            run(1, "2026-03-01", 21_300, 6500, "race"),  // a watch that measured too much is still a half marathon
            run(2, "2026-04-01", 21_097, 6500, "race"),  // as fast, but later
            run(3, "2026-05-01", 20_000, 5000, "race"),  // 20 km is not a half marathon
            run(4, "2026-06-01", 9_950, 2700, "race"), run(5, "2026-07-01", 10_000, 2650, "race")])
        #expect(log.raceBests.map(\.run.performedOn) == ["2026-07-01", "2026-03-01"])
        #expect(RaceDistance(metres: 9_700) == .ten && RaceDistance(metres: 9_699) == nil && RaceDistance(metres: 10_300) == .ten && RaceDistance(metres: 10_301) == nil)
        #expect(RaceDistance(metres: 42_195) == .marathon && RaceDistance(metres: 16_093) == nil)
        for a in RaceDistance.allCases { #expect(RaceDistance.allCases.filter { abs(a.rawValue - $0.rawValue) * 100 <= $0.rawValue * 6 } == [a]) } // no distance is near two
        #expect(distanceName(21_097) == "Half marathon" && distanceName(5_000) == "5 km" && distanceName(8_000) == "8 km" && distanceName(42_195) == "Marathon")
    }

    @Test func changingAnOlderRaceKeepsItOnce() throws {
        var log = try log(runs: [run(1, "2026-10-04", 10_000, 2900, "race")], older: [run(3, "2019-05-12", 21_097, 6600, "race")])
        func changed(_ kind: String) throws -> Run { try API.decoder.decode(Run.self, from: Data(run(3, "2019-05-12", 21_097, 6500, kind, title: "Leeds Half").utf8)) }
        log.put(try changed("race"))
        #expect(log.races.count == 2 && log.runs.count == 1 && log.races[1].name == "Leeds Half")
        log.put(try changed("long"))
        #expect(log.races.count == 1 && log.runs.count == 2 && log.olderRaces == [])
        log = try KliftKitTests.log()
        log.put(try changed("race"))
        log.removeRun(try changed("race").id)
        #expect(log.races.isEmpty)
        var old = try KliftKitTests.RaceLog.older()
        old.removeRun(old.races[0].id)
        #expect(old.races.isEmpty)
    }

    @Test func theCopyKeepsOlderRaces() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let log = try RaceLog.older()
        try LogCopy(folder: folder).save(log)
        #expect(LogCopy(folder: folder).load()?.olderRaces == log.olderRaces)
        let kept = KeptFile<RaceList>("races", folder: folder)
        try kept.save(list())
        #expect(try kept.load() == list())
    }

    @Test func onlyARaceHasAName() throws {
        var draft = RunDraft(today: "2026-12-25", kind: .race)
        #expect(!draft.isDirty)
        draft.title = " Leeds 10K "
        #expect(draft.isDirty)
        (draft.distance, draft.minutes) = ("10", "48")
        #expect(try draft.body().title == "Leeds 10K")
        draft.title = String(repeating: "x", count: 121)
        #expect(throws: DraftProblem(message: "Use a shorter name for the race")) { try draft.body() }
        draft.kind = .easy
        #expect(try draft.body().title == "") // the name goes when it was no race after all
        let old = try API.decoder.decode(Run.self, from: Data(run(3, "2026-05-12", 21_097, 6600, "race", title: "Leeds Half").utf8))
        #expect(RunDraft(editing: old).title == "Leeds Half")
    }

    @Test func aRunBeingTypedBeforeAnUpdateStillOpens() throws {
        var draft = RunDraft(today: "2026-12-25")
        draft.distance = "8"
        let before = try #require(String(data: JSONEncoder().encode(draft), encoding: .utf8))
        #expect(!before.contains("raceName")) // as an older version wrote it
        #expect(try JSONDecoder().decode(RunDraft.self, from: Data(before.utf8)).distance == "8")
    }

    @Test func aRaceFromThePlanHasItsName() throws {
        let plan = planned(1, "2026-12-22", 10_000, "race", title: "Leeds 10K", source: "self"), log = try log(planned: [plan])
        let draft = RunDraft(doing: log.planned[0], today: "2026-12-25")
        #expect(draft.title == "Leeds 10K" && draft.kind == .race && draft.distance == "10" && !draft.isDirty)
        let watch = HealthRun(id: UUID(), start: noon.addingTimeInterval(-3 * 86_400), seconds: 2900, metres: 10_060)
        let found = log.missing([watch], ignored: [])
        #expect(found.map(\.title) == ["Leeds 10K"] && found[0].kind == .race)
        let race = try list().races(in: "leeds")[0], ran = RunDraft(ran: race, 21_097)
        #expect(ran.day == "2027-03-28" && ran.kind == .race && ran.title == race.name && ran.distance == "21.1")
    }

    @Test func aLostAnswerFindsAnOlderRace() async throws {
        let made = run(7, "2018-05-13", 21_097, 6600, "race", title: "Leeds Half")
        var draft = RunDraft(today: "2018-05-13", kind: .race)
        (draft.title, draft.distance, draft.hours, draft.minutes) = ("Leeds Half", "21.097", "1", "50")
        let http = FakeHTTP([("{}", 200), ("", 504), (json(older: [made]), 200), (made, 200)])
        let saved = try await SaveTests().api(http).save(draft, in: log(older: [])) { _ in }
        #expect(saved.name == "Leeds Half")
        #expect(await SaveTests().calls(http).filter { $0.hasPrefix("POST") }.count == 1)
    }
}

enum RaceLog { static func older() throws -> Log { try log(older: [run(3, "2019-05-12", 21_097, 6600, "race")]) } }

@Suite struct RunStatsTests {
    @Test func countsTheWeeks() throws {
        let stats = RunStats(try log(runs: [run(1, "2026-12-21", 8_000), run(2, "2026-12-24", 5_000), run(3, "2026-12-20", 16_000), run(4, "2026-12-01", 12_000)]), now: noon)
        #expect(stats.weeks.count == 12 && stats.weeks.last?.number == 0 && stats.weeks.first?.monday == "2026-10-05")
        #expect(stats.thisWeek.doneM == 13_000 && stats.thisWeek.toDoM == 0 && stats.lastWeekM == 16_000)
        #expect(stats.averageWeekM == 7_000) // the four weeks before this one: 16, 0, 12 and 0 km
        #expect(stats.weeks.allSatisfy { calendarDate($0.monday).map { gregorian.component(.weekday, from: $0) } == 2 })
    }

    @Test func plannedRunsAreNextToTheRealOnes() throws {
        let stats = RunStats(try log(runs: [run(1, "2026-12-22", 8_000)], planned: [
            planned(1, "2026-12-22", 8_000), planned(2, "2026-12-23", 6_000), planned(3, "2026-12-25", 5_000), planned(4, "2026-12-27", 14_000),
            planned(5, "2026-12-26", 9_000, status: "skipped"), planned(6, "2027-01-05", 10_000)]), now: noon)
        // done, missed on Wednesday, today, Sunday, skipped
        #expect(stats.thisWeek.doneM == 8_000 && stats.thisWeek.toDoM == 19_000)
        #expect(stats.weeks.count == 12 && stats.weeks.map(\.number) == Array(-8...3) && stats.weeks.map(\.toDoM).suffix(4) == [19_000, 0, 10_000, 0])
        #expect(try RunStats(log(planned: [planned(1, "2026-12-27", 5_000)]), now: noon).weeks.last?.number == 0) // nothing after this week
    }

    @Test func theYearIsTheLastTwelveMonths() throws {
        let stats = RunStats(try log(runs: [run(1, "2026-12-25", 10_000, 3_000), run(2, "2025-12-26", 21_000, 7_000), run(3, "2025-12-25", 30_000, 9_000), run(4, "2026-06-01", 21_000, 6_900)]), now: noon)
        #expect(stats.runs == 3 && stats.metres == 52_000 && stats.seconds == 16_900) // a year ago today is not in it any more
        #expect(stats.longest?.performedOn == "2025-12-26" && stats.paceS == 300 && stats.averageWeekM == nil)
        let empty = RunStats(try log(), now: noon)
        #expect(empty.runs == 0 && empty.longest == nil && empty.paceS == nil && empty.averageWeekM == nil && empty.thisWeek.doneM == 0)
    }

    @Test func listsByMonthAndByWeek() throws {
        let log = try log(runs: [run(1, "2026-11-30", 5_000), run(2, "2026-12-01", 6_000), run(3, "2026-12-20", 7_000)], planned: [planned(1, "2026-12-27", 5_000), planned(2, "2026-12-28", 6_000), planned(3, "2026-12-30", 7_000)])
        #expect(log.runsByMonth.map(\.month) == ["2026-12", "2026-11"] && log.runsByMonth[0].runs.map(\.distanceM) == [7_000, 6_000])
        #expect(log.plannedRunWeeks(now: noon).map(\.monday) == ["2026-12-21", "2026-12-28"] && log.plannedRunWeeks(now: noon)[1].runs.count == 2)
    }
}

@Suite struct RaceRoadTests {
    private func race(_ day: String, metres: Int = 21_097) -> String { planned(9, day, metres, "race", title: "Spring Half") }
    private func road(_ log: Log) throws -> RaceRoad { RaceRoad(to: try #require(log.nextRace(now: noon)), log, now: noon) }

    @Test func goesFromYourFirstRunToTheRace() throws {
        // Three weeks ago, this week with one to go, next week, and a short one in the week of the race
        let road = try road(log(runs: [run(1, "2026-12-01", 12_000), run(2, "2026-12-21", 8_000)], planned: [
            planned(1, "2026-12-26", 5_000), planned(2, "2026-12-30", 15_000), planned(3, "2027-01-12", 4_000), race("2027-01-17")]))
        #expect(road.weeks.map(\.number) == Array(-3...3) && road.skipped == 0)
        #expect(road.weeks.map(\.doneM) == [12_000, 0, 0, 8_000, 0, 0, 0] && road.weeks.map(\.toDoM) == [0, 0, 0, 5_000, 15_000, 0, 4_000])
        #expect(road.raceM == 21_097 && road.mostM == 25_097) // the race is next to its week, not in it
    }

    @Test func aRaceThisWeekAndNothingElse() throws {
        let road = try road(log(planned: [race("2026-12-27")]))
        #expect(road.weeks.map(\.number) == [0] && road.weeks[0].toDoM == 0 && road.mostM == 21_097)
    }

    @Test func aRaceFarAwayStillFits() throws {
        let runs = (1...8).map { run($0, calendarDay(noon, addingDays: -7 * $0), 10_000) }
        let road = try road(log(runs: runs, planned: [race("2027-10-10", metres: 42_195)]))
        #expect(road.weeks.count == RaceRoad.most && road.weeks.first?.number == -3)
        #expect(road.weeks.suffix(2).map(\.number) == [15, 41] && road.skipped == 25)
        #expect(road.weeks.last?.monday == "2027-10-04")
        // Nearer, the weeks behind you have more room
        #expect(try self.road(log(runs: runs, planned: [race("2027-01-31")])).weeks.map(\.number) == Array(-8...5))
    }

    @Test func withoutADistanceItIsStillARace() throws {
        let road = try road(log(planned: [race("2026-12-30").replacingOccurrences(of: "21097", with: "null")]))
        #expect(road.raceM == 0 && road.mostM == 1 && road.weeks.count == 2)
    }
}
