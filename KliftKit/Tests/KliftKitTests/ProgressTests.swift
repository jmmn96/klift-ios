import Foundation
import Testing
@testable import KliftKit

/// The numbers on Progress (klift ADR 0044). noon is Friday 25 December 2026; ten weeks before is 16 October.
@Suite struct ProgressTests {
    /// One lift on each day, with bests over all of them, as the server sends them.
    private func made(_ days: [(day: String, sets: [String])], _ lift: String = squat, id: Int = 1) throws -> Log {
        let ids = days.indices.map { String(format: "6F9619FF-8B86-4011-B42D-00CF4FC965%02d", $0) }
        let sessions = zip(ids, days).map { session($0, $1.day) }, entries = zip(ids, days).enumerated().map { entry($0 + 1, in: $1.0, on: $1.1.day, lift, $1.1.sets) }
        var log = try API.decoder.decode(Log.self, from: Data(#"{"bests":{},\#(rest),"exercises":[\#(lift)],"sessions":[\#(sessions.joined(separator: ","))],"entries":[\#(entries.joined(separator: ","))],"results":[]}"#.utf8))
        for entry in log.entries { log.add(entry) }
        return log
    }
    private func change(_ days: [(day: String, sets: [String])]) throws -> RecordChange? { try made(days).recordChange(of: 1, now: noon) }

    @Test func aRecordIsComparedAtItsOwnReps() throws {
        // 110 × 3 now. Ten weeks ago 105 × 1 and 100 × 5: only 100 was lifted for at least 3
        #expect(try change([("2026-10-01", [set(105, 1), set(100, 5)]), ("2026-12-20", [set(110, 3)])]) == RecordChange(gain: 10, isReps: false))
        // The other way around, a heavy single now counts against every set
        #expect(try change([("2026-10-01", [set(100, 5)]), ("2026-12-20", [set(110, 1)])]) == RecordChange(gain: 10, isReps: false))
    }

    @Test func anOldRecordHasNotMoved() throws {
        #expect(try change([("2026-10-01", [set(120, 3)]), ("2026-12-20", [set(110, 3)])]) == RecordChange(gain: 0, isReps: false))
    }

    @Test func tenWeeksAgoCountsAndADayLaterDoesNot() throws {
        #expect(try change([("2026-10-16", [set(100, 3)]), ("2026-12-20", [set(110, 3)])]) == RecordChange(gain: 10, isReps: false))
        #expect(try change([("2026-10-17", [set(100, 3)]), ("2026-12-20", [set(110, 3)])]) == nil)
    }

    @Test func nothingToCompareIsNotAGain() throws {
        #expect(try change([]) == nil)
        #expect(try change([("2026-10-01", [set(100, 1)]), ("2026-12-20", [set(110, 3)])]) == nil) // never 3 reps before
        #expect(try change([("2026-10-01", [set(100, 3, warmup: true)]), ("2026-12-20", [set(110, 3)])]) == nil)
    }

    @Test func aLiftWithoutWeightComparesReps() throws {
        let log = try made([("2026-10-01", [set(0, 6)]), ("2026-12-20", [set(0, 8)])], pullUp, id: 3)
        #expect(log.recordChange(of: 3, now: noon) == RecordChange(gain: 2, isReps: true))
        #expect(log.work(of: 3, now: noon).weeks.allSatisfy { $0.kg == 0 })
    }

    @Test func workIsWeightTimesRepsWithoutWarmUps() throws {
        let work = try made([("2026-12-25", [set(60, 5, warmup: true), set(100, 5), set(100, 5), set(100, 5)]), ("2026-12-19", [set(90, 5)]), ("2026-12-18", [set(50, 2)])]).work(of: 1, now: noon)
        #expect(work.weeks.count == 10 && work.weeks.last == .init(end: "2026-12-25", kg: 1950)) // seven days: the 19th up to today
        #expect(work.weeks[8] == .init(end: "2026-12-18", kg: 100))
    }

    @Test func theLastFiveWeeksAgainstTheFiveBefore() throws {
        // Five weeks end on 20 November; the 21st belongs to the newer half
        let work = try made([("2026-11-20", [set(100, 10)]), ("2026-11-21", [set(100, 11)]), ("2026-10-16", [set(500, 5)])]).work(of: 1, now: noon)
        #expect(work.before == 1000 && work.lately == 1100 && work.percent == 10) // the 16th of October is ten weeks and a day ago
        #expect(try made([("2026-12-20", [set(100, 5)])]).work(of: 1, now: noon).percent == nil)
        #expect(try made([("2026-11-01", [set(100, 5)])]).work(of: 1, now: noon).percent == nil) // nothing lately: no "100% less"
    }

    @Test func runningByCalendarWeek() throws {
        func run(_ n: Int, _ day: String, _ metres: Int) -> String {
            #"{"id":"00000000-0000-0000-0001-00000000000\#(n)","performed_on":"\#(day)","started_at":null,"distance_m":\#(metres),"duration_s":1800,"kind":"easy","ascent_m":null,"avg_hr":null,"rpe":null,"notes":"","source":"manual","external_id":null,"created_at":"\#(day)T08:00:00Z","updated_at":"\#(day)T08:00:00Z"}"#
        }
        let more = rest.replacingOccurrences(of: #""runs":[]"#, with: #""runs":[\#([run(1, "2026-12-21", 5000), run(2, "2026-12-25", 7000), run(3, "2026-12-20", 4000)].joined(separator: ","))]"#)
        let log = try API.decoder.decode(Log.self, from: Data(#"{"bests":{},\#(more),"exercises":[],"sessions":[],"entries":[],"results":[]}"#.utf8))
        let weeks = log.runWeeks(3, now: noon)
        #expect(weeks.map(\.metres) == [0, 4000, 12_000] && weeks.map(\.monday) == ["2026-12-07", "2026-12-14", "2026-12-21"])
    }
}
