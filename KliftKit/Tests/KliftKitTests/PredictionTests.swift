import Foundation
import Testing
@testable import KliftKit

/// noon is Friday 25 December 2026.
private func run(_ n: Int, _ day: String, source: String = "health", rpe: String = "null", feel: String? = "null") -> String {
    #"{"id":"00000000-0000-0000-0006-00000000000\#(n)","performed_on":"\#(day)","started_at":"\#(day)T08:00:00Z","distance_m":7319,"duration_s":2525,"kind":"easy","ascent_m":12,"avg_hr":150,"rpe":\#(rpe),\#(feel.map { #""feel":\#($0),"# } ?? "")"title":"","race_key":"","notes":"Windy","source":"\#(source)","external_id":\#(source == "manual" ? "null" : "\"w\(n)\""),"created_at":"\#(day)T10:00:00Z","updated_at":"\#(day)T10:00:00Z"}"#
}
private func log(_ runs: String...) throws -> Log {
    try API.decoder.decode(Log.self, from: Data(logJSON().replacingOccurrences(of: #""runs":[]"#, with: #""runs":[\#(runs.joined(separator: ","))]"#).utf8))
}
private func answer(goal: String) -> String {
    #"{"based_on":"runs","race_id":null,"runs":9,"races":[{"race":"10k","time_s":2823,"pace_s":282,"fast_s":2654,"slow_s":2992},{"race":"half","time_s":6259,"pace_s":297,"fast_s":5883,"slow_s":6635}],"goal":\#(goal),"trend_race":"half","trend":[{"until":"2026-12-04","time_s":6400},{"until":"2026-12-11","time_s":null},{"until":"2026-12-18","time_s":6300},{"until":"2026-12-25","time_s":6259}]}"#
}
private func predictions(goal: String = "null") throws -> RacePredictions { try API.decoder.decode(RacePredictions.self, from: Data(answer(goal: goal).utf8)) }

@Suite struct PredictionTests {
    @Test func asksTheServer() async throws {
        let found = try #require(try await SaveTests().api(FakeHTTP([(answer(goal: "null"), 200)])).predictions(on: "2026-12-25"))
        #expect(found.time(for: .ten)?.pace == "4:42 /km" && found.time(for: .half)?.range == "1:38:03 to 1:50:35" && found.time(for: .marathon) == nil)
        #expect(found.comparison == nil)
        #expect(found.points.map(\.timeS) == [6400, 6300, 6259] && found.points.map(\.part) == [0, 1, 1]) // no line over the week without a prediction
        #expect(try await SaveTests().api(FakeHTTP([("{}", 404)])).predictions(on: "2026-12-25") == nil)
    }

    @Test(arguments: [
        (6300, 299, "ahead", "Your runs point to 0:41 faster than your goal, 0:02 per km."),
        (6260, 297, "ahead", "Your runs point to 0:01 faster than your goal."),
        (6259, 297, "ahead", "Your runs point to exactly your goal."),
        (6180, 293, "close", "1:19 to go, 0:04 per km. Within reach."),
        (5400, 256, "too_fast", "14:19 to go, 0:41 per km. That is a lot for now."),
    ])
    func saysHowFarTheGoalIs(time: Int, pace: Int, verdict: String, text: String) throws {
        #expect(try predictions(goal: #"{"race":"half","race_on":"2027-03-28","time_s":\#(time),"pace_s":\#(pace),"verdict":"\#(verdict)"}"#).comparison == text)
    }

    @Test func noGoalTimeAndNoRunsIsNoComparison() throws {
        #expect(try predictions(goal: #"{"race":"half","race_on":null,"time_s":null,"pace_s":null,"verdict":null}"#).comparison == nil)
        let none = try API.decoder.decode(RacePredictions.self, from: Data(#"{"based_on":null,"race_id":null,"runs":0,"races":[],"goal":{"race":"half","race_on":null,"time_s":6300,"pace_s":299,"verdict":null},"trend_race":"half","trend":[{"until":"2026-12-25","time_s":null}]}"#.utf8))
        #expect(none.comparison == nil && none.points.isEmpty && none.basedOn == nil)
    }

    @Test func asksOnlyAboutTheNewestRunFromAWatch() throws {
        let newest = try #require(try log(run(1, "2026-12-22"), run(2, "2026-12-24")).runToRate(now: noon, skipped: ""))
        #expect(newest.performedOn == "2026-12-24")
        #expect(try log(run(1, "2026-12-23"), run(2, "2026-12-24")).runToRate(now: noon, skipped: newest.id.uuidString) == nil) // not the one before it then
        #expect(try log(run(1, "2026-12-23")).runToRate(now: noon, skipped: "") != nil)
        #expect(try log(run(1, "2026-12-22")).runToRate(now: noon, skipped: "") == nil)
        #expect(try log(run(1, "2026-12-25", source: "manual")).runToRate(now: noon, skipped: "") == nil)
        #expect(try log(run(1, "2026-12-25", rpe: "4")).runToRate(now: noon, skipped: "") == nil)
        #expect(try log(run(1, "2026-12-25", feel: "3")).runToRate(now: noon, skipped: "") == nil)
        #expect(try log().runToRate(now: noon, skipped: "") == nil)
    }

    @Test func anAnswerChangesNothingElse() throws {
        let asked = try log(run(1, "2026-12-24")).runs[0]
        let sent = try #require(try JSONSerialization.jsonObject(with: API.encoder.encode(asked.rated(rpe: 4, feel: .strong))) as? [String: Any])
        #expect(sent["distance_m"] as? Int == 7319 && sent["duration_s"] as? Int == 2525 && sent["notes"] as? String == "Windy" && sent["avg_hr"] as? Int == 150)
        #expect(sent["rpe"] as? Double == 4 && sent["feel"] as? Int == 4 && sent["race_key"] == nil && sent["started_at"] != nil)
        let half = asked.rated(rpe: 8, feel: nil)
        #expect(half.rpe == 8 && half.feel == nil)
    }

    @Test func theEditorKeepsHowItFelt() throws {
        var draft = RunDraft(editing: try log(run(1, "2026-12-24", feel: "2")).runs[0])
        #expect(try draft.feel == .weak && draft.body().feel == 2)
        draft.feel = nil
        #expect(try draft.body().feel == 0) // taken off, not left
        #expect(try log(run(1, "2026-12-24", feel: nil)).runs[0].felt == nil) // an older server
        var new = RunDraft(today: "2026-12-25")
        #expect(!new.isDirty)
        new.feel = .normal
        #expect(new.isDirty)
    }

    @Test func everyEffortHasWords() {
        #expect((1...10).map(effortText) == ["Very easy", "Very easy", "Easy, you could talk", "Easy, you could talk", "Moderate", "Moderate", "Hard", "Hard", "Very hard", "All you had"])
    }
}
