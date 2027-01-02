import Foundation
import Testing
@testable import KliftKit

@Suite struct LogCopyTests {
    @Test func theCopyIsTheSameLog() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let copy = LogCopy(folder: folder)
        #expect(copy.load() == nil)
        // Every kind of thing in it: sets with and without RPE, a WOD result, bests and rest times by exercise
        let original = try log([mondaySquat], results: [result(1, #""time_s":272,"rounds":null,"reps":null"#)])
        try copy.save(original)
        let back = try #require(LogCopy(folder: folder).load())
        #expect(back.entries.map(\.sets) == original.entries.map(\.sets) && back.bests == original.bests && back.settings == original.settings)
        #expect(back.results.map(\.timeS) == [272] && back.wods == original.wods && back.exercises == original.exercises)
        #expect(abs(back.entries[0].createdAt.timeIntervalSince(original.entries[0].createdAt)) < 0.002)
        #expect(back.sessions.map(\.performedOn) == original.sessions.map(\.performedOn))
        try copy.clear()
        try copy.clear()
        #expect(copy.load() == nil)
    }

    @Test func anUnknownVersionIsIgnored() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let copy = LogCopy(folder: folder), file = folder.appending(path: "log-copy.json")
        try copy.save(try log())
        let text = try String(contentsOf: file, encoding: .utf8)
        #expect(text.contains(#""version":7"#))
        try text.replacingOccurrences(of: #""version":7"#, with: #""version":2"#).write(to: file, atomically: true, encoding: .utf8)
        #expect(copy.load() == nil)
    }
}

@Suite struct CelebrationTests {
    func lift(_ sets: [String]) throws -> Entry { try API.decoder.decode(Entry.self, from: Data(entry(2, in: today, on: "2026-12-25", squat, sets).utf8)) }

    @Test func aHeavierSetSaysByHowMuch() throws {
        let new = try #require(Celebration(try lift([set(115, 2)]), before: try log().bests[1]))
        #expect(new.big == "115" && new.unit == "kg × 2" && new.gain == "+5 kg" && new.old == "110 kg × 3" && new.barWeight == 115)
        #expect(new.from == (try log().bests[1]?.heaviest?.weightKg)) // it counts up from there
        #expect(Celebration(try lift([set(100, 5)]), before: try log().bests[1]) == nil)
        #expect(Celebration(try lift([set(100, 5)]), before: nil) == nil) // the first time is not a record
    }

    @Test func aFasterWodSaysByHowMuch() throws {
        let results = try log(results: [
            result(1, #""time_s":305,"rounds":null,"reps":null"#), result(2, #""time_s":272,"rounds":null,"reps":null"#),
            result(3, #""time_s":200,"rounds":null,"reps":null"#, scale: "scaled"),
        ]).results
        let new = try #require(Celebration(results[1], beating: results[0]))
        #expect(new.title == "Fran (Rx)" && new.gain == "0:33 faster" && new.old == "s1")
        #expect(Celebration(results[0], beating: results[1]) == nil && Celebration(results[2], beating: results[0]) == nil && Celebration(results[0], beating: nil) == nil)
    }
}

@Suite struct CSVTests {
    let report = #"{"dry_run":true,"import_id":null,"entries":3,"sets":9,"duplicates":1,"first_date":"2025-03-04","last_date":"2025-03-06","exercises":2,"sessions":2,"missing_exercises":["Log press"],"created_exercises":[],"errors":[],"more_errors":0}"#

    @Test func checksFirstAndSendsTheFileAsItIs() async throws {
        let http = FakeHTTP([("{}", 200), (report, 200)]), csv = Data("date,exercise\n".utf8)
        let answer = try await SaveTests().api(http).importLifts(csv, isCheck: true)
        #expect(!answer.canImport(creatingMissing: false) && answer.canImport(creatingMissing: true))
        let request = try #require(await http.asked.last)
        #expect(request.url?.absoluteString == "https://klift.example/api/v1/import/lifts.csv?dry_run=true&create_missing=false")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "text/csv" && request.httpBody == csv)
    }

    @Test func namesTheRowThatIsWrong() throws {
        let bad = report.replacingOccurrences(of: #""errors":[]"#, with: #""errors":[{"row":4,"column":"reps","message":"must be a number"},{"row":5,"column":null,"message":"is empty"}]"#)
        let answer = try API.decoder.decode(ImportReport.self, from: Data(bad.utf8))
        #expect(answer.errors.map(\.text) == ["Row 4, reps: must be a number", "Row 5: is empty"] && !answer.canImport(creatingMissing: true))
    }
}
