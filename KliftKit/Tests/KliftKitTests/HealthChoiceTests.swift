import Foundation
import Testing
@testable import KliftKit

@Suite struct HealthChoiceTests {
    /// It waits on the phone after a sign-out, for the same person and for nobody else (#112).
    @Test func onlyForTheSamePerson() throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        let ana = HealthChoice(user: "ana", runs: true, sleep: false, isAnswered: true, deletedRuns: ["one"])
        try KeptFile<HealthChoice>("health-choice", folder: folder).save(ana)
        let kept = try #require(try KeptFile<HealthChoice>("health-choice", folder: folder).load())
        #expect(kept.for("ana") == ana)
        #expect(kept.for("ben") == nil)
        #expect(kept.for(nil) == nil)
    }

    /// A file kept before there were other workouts has no answer about them.
    @Test func anOldFileStillOpens() throws {
        let old = #"{"user":"ana","runs":true,"sleep":false,"isAnswered":true,"deletedRuns":["one"]}"#
        let choice = try JSONDecoder().decode(HealthChoice.self, from: Data(old.utf8))
        #expect(choice.runs && choice.workouts == nil && choice.deletedRuns == ["one"])
    }
}
