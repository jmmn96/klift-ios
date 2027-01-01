import Foundation
import Testing
@testable import KliftKit

/// Pilates, yoga and others (klift ADR 0046). noon is Friday 25 December 2026.
private let friday = "2026-12-25"

private func activity(_ n: Int, _ kind: String = "yoga", on day: String = friday, title: String = "", time: String = "3600") -> String {
    #"{"id":"00000000-0000-0000-0003-00000000000\#(n)","performed_on":"\#(day)","kind":"\#(kind)","title":"\#(title)","duration_s":\#(time),"rpe":null,"notes":"","created_at":"\#(day)T0\#(n):00:00Z","updated_at":"\#(day)T08:00:00Z"}"#
}
private func planned(_ title: String, on day: String = friday) -> String {
    #"{"id":"00000000-0000-0000-0002-000000000001","planned_on":"\#(day)","kind":"other","title":"\#(title)","notes":"","routine_id":null,"run_kind":null,"distance_m":null,"duration_s":null,"source":"self","status":"planned","steps":[],"created_at":"\#(day)T10:00:00Z","updated_at":"\#(day)T10:00:00Z"}"#
}
private func made(_ activities: [String]?, planned: [String] = [], level: String = "journal") throws -> Log {
    let profile = #"{"level":"\#(level)","gym_days":[],"crossfit_days":[],"runs_per_week":0,"weekly_run_m":null,"longest_run_m":null,"goal":"none","goal_on":null,"goal_time_s":null,"watch":"none"}"#
    let more = rest.replacingOccurrences(of: #""profile":null,"runs":[],"planned":[]"#, with: #""profile":\#(profile),"runs":[],"planned":[\#(planned.joined(separator: ","))]"#
        + (activities.map { #","activities":[\#($0.joined(separator: ","))]"# } ?? ""))
    return try API.decoder.decode(Log.self, from: Data(#"{"bests":{},\#(more),"exercises":[\#(squat)],"sessions":[],"entries":[],"results":[]}"#.utf8))
}

@Suite struct ActivityTests {
    @Test func aLogWithoutThemStillOpens() throws {
        let log = try made(nil)
        #expect(log.activities.isEmpty && log.profile?.otherDays == nil)
        let sent = String(decoding: try API.encoder.encode(try #require(log.profile)), as: UTF8.self)
        #expect(!sent.contains("other_days")) // not known, so not wiped either
    }

    @Test func theCopyOnThePhoneKeepsThem() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString), log = try made([activity(1), activity(2, "other", title: "Climbing")])
        defer { try? FileManager.default.removeItem(at: folder) }
        try LogCopy(folder: folder).save(log)
        #expect(LogCopy(folder: folder).load()?.activities == log.activities && log.activities.map(\.name) == ["Yoga", "Climbing"])
    }

    @Test func oneMakesATrainedDayAndNothingElse() throws {
        let log = try made([activity(1), activity(2, "hyrox", on: "2026-12-22", time: "null")]), week = TrainingWeek(log, now: noon)
        #expect(week.days.map(\.isTrained) == [false, true, false, false, true, false, false])
        #expect(week.trainedDays == 2 && week.activities == 2 && week.minutes == 60 && week.sets == 0 && week.runM == 0 && week.groups.isEmpty && log.bests.isEmpty)
        #expect(try made([activity(1, on: "2026-10-02")]).months(now: noon).lowerBound == -2)
        #expect(try made([activity(1, on: "2026-12-08")]).firstWeek(now: noon) == -2)
    }

    @Test func aPlanIsDoneByTheSameActivityThatDay() throws {
        #expect(try made([], planned: [planned("Yoga")]).toDo(on: friday).count == 1)
        #expect(try made([activity(1)], planned: [planned("yoga")]).toDo(on: friday).isEmpty)
        #expect(try made([activity(1, "pilates")], planned: [planned("Yoga")]).toDo(on: friday).count == 1)
        #expect(try made([activity(1, on: "2026-12-24")], planned: [planned("Yoga")]).toDo(on: friday).count == 1)
    }

    @Test func aTrainedDayIsDoneOnToday() throws {
        let log = try made([activity(1)])
        guard case .done(let sessions, let runs, let others) = log.firstCard(DueMuscles(log, now: noon), now: noon) else { Issue.record("not done"); return }
        #expect(sessions.isEmpty && runs.isEmpty && others.count == 1)
    }

    @Test func canBeFound() throws {
        let log = try made([activity(1), activity(2, "other", title: "Climbing hall")])
        #expect(log.activities(matching: "climb").map(\.name) == ["Climbing hall"] && log.activities(matching: "YOGA").count == 1 && log.activities(matching: "").count == 2)
    }

    @Test func aDraftSaysWhatIsMissing() throws {
        var draft = ActivityDraft(today: friday)
        #expect(!draft.isDirty)
        #expect(try draft.body() == .init(performedOn: friday, kind: .pilates, title: "", durationS: nil, rpe: nil, notes: ""))
        (draft.hours, draft.minutes, draft.rpe) = ("1", "15", "6,5")
        #expect(try draft.body().durationS == 4500 && draft.body().rpe == 6.5 && draft.isDirty)
        draft.kind = .other
        #expect(throws: DraftProblem(message: "Give it a name")) { try draft.body() }
        (draft.title, draft.rpe) = (" Climbing ", "11")
        #expect(throws: DraftProblem(message: "How hard it was runs from 1 to 10")) { try draft.body() }
        let back = ActivityDraft(editing: try made([activity(1, time: "4500")]).activities[0])
        #expect(back.hours == "1" && back.minutes == "15" && !back.isNew)
    }

    @Test func aPlanFillsInTheActivity() throws {
        let log = try made([], planned: [planned("yoga")]), other = try made([], planned: [planned("Climbing", on: "2026-12-28")])
        #expect(ActivityDraft(doing: log.planned[0], today: friday).kind == .yoga)
        let draft = ActivityDraft(doing: other.planned[0], today: friday)
        #expect(draft.kind == .other && draft.title == "Climbing" && draft.day == friday) // never in the future
    }

    @Test func savingTwiceIsTheSameOne() async throws {
        let tests = SaveTests(), draft = ActivityDraft(today: friday), id = draft.id.uuidString.lowercased()
        await #expect(throws: KliftError.notConfirmed) { try await tests.api(FakeHTTP([("{}", 200), ("", 504)])).save(draft) }
        let http = FakeHTTP([("{}", 200), (activity(1), 200)])
        #expect(try await tests.api(http).save(draft).kind == .yoga)
        #expect(await tests.calls(http) == ["GET settings", "PUT \(id)"])
        #expect(await http.bodies().last?.contains(#""performed_on":"2026-12-25""#) == true)
    }
}

@Suite struct TrainingDaysTests {
    @Test func aDayCanHaveMoreThanOne() {
        var profile = TrainingProfile(level: .runs)
        profile.gymDays = [1, 3]
        profile.wodDays = [3]
        profile.toggle(.yoga, on: 3)
        profile.toggle(.functional, on: 3)
        #expect(profile.training(on: 1) == ["Lifting"] && profile.training(on: 3) == ["Lifting", "WOD", "Functional fitness", "Yoga"] && profile.training(on: 2).isEmpty)
        profile.toggle(.yoga, on: 3)
        #expect(!profile.does(.yoga) && profile.does(.functional, on: 3) && !profile.does(.functional, on: 2))
    }

    @Test func aNameAndTheLegsHoldForAllItsDays() {
        var profile = TrainingProfile(level: .runs)
        profile.toggle(.other, on: 1)
        profile.setTitle("Climbing")
        profile.setTiredLegs(true, after: .other)
        profile.toggle(.other, on: 5)
        profile.toggle(.cycling, on: 5)
        #expect(profile.otherDays == [.init(day: 1, kind: .other, title: "Climbing", tiredLegs: true), .init(day: 5, kind: .other, title: "Climbing", tiredLegs: true), .init(day: 5, kind: .cycling)])
        #expect(profile.training(on: 5) == ["Cycling", "Climbing"])
    }

    @Test func theServerGetsThem() throws {
        var profile = TrainingProfile(level: .runs)
        profile.toggle(.pilates, on: 2)
        #expect(String(decoding: try API.encoder.encode(profile), as: UTF8.self).contains(#""other_days":[{"#))
        profile.toggle(.pilates, on: 2)
        #expect(String(decoding: try API.encoder.encode(profile), as: UTF8.self).contains(#""other_days":[]"#)) // switched off: say so
    }
}
