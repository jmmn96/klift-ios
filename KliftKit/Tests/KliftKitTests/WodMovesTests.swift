import Foundation
import Testing
@testable import KliftKit

/// `catalogue.json` is klift's: its exercises, and its built-in WODs with their movements and muscles.
struct WodCatalogue: Decodable {
    struct Named: Decodable { let name, description: String; let moves, primaryMuscles, secondaryMuscles: [String] }
    let exercises: [Exercise]
    let wods: [Named]

    static func load() throws -> (log: Log, wods: [Named]) {
        let data = try Data(contentsOf: URL(filePath: #filePath).deletingLastPathComponent().appending(path: "catalogue.json"))
        let catalogue = try API.decoder.decode(WodCatalogue.self, from: data)
        var log = try KliftKitTests.log([])
        catalogue.exercises.forEach { log.put($0) } // the three of the test log get the catalogue's muscles
        return (log, catalogue.wods)
    }
}

@Suite struct WodMovesTests {
    let log: Log, wods: [WodCatalogue.Named]
    init() throws { (log, wods) = try WodCatalogue.load() }

    func names(_ said: [String]) -> [String] {
        said.map { log.reading(of: [WodMove(name: $0)], in: "").moves.first?.name ?? "?" }
    }
    func muscles(_ moves: [WodMove]) -> WorkedMuscles { log.reading(of: moves, in: "").muscles }

    @Test func withEqualWeightsTheMusclesAreThoseOfTheServer() {
        for wod in wods {
            // in a WOD text "pull-up" means a kipping one, so the strict one of klift's list is said in full
            let read = log.reading(of: wod.moves.map { WodMove(name: $0 == "Pull-up" ? "strict pull-up" : $0) }, in: "")
            // klift's own list has no limit; what you save takes 6 of each
            let primary = wod.primaryMuscles.prefix(6), secondary = (wod.primaryMuscles.dropFirst(6) + wod.secondaryMuscles).prefix(6)
            #expect(read.unknown == [] && read.muscles == WorkedMuscles(primary: Array(primary), secondary: Array(secondary)), "\(wod.name)")
        }
    }

    @Test func theWordsOfAClass() {
        #expect(names(["Pull-ups", "strict pull-ups", "L pull-ups", "C2B pull-ups", "KB swings", "Russian kettlebell swings", "muscle-ups"])
            == ["Kipping pull-up", "Pull-up", "Pull-up", "Chest-to-bar pull-up", "Kettlebell swing (American)", "Kettlebell swing (Russian)", "Ring muscle-up"])
        #expect(names(["wall-ball shots", "alternating DB snatches", "squat cleans", "squats", "back squats", "DUs", "shoulder to overhead", "T2B"])
            == ["Wall ball", "DB snatch", "Clean", "Air squat", "Back squat", "Double-under", "Push jerk", "Toes-to-bar"])
        #expect(names(["calorie row", "ring rows", "dumbbell rows", "echo bike", "burpees over the bar", "burpee box jump-overs", "ring handstand push-ups", "hand-release push-ups"])
            == ["Row", "Ring row", "Single-arm DB row", "Bike", "Bar-facing burpee", "Burpee box jump-over", "Handstand push-up", "Push-up"])
        #expect(names(["dumbbell push press", "dumbbell split cleans"]) == ["Push press", "Split clean"]) // words together go first
        #expect(names(["upright rows", "rowboat", "something else"]) == ["?", "?", "?"]) // never on a part of a word
    }

    @Test func shortWordsAreSpelledOutForTheModel() {
        #expect(WodReading.spelledOut("8 C2B, 5 HPC, 40 DUs, 12 cal") == "8 chest-to-bar pull-ups, 5 hang power cleans, 40 double-unders, 12 calorie")
        #expect(WodReading.spelledOut("4x6 bench, 2x22.5 kg, 6 x 200 m") == "6-6-6-6 bench, 6 x 200 m")
        #expect(names(["sentadillas", "saltos al cajón", "peso muerto"]) == ["Air squat", "Box jump", "Deadlift"])
    }

    @Test func weightsAreTakenOutForTheModel() {
        let said = [
            "Power cleans 60kg": "Power cleans", "Thrusters, 43 kg (95 lb)\nPull-ups": "Thrusters\nPull-ups", "15 swings 24/16": "15 swings",
            "Deadlifts 100/70\nHSPU": "Deadlifts\nhandstand push-ups", "40 wall balls 9/6": "40 wall balls", "15 OHS (43/30)": "15 overhead squats",
            "10 snatches 43/30 kg, 5 pistols": "10 snatches, 5 pistols", "15 devil press 2x22.5": "15 devil press", "12 devils press 22.5s, 24 T2B": "12 devils press, 24 toes-to-bar",
            "12 thrusters, 2 × 22.5 kg (50 lb)": "12 thrusters", "3 front squats @80%": "3 front squats", "5x5 back squat @ 100 kg": "5-5-5-5-5 back squat",
            "30 box jumps, 61 cm (24 in)\n6 bjo 60cm": "30 box jumps\n6 burpee box jump-overs", "21 swings, 24 kg (1.5 pood)": "21 swings",
            "For time, with a 9 kg (20 lb) vest:": "For time, with a vest:",
        ]
        for (written, read) in said { #expect(WodReading.spelledOut(written) == read, "\(written)") }
        // reps stay, also written with a slash
        for same in ["21/15/9 thrusters", "10/10 lunges", "1/2 squats", "30-20-10\n\n100 burpees, 20s on / 10s off x 8", "45s plank"] {
            #expect(WodReading.spelledOut(same) == same)
        }
    }

    @Test func distancesAreInMetresForTheModel() {
        #expect(WodReading.spelledOut("1k run, 5 km run, 1.5k row, 1 km echo bike") == "1000 m run, 5000 m run, 1500 m row, 1000 m echo bike")
        #expect(WodReading.spelledOut("1 mile (1.6 km) run\n2 miles\n10K") == "1600 m run\n3200 m\n10000 m")
        #expect(WodReading.spelledOut("15/12 cal row, 500/400 m ski") == "15 calorie row, 500 m ski")
        #expect(WodReading.spelledOut("A10k 1,000 m") == "A10k 1,000 m")
    }

    @Test func aSchemeOnItsOwnLineCountsForMovementsWithoutReps() {
        let couplet = [WodMove(name: "power cleans"), WodMove(name: "bar facing burpees")]
        for (text, total) in [("30-20-10\nPower cleans\nBar facing burpees", 60), ("1-2-3-4-5-6-7-8-9-10\nPower cleans 60kg\nBar facing burpees", 55),
                              ("  21 - 15 - 9 \nPower cleans\nBar facing burpees", 45), ("30 20 10\nPower cleans\nBar facing burpees", 60)] {
            #expect(log.reading(of: couplet, in: text).moves.map(\.total) == [total, total], "\(text)")
        }
    }

    @Test func aSchemeThatTheModelSplitsUpCountsWholeForEachMovementUnderIt() {
        func totals(_ moves: [WodMove], _ text: String) -> [String] { log.reading(of: moves, in: text).moves.map(\.label) }
        // what the model really gave
        let split = [WodMove(name: "Thrusters", reps: [21]), WodMove(name: "Bar muscle-ups", reps: [15]), WodMove(name: "Thrusters", reps: [9])]
        #expect(totals(split, "21-15-9\nThrusters 40/30\nBar muscle-ups") == ["Thruster 45", "Bar muscle-up 45"])
        // their own numbers stay, also for a movement that is in the scheme too
        let own = [WodMove(name: "thrusters", reps: [21]), WodMove(name: "burpees", reps: [15]), WodMove(name: "run", reps: [400], unit: .metres)]
        #expect(totals(own, "21-15-9\nThrusters\nthen 15 burpees\n400 m run") == ["Thruster 45", "Burpee 15", "Run 400 m"])
        let both = [WodMove(name: "burpees", reps: [21]), WodMove(name: "burpees", reps: [15])]
        #expect(totals(both, "21-15-9\nBurpees\nthen 15 burpees") == ["Burpee 60"])
        // a second scheme counts for the lines under it
        let two = [WodMove(name: "pull-ups", reps: [21]), WodMove(name: "chest-to-bar pull-ups", reps: [15]), WodMove(name: "burpees", reps: [9])]
        #expect(totals(two, "21-15-9\nPull-ups\n10-8\nChest-to-bar pull-ups\nBurpees") == ["Kipping pull-up 45", "Chest-to-bar pull-up 18", "Burpee 18"])
        let bike = [WodMove(name: "bike", reps: [30, 20, 10], unit: .calories), WodMove(name: "deadlifts", reps: [30]), WodMove(name: "handstand push-ups", reps: [20])]
        #expect(totals(bike, "30-20-10\ncal bike\ndeadlifts\nhspu") == ["Bike 60 cal", "Deadlift 60", "Handstand push-up 60"])
    }

    @Test func aSchemeCountsForEveryMovementAndAMadeUpOneIsDropped() {
        let read = log.reading(of: [WodMove(name: "thrusters", reps: [21, 15, 9]), WodMove(name: "bar muscle-ups")], in: "21-15-9 reps for time:\nThrusters\nBar muscle-ups")
        #expect(read.moves.map(\.total) == [45, 45])
        #expect(log.reading(of: [WodMove(name: "run", unit: .metres)], in: "Open gym today").moves.isEmpty)
        #expect(log.reading(of: [WodMove(name: "row")], in: "some rowing").moves.map(\.name) == ["Row"])
    }

    @Test func whatIsNotKnownIsSaidAndCountsForNothing() throws {
        let read = log.reading(of: [WodMove(name: "Thrusters", reps: [21, 15, 9]), WodMove(name: "Yoke yodel", reps: [5]), WodMove(name: "thruster", reps: [5], rounds: 2)], in: " 21-15-9 ")
        #expect(read.moves.map(\.label) == ["Thruster 55"] && read.unknown == ["Yoke yodel"] && read.text == "21-15-9")
        #expect(try KliftKitTests.log([]).reading(of: [WodMove(name: "Thruster")], in: "thrusters").unknown == ["Thruster"]) // not in this log
        let other = log.reading(of: [WodMove(name: "Run", reps: [400], rounds: 3, unit: .metres), WodMove(name: "Row", reps: [60], unit: .calories), WodMove(name: "Plank", reps: [60], unit: .seconds)], in: "")
        #expect(other.moves.map(\.label) == ["Run 1200 m", "Row 60 cal", "Plank 60 s"])
    }

    @Test func manyLightRepsDontWinAndOneHeavyLiftStillCounts() {
        let cindy = [WodMove(name: "pull-ups", reps: [5]), WodMove(name: "push-ups", reps: [10]), WodMove(name: "air squats", reps: [15])]
        #expect(Set(muscles(cindy).primaryMuscles).isSuperset(of: ["lats", "chest", "quads"]))
        let heavy = muscles([WodMove(name: "clean", reps: [3]), WodMove(name: "air squats", reps: [300])])
        #expect((heavy.primaryMuscles + heavy.secondaryMuscles).contains("traps"))
        // a movement without reps: they all count the same
        let same = [WodMove(name: "clean"), WodMove(name: "air squats", reps: [300])]
        #expect(muscles(same) == muscles([WodMove(name: "clean"), WodMove(name: "air squats")]))
        #expect(muscles([WodMove(name: "run", reps: [5]), WodMove(name: "pull-ups", reps: [500])]) == muscles([WodMove(name: "run"), WodMove(name: "pull-ups")]))
    }

    @Test func sixOfEachAtMostAndNoMuscleTwice() {
        let all = WorkedMuscles.of([(WorkedMuscles(primary: Muscle.allCases.prefix(8).map(\.rawValue), secondary: Muscle.allCases.suffix(8).map(\.rawValue)), 1)])
        #expect(all.primaryMuscles.count == 6 && all.secondaryMuscles.count == 6)
        #expect(Array(all.secondaryMuscles.prefix(2)) == Muscle.allCases[6..<8].map(\.rawValue))
        #expect(Set(all.primaryMuscles + all.secondaryMuscles).count == 12)
    }

    @Test func numbersStayWithinWhatAWorkoutCanHave() {
        let wild = WodMove(name: "x", reps: Array(repeating: .max, count: 500), rounds: .max)
        #expect(wild.total == 1_000_000_000 && WodMove(name: "x", reps: [-5], rounds: -1).total == nil)
    }

    // MARK: The draft

    func draft(_ text: String) -> WodDraft {
        var draft = WodDraft(session: nil, today: "2026-12-25")
        (draft.title, draft.text, draft.minutes) = ("Wednesday", text, "12")
        return draft
    }
    func read(_ text: String) -> WodReading { log.reading(of: [WodMove(name: "thrusters", reps: [45])], in: text) }

    @Test func whatIsPickedByHandWinsOverAReading() throws {
        var draft = draft("45 thrusters ")
        #expect(draft.needsReading && draft.muscles.isEmpty)
        draft.put(read(draft.text))
        #expect(!draft.needsReading && draft.muscles == read("").muscles)
        #expect(try draft.body().primaryMuscles == read("").muscles.primaryMuscles && !(draft.body().primaryMuscles ?? []).isEmpty)
        draft.muscles = WorkedMuscles(primary: ["chest"])
        #expect(draft.isChosenByHand && !draft.needsReading && draft.muscles.primaryMuscles == ["chest"])
        draft.forgetChosen()
        #expect(draft.muscles == read("").muscles)
    }

    @Test func aChangedTextIsReadAgain() {
        var draft = draft("45 thrusters")
        draft.put(read("45 thrusters"))
        draft.text = "50 burpees"
        #expect(draft.needsReading && draft.muscles.isEmpty)
        draft.put(read("45 thrusters")) // the answer for the old text comes late
        #expect(draft.currentReading == nil)
        draft.put(log.reading(of: [], in: "50 burpees")) // nothing found is read too
        #expect(!draft.needsReading && draft.muscles.isEmpty)
    }

    @Test func editingASavedResultDoesNotReadIt() throws {
        let saved = try KliftKitTests.log(results: [result(1, #""time_s":272,"rounds":null,"reps":null,"primary_muscles":["chest"],"secondary_muscles":[]"#)
            .replacingOccurrences(of: #""wod_id":7"#, with: #""wod_id":null"#).replacingOccurrences(of: #""description":"""#, with: #""description":"45 thrusters""#)])
        let draft = WodDraft(editing: saved.results[0])
        #expect(!draft.needsReading && draft.muscles.primaryMuscles == ["chest"])
    }

    @Test func aKeptDraftKeepsItsReadingAndAnOlderOneOpens() throws {
        var draft = draft("45 thrusters")
        draft.put(read(draft.text))
        #expect(try JSONDecoder().decode(WodDraft.self, from: JSONEncoder().encode(draft)) == draft)
        var kept = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(draft)) as? [String: Any])
        kept["reading"] = nil
        let old = try JSONDecoder().decode(WodDraft.self, from: JSONSerialization.data(withJSONObject: kept))
        #expect(old.needsReading && old.text == "45 thrusters")
    }
}
