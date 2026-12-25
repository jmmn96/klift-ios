import Foundation
import Testing
@testable import KliftKit

/// Finding exercises by the muscle they work (klift #123), with a part of the server's real list.
@Suite struct MuscleSearchTests {
    let log = try! RoutineMakerTests().log()

    @Test(arguments: [
        ("hamstrings", "Hamstrings"), ("Hams", "Hamstrings"), ("ham", "Hamstrings"), ("bicep", "Biceps"), ("upper back", "Upper back"), ("back", "Back"), ("arms", "Arms"),
        ("leg", "Legs"), ("delts", "Shoulders"), ("side delts", "Side delts"), ("calf", "Calves"), ("pecs", "Chest"), ("butt", "Glutes"), ("core", "Core"),
    ])
    func knowsWhatIsMeant(text: String, name: String) { #expect(MuscleChoice.meant(by: text)?.name == name) }

    @Test(arguments: ["", "ba", "but", "butterfly", "back squat", "row", "snatch", "lateral raise", "glutes and arms"])
    func leavesOtherWordsAlone(text: String) { #expect(MuscleChoice.meant(by: text) == nil) }

    @Test func aMuscleFindsWhatMainlyWorksItFirst() {
        let found = log.find("hamstrings")
        #expect(found.named.isEmpty && found.choice?.name == "Hamstrings")
        #expect(found.main.map(\.name) == ["Leg curl", "DB Romanian deadlift", "Romanian deadlift", "Single-leg RDL", "Stiff-leg deadlift"])
        #expect(found.also.map(\.name).contains("Hip thrust") && Set(found.also.map(\.id)).isDisjoint(with: found.main.map(\.id)))
        #expect(log.find("glutes").main.prefix(3).allSatisfy { $0.primaryMuscles == ["glutes"] }) // what works little else goes first
    }

    @Test func aNameStillWins() {
        let found = log.find("back")
        #expect(Set(found.named.map(\.name)) == ["Back squat", "Back extension", "DB kickback", "Behind-the-back cable curl"] && found.choice?.name == "Back")
        #expect(!(found.main + found.also).contains { ["Back squat", "Back extension"].contains($0.name) }) // each only once
        #expect(log.find("back squat").named.map(\.name) == ["Back squat"] && log.find("back squat").choice == nil)
    }

    @Test func aChosenMuscleNeedsNoText() {
        let back = MuscleChoice.parts.first { $0.name == "Back" }!, found = log.find("", muscle: back)
        #expect(found.named.isEmpty && found.main.map(\.name).contains("Lat pulldown"))
        #expect(log.find("row", muscle: back).main.allSatisfy { $0.name.contains("row") } && !log.find("row", muscle: back).main.isEmpty)
        #expect(log.find("curl", muscle: back).isEmpty)
    }

    @Test func whatYouDoMostGoesFirst() throws {
        let used = try RoutineMakerTests().log([("2026-12-20", "Romanian deadlift", [set(80, 8)])])
        #expect(used.find("hamstrings").main.map(\.name).prefix(3) == ["Leg curl", "Romanian deadlift", "DB Romanian deadlift"]) // of those that work as much else
    }

    @Test func everyMuscleCanBeChosenOnce() {
        let all = MuscleChoice.parts + MuscleChoice.single
        #expect(Set(all.flatMap(\.muscles)) == Set(Muscle.allCases) && Set(all.map(\.name)).count == all.count)
    }
}
