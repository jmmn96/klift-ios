import Foundation
import Testing
@testable import KliftKit

private let server = ProcessInfo.processInfo.environment["KLIFT_LOCAL_SERVER"].flatMap(URL.init(string:))

/// Against a real Klift server in dev mode (README.md: Tests). Skipped without one. It leaves the log as it was.
@Suite(.enabled(if: server != nil), .serialized) struct ServerTests {
    let api = API(base: server!, http: LiveHTTP(), account: Account(store: LocalServerStore(), http: LiveHTTP()))

    @Test func readsTheWholeLogAndTheCopyKeepsIt() async throws {
        let log = try await api.log()
        #expect(log.exercises.count > 100 && !log.wods.isEmpty)
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try LogCopy(folder: folder).save(log)
        let back = try #require(LogCopy(folder: folder).load())
        #expect(back.exercises == log.exercises && back.bests == log.bests && back.entries.map(\.sets) == log.entries.map(\.sets) && back.bodyweight == log.bodyweight)
    }

    @Test func importsUndoesAndExports() async throws {
        let before = try await api.exportLifts(), count = try await api.log().entries.count
        let csv = Data("date,exercise,weight_kg,reps\n2025-03-04,Snatch,60,2\n2025-03-04,Klift test lift,10,5\n".utf8)
        let check = try await api.importLifts(csv, isCheck: true)
        #expect(check.entries == 2 && check.missingExercises == ["Klift test lift"] && check.importId == nil)
        await #expect(throws: KliftError.self) { try await api.importLifts(csv, isCheck: false) } // it says which exercise it doesn't know
        let done = try await api.importLifts(csv, isCheck: false, createMissing: true)
        #expect(try await api.log().entries.count == count + 2)
        #expect(try await api.importLifts(csv, isCheck: true).duplicates == 2)
        try await api.undoImport(try #require(done.importId))
        #expect(try await api.exportLifts() == before)
        let wrong = try await api.importLifts(Data("date,exercise,weight_kg,reps\n2025-03-04,Snatch,60,many\n".utf8), isCheck: true)
        #expect(wrong.errors.count == 1 && wrong.errors[0].row == 2)
    }

    /// The server reads what `CheckedCSV` made of a file.
    @Test func importsWhatWasChecked() async throws {
        let csv = CheckedCSV(Data("\u{FEFF}date;exercise;weight_kg;reps;notes\r\n2025-03-05;Sna\u{200B}tch;60,5;2;easy\r\n2025-03-05;Snatch;60;many;\r\n".utf8))
        let report = try await api.importLifts(try #require(csv.data), isCheck: true)
        #expect(csv.hidden == 1 && report.errors.map(\.row) == [3] && report.missingExercises == [])
    }

    @Test func exportsEverythingAsJSON() async throws {
        let file = try await api.exportAll()
        let all = try #require(try JSONSerialization.jsonObject(with: file) as? [String: Any])
        #expect(all["klift_export"] as? Int == 1 && all["lift_entries"] is [Any])
    }

    @Test func makesAnExerciseAndChangesItsMuscles() async throws {
        var new = NewExercise(name: "Klift test \(UUID().uuidString.prefix(8))")
        new.muscles.next(.quads)
        let made = try await api.create(new)
        #expect(made.custom && made.primaryMuscles == ["quads"])
        new.muscles.next(.quads)
        #expect(try await api.setMuscles(new.muscles, of: made).secondaryMuscles == ["quads"])
        await #expect(throws: KliftError.refused("'\(made.name)' already exists")) { try await api.create(new) }
    }

    @Test func aClassWodAndANamedOneKeepTheirMuscles() async throws {
        let log = try await api.log(), title = "Klift test \(UUID().uuidString.prefix(8))"
        #expect(log.wods.filter { !$0.isCustom }.allSatisfy { !$0.muscles.primaryMuscles.isEmpty })
        var draft = WodDraft(session: nil, today: calendarDay(.now))
        (draft.title, draft.minutes) = (title, "5")
        draft.muscles.next(.chest)
        let once = try await api.save(draft, in: log) { _ in }
        #expect(once.wod == nil && once.result.primaryMuscles == ["chest"])
        draft.savesAsNamed = true
        let named = try await api.save(draft, in: try await api.log()) { _ in }, wod = try #require(named.wod)
        #expect(wod.primaryMuscles == ["chest"] && named.result.wodId == wod.id && named.result.primaryMuscles == [])
        #expect(try await api.setMuscles(WorkedMuscles(primary: ["lats"], secondary: ["abs"]), of: wod).muscles == WorkedMuscles(primary: ["lats"], secondary: ["abs"]))
        for result in [once.result, named.result] { try await api.deleteResult(result.id) }
    }
}
