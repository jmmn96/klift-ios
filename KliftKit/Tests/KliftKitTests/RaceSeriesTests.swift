import Foundation
import Testing
@testable import KliftKit

/// Lists of races to complete (klift ADR 0057). noon is Friday 25 December 2026.
private func run(_ n: Int, _ day: String, _ seconds: Int, key: String? = nil, metres: Int = 21_097, title: String = "Some race", kind: String = "race") -> String {
    #"{"id":"00000000-0000-0000-0004-00000000000\#(n)","performed_on":"\#(day)","started_at":null,"distance_m":\#(metres),"duration_s":\#(seconds),"kind":"\#(kind)","ascent_m":null,"avg_hr":null,"rpe":null,"title":"\#(title)",\#(key.map { #""race_key":"\#($0)","# } ?? "")"notes":"","source":"manual","external_id":null,"created_at":"\#(day)T10:00:00Z","updated_at":"\#(day)T10:00:00Z"}"#
}
private func made(_ runs: [String], planned: String = "") throws -> Log {
    let json = logJSON().replacingOccurrences(of: #""runs":[],"planned":[]"#, with: #""runs":[\#(runs.joined(separator: ","))],"planned":[\#(planned)]"#)
    return try API.decoder.decode(Log.self, from: Data(json.utf8))
}
private func race(_ key: String, _ name: String, on day: String? = nil, last: String? = nil, from: String? = "2022-04-02") -> String {
    func text(_ value: String?) -> String { value.map { "\"\($0)\"" } ?? "null" }
    return #"{"key":"\#(key)","name":"\#(name)","city":"City","country":"DE","distance_m":21097,"url":"https://example.org/","held_on":\#(text(day)),"last_day":\#(text(last)),"entries":null,"counts_from":\#(text(from))}"#
}
private func list() throws -> RaceList {
    let races = [race("athens-half", "Athens Half"), race("berlin-half", "Berlin Half Marathon", on: "2027-04-04", from: "2024-01-01"), race("cardiff-half", "Cardiff Half Marathon", on: "2027-10-03", last: "2027-10-04"),
                 race("lisbon-half", "Lisbon Half Marathon", on: "2026-12-20")]
    return try API.decoder.decode(RaceList.self, from: Data(#"{"checked_on":"2026-12-26","cities":[],"races":[],"series":[{"id":"four","name":"Four","organiser":"Them","needed":2,"url":null,"note":"","races":[\#(races.joined(separator: ","))]}]}"#.utf8))
}

@Suite struct RaceSeriesTests {
    @Test func progressComesFromYourRuns() throws {
        let series = try #require(try list().series("four"))
        func progress(_ runs: [String]) throws -> SeriesProgress { SeriesProgress(series, log: try made(runs), now: noon) }
        let none = try progress([run(1, "2025-10-05", 6000)]) // a half marathon, but nobody said which one
        #expect(none.count == 0 && none.left.map(\.race.key) == ["berlin-half", "cardiff-half", "athens-half", "lisbon-half"]) // the next first; without a day, or over, at the end
        let two = try progress([run(1, "2025-10-05", 6000, key: "cardiff-half"), run(2, "2026-10-04", 5900, key: "cardiff-half"), run(3, "2023-04-02", 5000, key: "berlin-half"), run(4, "2024-03-10", 5700, key: "lisbon-half")])
        #expect(two.done.map(\.race.key) == ["lisbon-half", "cardiff-half"] && two.done[1].best?.durationS == 5900 && two.isComplete) // fastest first, and twice the same is one
        #expect(two.left.first { $0.race.key == "berlin-half" }?.early?.durationS == 5000) // before the list counted it
        #expect(try progress([run(1, "2025-10-05", 6000, key: "cardiff-half", kind: "easy")]).count == 0)
        #expect(try list().furthest(made([run(1, "2025-10-05", 6000, key: "cardiff-half")]), now: noon)?.count == 1 && list().furthest(made([]), now: noon) == nil)
    }

    @Test func youChooseWhichRunItWas() throws {
        let cardiff = try list().series("four")!.races[2]
        let log = try made([run(1, "2026-10-04", 6000), run(2, "2025-10-05", 6000, title: "Cardiff half marathon 2025"), run(3, "2024-10-06", 6000, key: "lisbon-half"), run(4, "2026-05-01", 2500, metres: 10_000), run(5, "2026-06-01", 6000, kind: "easy"),
                           run(6, "2023-10-01", 6000, key: "", metres: 21_600)])
        #expect(log.candidates(for: cardiff).map { $0.id.uuidString.suffix(1) } == ["2", "1", "6"])
        var draft = RunDraft(editing: log.runs[0])
        #expect(try draft.body().raceKey == nil) // nothing changed: the server keeps what it has
        draft.raceKey = cardiff.key
        #expect(try draft.body().raceKey == "cardiff-half")
        draft.kind = .easy
        #expect(try draft.body().raceKey == nil) // the server takes it off a run that is no race any more
        #expect(try RunDraft(ran: cardiff, today: "2026-12-25").raceKey == "cardiff-half")
    }

    @Test func fromThePlanToTheList() throws {
        let list = try list(), cardiff = list.series("four")!.races[2], body = cardiff.plan(on: "2027-10-04", country: "Germany")
        #expect(body.title == "Cardiff Half Marathon" && body.runKind == .race && body.distanceM == 21_097 && body.notes == "City, Germany" && list.key(of: body) == "cardiff-half")
        var other = body
        other.plannedOn = "2027-10-05"
        #expect(list.key(of: other) == nil)
        #expect(cardiff.days(now: noon) == ["2027-10-03", "2027-10-04"] && list.series("four")!.races[3].days(now: noon).isEmpty)
        let planned = #"{"id":"00000000-0000-0000-0002-000000000001","planned_on":"2027-10-03","kind":"run","title":"Cardiff Half Marathon, Sunday","notes":"","routine_id":null,"run_kind":"race","distance_m":21097,"duration_s":null,"source":"self","status":"planned","steps":[]}"#
        #expect(try made([], planned: planned).planned(cardiff, now: noon) == "2027-10-03" && made([]).planned(cardiff, now: noon) == nil)
    }

    @Test func anOlderServerHasNoLists() throws {
        #expect(try API.decoder.decode(RaceList.self, from: Data(#"{"checked_on":"2026-12-26","cities":[],"races":[]}"#.utf8)).series == nil)
    }
}
