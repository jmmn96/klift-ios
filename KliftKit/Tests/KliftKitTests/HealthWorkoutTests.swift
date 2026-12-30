import Foundation
import Testing
@testable import KliftKit

/// Other workouts from Apple Health (klift ADR 0070). noon is Friday 25 December 2026.
private let friday = "2026-12-25", wednesday = "2026-12-23"
private let started = noon.addingTimeInterval(-3 * 3600)

private func id(_ n: Int) -> UUID { UUID(uuidString: "00000000-0000-0000-0004-00000000000\(n)")! }
private func workout(_ n: Int, _ kind: ActivityKind = .cycling, _ title: String = "", after seconds: Double = 0, minutes: Double = 45) -> HealthWorkout {
    HealthWorkout(id: id(n), start: started.addingTimeInterval(seconds), seconds: minutes * 60, kind: kind, title: title)
}
private func activity(_ uuid: UUID, _ kind: String, title: String = "") -> String {
    #"{"id":"\#(uuid.uuidString)","performed_on":"\#(friday)","kind":"\#(kind)","title":"\#(title)","duration_s":3600,"rpe":null,"notes":"","created_at":"\#(friday)T08:00:00Z","updated_at":"\#(friday)T08:00:00Z"}"#
}
private func time(_ date: Date) -> String { "\"\(date.formatted(.iso8601))\"" }
private func made(activities: [String] = [], sessions: [String] = [], entries: [String] = []) throws -> Log {
    let more = rest.replacingOccurrences(of: #""planned":[]"#, with: #""planned":[],"activities":[\#(activities.joined(separator: ","))]"#)
    let json = #"{"bests":{},\#(more),"exercises":[\#(squat)],"sessions":[\#(sessions.joined(separator: ","))],"entries":[\#(entries.joined(separator: ","))],"results":[]}"#
    return try API.decoder.decode(Log.self, from: Data(json.utf8))
}
private func lifted(_ day: String = friday, started: String = "null", ended: String = "null") throws -> Log {
    try made(sessions: [session(monday, day, started: started, ended: ended)], entries: [entry(1, in: monday, on: day, squat, [set(100, 5)])])
}

@Suite struct HealthWorkoutTests {
    private func new(_ log: Log, _ found: [HealthWorkout], ignored: Set<String> = []) -> [UUID] { log.missing(found, ignored: ignored, now: noon).map(\.id) }

    @Test func oneComesInOnce() throws {
        #expect(try new(made(), [workout(2, after: 4000), workout(1)]) == [id(1), id(2)]) // oldest first
        #expect(try new(made(activities: [activity(id(1), "yoga")]), [workout(1)]).isEmpty)
        #expect(try new(made(), [workout(1)], ignored: [id(1).uuidString]).isEmpty) // deleted in Klift before
    }

    @Test func tooShortOrTooLongIsLeftOut() throws {
        #expect(try new(made(), [workout(1, minutes: 4.9), workout(2, after: 600, minutes: 73 * 60)]).isEmpty)
        #expect(try new(made(), [workout(1, minutes: 5)]) == [id(1)])
    }

    @Test func twoWatchesAreOneWorkout() throws {
        #expect(try new(made(), [workout(1), workout(2, after: 30)]) == [id(1)])
        #expect(try new(made(), [workout(1), workout(2, after: 30)], ignored: [id(1).uuidString]).isEmpty) // the other watch doesn't bring it back
    }

    @Test func twoRidesOfOneDayBothComeIn() throws {
        let both = [workout(1), workout(2, after: 4000)]
        #expect(try new(made(), both) == [id(1), id(2)])
        #expect(try new(made(activities: [activity(id(1), "cycling")]), both) == [id(2)]) // the second one read later
    }

    @Test func aKindThatIsTypedInThatDayIsLeftOut() throws {
        let log = try made(activities: [activity(id(9), "cycling"), activity(id(8), "other", title: "Rowing")])
        #expect(new(log, [workout(1)]).isEmpty)
        #expect(new(log, [workout(1, .swimming)]) == [id(1)])
        #expect(new(log, [workout(1, .other, "rowing")]).isEmpty)
        #expect(new(log, [workout(1, .other, "Hiking")]) == [id(1)])
    }

    @Test func strengthWorkThatIsInKliftIsLeftOut() throws {
        let timed = try lifted(started: time(started), ended: time(started.addingTimeInterval(3600)))
        for name in ["Strength training", "HIIT", "Cross training", "Core training"] { #expect(new(timed, [workout(1, .other, name)]).isEmpty) }
        #expect(new(timed, [workout(1, .other, "Strength training", after: 4000)]) == [id(1)]) // another time that day
        #expect(new(timed, [workout(1, .cycling)]) == [id(1)])
        // no times: the day counts
        #expect(try new(lifted(), [workout(1, .other, "Strength training", after: 3600)]).isEmpty)
        #expect(try new(lifted(wednesday), [workout(1, .other, "Strength training")]) == [id(1)])
        // a session with nothing in it is no training, unless it is going on
        #expect(try new(made(sessions: [session(monday, friday)]), [workout(1, .other, "HIIT")]) == [id(1)])
        #expect(try new(made(sessions: [session(monday, friday, started: time(started))]), [workout(1, .other, "HIIT")]).isEmpty)
    }

    @Test func whatIsSent() throws {
        #expect(workout(1, .other, "Rowing").body == .init(performedOn: friday, kind: .other, title: "Rowing", durationS: 2700, rpe: nil, notes: "From Apple Health"))
        #expect(workout(1, .yoga, "Yoga").body.title == "")
    }

    @Test func saysWhatCameIn() {
        #expect(healthNote(runs: (3, 2), workouts: (1, 1)) == "2 runs and 1 workout added.")
        #expect(healthNote(runs: nil, workouts: (4, 2)) == "2 workouts added.")
        #expect(healthNote(runs: (3, 0), workouts: nil) == "All your runs are in Klift.")
        #expect(healthNote(runs: (0, 0), workouts: (0, 0)).hasPrefix("No runs or workouts found."))
    }
}
