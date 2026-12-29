import Foundation
import Testing
@testable import KliftKit

/// "Make me a routine" (klift ADR 0047), with the real list of the server: `routine-groups.json` is what it sends, for the exercises in it.
@Suite struct RoutineMakerTests {
    static let list: String = {
        let file = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "routine-groups.json")
        return try! String(contentsOf: file, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
    }()
    static let every = ["glutes", "legs", "heavy_legs", "chest", "back", "shoulders", "arms", "core"]

    /// Lifts as (day, name, sets).
    func log(_ lifts: [(String, String, [String])] = [], routines: String = "[]", restS: Int = 120) throws -> Log {
        let plain = try API.decoder.decode(Log.self, from: Data(#"{"bests":{},\#(rest),\#(Self.list.dropFirst().dropLast()),"sessions":[],"entries":[],"results":[]}"#.utf8))
        let entries = try lifts.enumerated().map { n, lift in
            let id = try #require(plain.exercises.first { $0.name == lift.1 }).id
            let exercise = try #require(Self.list.split(separator: "\n").first { $0.hasPrefix("{\"id\":\(id),") })
            return entry(n % 10, in: monday, on: lift.0, exercise.hasSuffix(",") ? String(exercise.dropLast()) : String(exercise), lift.2)
        }
        let settings = rest.replacingOccurrences(of: #""rest_s":120"#, with: #""rest_s":\#(restS)"#).replacingOccurrences(of: #""routines":[]"#, with: #""routines":\#(routines)"#)
        return try API.decoder.decode(Log.self, from: Data(#"{"bests":{},\#(settings),\#(Self.list.dropFirst().dropLast()),"sessions":[],"entries":[\#(entries.joined(separator: ","))],"results":[]}"#.utf8))
    }

    func make(_ log: Log, _ keys: Set<String>, _ minutes: Int = 45, _ setup: RoutineMaker.Setup = .gym, isNew: Bool = false, noBarbell: Bool = false, oneSided: Bool = false) -> RoutineMaker {
        RoutineMaker(.init(keys, minutes: minutes, setup: setup, isNew: isNew, noBarbell: noBarbell, oneSided: oneSided), log: log, now: noon)
    }
    func lines(_ made: RoutineMaker) -> [String] { made.items.map { "\($0.exercise.name) \($0.text)" } }

    @Test func glutesInAGym() throws {
        let made = make(try log(), ["glutes"])
        #expect(lines(made) == ["Hip thrust 3 × 10", "Romanian deadlift 3 × 10", "Bulgarian split squat 2 × 10 each side", "Back extension 2 × 12"])
        #expect(made.minutes == 41 && made.name == "Glutes" && made.trainedLately.isEmpty && made.tooFew.isEmpty)
        #expect(try lines(make(log(), ["glutes"], isNew: true)).first == "Hip thrust 2 × 10")
    }

    static let ways = [false, true].flatMap { a in [false, true].flatMap { b in [false, true].map { (isNew: a, noBarbell: b, oneSided: $0) } } }

    @Test(arguments: RoutineMaker.Setup.allCases, ways)
    func theLimitsHoldForEveryChoice(setup: RoutineMaker.Setup, way: (isNew: Bool, noBarbell: Bool, oneSided: Bool)) throws {
        let isNew = way.isNew
        let log = try log(), byKey = Dictionary(uniqueKeysWithValues: log.routineGroups.map { ($0.key, $0) })
        #expect(log.routineGroups.map(\.key) == Self.every)
        for first in Self.every {
            for second in Self.every {
                for time in RoutineMaker.times {
                    func again(_ keys: Set<String>) -> RoutineMaker { make(log, keys, time, setup, isNew: isNew, noBarbell: way.noBarbell, oneSided: way.oneSided) }
                    let made = again([first, second]), what = "\(first) \(second) \(time) \(setup) \(way)"
                    #expect(made == again([second, first]), "\(what)") // the same answers, the same routine
                    #expect(!way.noBarbell || !made.items.contains { $0.exercise.isBarbell }, "\(what)")
                    #expect(!way.oneSided || !made.notOneSided.isEmpty || made.items.allSatisfy(\.exercise.unilateral), "\(what)")
                    let left = Set([first, second]).subtracting(made.tooFew.map(\.key))
                    #expect(made.items.isEmpty == left.isEmpty, "\(what)")
                    #expect(made.minutes <= time + 2 && Set(made.items.map(\.id)).count == made.items.count, "\(what)")
                    var sets: [String: Double] = [:]
                    for item in made.items {
                        for key in item.exercise.primaryMuscles { sets[key, default: 0] += Double(item.sets) }
                        for key in item.exercise.secondaryMuscles { sets[key, default: 0] += Double(item.sets) / 2 }
                        let pick = try #require(left.sorted { byKey[$0]!.isHeavy && !byKey[$1]!.isHeavy }.compactMap { byKey[$0]!.all.first { $0.exerciseId == item.id } }.first, "\(what)")
                        #expect(setup.has.contains(pick.setup) && (pick.simple || !isNew) && item.reps == pick.reps, "\(what) \(item.exercise.name)")
                        #expect(isNew ? item.sets == 2 : (2...3).contains(item.sets), "\(what) \(item.exercise.name)")
                    }
                    #expect(sets.values.allSatisfy { $0 <= 11 }, "\(what)")
                    if made.items.count > 2 || time > 30 { // every chosen group gets something
                        for key in left { #expect(byKey[key]!.muscles.contains { sets[$0] ?? 0 >= 2 }, "\(what)") }
                    }
                }
            }
        }
    }

    @Test func dumbbellsInsteadOfABarbell() throws {
        let log = try log()
        #expect(lines(make(log, ["arms"], noBarbell: true)) == ["DB curl 3 × 10 each side", "Triceps pushdown 3 × 10", "Hammer curl 2 × 12 each side", "DB skull crusher 2 × 10"])
        #expect(lines(make(log, ["chest"], noBarbell: true)).first == "DB bench press 3 × 10" && lines(make(log, ["glutes"], noBarbell: true)).contains("DB Romanian deadlift 3 × 10"))
        // of two alike, the one with dumbbells, also before one you already do
        let rows = try self.log([("2026-12-20", "Seated cable row", [set(50, 10)])])
        #expect(lines(make(rows, ["back"], noBarbell: true))[1] == "Single-arm DB row 3 × 10 each side" && lines(make(rows, ["back"]))[1] == "Seated cable row 3 × 10")
    }

    @Test func legsWithMachinesAndCalvesLast() throws {
        let log = try log()
        #expect(lines(make(log, ["legs"])) == ["Back squat 3 × 10", "Romanian deadlift 3 × 10", "Leg extension 2 × 12", "Glute bridge 2 × 15", "Calf raise 2 × 12"])
        #expect(lines(make(log, ["legs"], isNew: true)) == ["Leg press 2 × 10", "DB Romanian deadlift 2 × 10", "Leg extension 2 × 12", "Leg curl 2 × 12", "Calf raise 2 × 12"])
        #expect(lines(make(log, ["legs"], 60, .dumbbells)).allSatisfy { !$0.hasPrefix("Leg ") && !$0.hasPrefix("Calf") })
        // with another group too: last of all, and never before every muscle of both groups had an exercise
        let both = make(log, ["legs", "chest"], 60)
        #expect(both.items.last?.exercise.name == "Calf raise" && lines(both).contains("Bench press 3 × 10"))
        #expect(!lines(make(log, ["glutes"], 60)).contains { $0.hasPrefix("Calf") })
    }

    /// For people who run too (klift ADR 0064).
    @Test func heavyLegs() throws {
        let log = try log(), made = make(log, ["heavy_legs"])
        #expect(lines(made) == ["Back squat 3 × 5", "Romanian deadlift 3 × 5", "Leg curl 2 × 5", "Calf raise 2 × 5"] && made.name == "Heavy legs")
        #expect(log.routineGroups.filter(\.isHeavy).map(\.key) == ["heavy_legs"])
        // with another group: what is heavy first, and a lift of both has its reps
        let both = lines(make(log, ["glutes", "heavy_legs"], 60))
        #expect(both.first == "Back squat 3 × 5" && both.allSatisfy { !$0.hasPrefix("Hip thrust") || $0.hasSuffix("× 5") }, "\(both)")
        for made in choices(log, "heavy_legs") { #expect(made.items[0].exercise.name != "Leg curl" && made.items.allSatisfy { $0.reps == 5 }, "\(lines(made))") }
        #expect(choices(log, "heavy_legs").count >= 4)
        // not for someone new, whatever there is to train with; without a gym it is about the equipment
        let new = make(log, ["heavy_legs"], isNew: true), home = make(log, ["heavy_legs"], 45, .dumbbells)
        #expect(new.items.isEmpty && new.isTooEarly && home.items.isEmpty && !home.isTooEarly && home.tooFew.count == 1)
        #expect(!make(log, ["legs"], isNew: true).isTooEarly)
    }

    @Test func aServerWithoutLastMuscles() throws {
        let older = Self.list.replacingOccurrences(of: #""last":["calves"],"#, with: "").replacingOccurrences(of: #""last":[],"#, with: "")
        #expect(older != Self.list && !older.contains(#""last""#))
        let log = try API.decoder.decode(Log.self, from: Data(#"{"bests":{},\#(rest),\#(older.dropFirst().dropLast()),"sessions":[],"entries":[],"results":[]}"#.utf8))
        #expect(lines(make(log, ["legs"])) == ["Back squat 3 × 10", "Romanian deadlift 3 × 10", "Leg extension 2 × 12", "Leg curl 2 × 12", "Glute bridge 2 × 15"])
    }

    @Test func oneArmOrLegAtATime() throws {
        let log = try log(), arms = make(log, ["arms"], oneSided: true)
        #expect(lines(arms) == ["DB curl 3 × 10 each side", "Single-arm triceps pushdown 3 × 12 each side", "Hammer curl 2 × 12 each side", "1-arm overhead triceps extension 2 × 12 each side"] && arms.notOneSided.isEmpty)
        // there is no one-arm exercise for the chest: it says so and gives the usual ones, and the arms keep theirs
        let both = make(log, ["arms", "chest"], 60, oneSided: true)
        #expect(both.notOneSided.map(\.name) == ["Chest"] && both.items.map(\.exercise.name).contains("Bench press") && !both.items.map(\.exercise.name).contains("Barbell curl"))
    }

    @Test func saysWhenThereIsTooLittle() throws {
        let made = make(try log(), ["arms", "glutes"], 45, .none)
        #expect(made.tooFew.map(\.name) == ["Arms"] && made.name == "Glutes" && !made.items.isEmpty)
        let log = try log()
        #expect(make(log, ["back"], 45, .none).items.isEmpty && make(log, []).items.isEmpty)
    }

    @Test func ofTwoAlikeTheOneYouDo() throws {
        let lately = try log([("2026-12-20", "DB Romanian deadlift", [set(20, 10)])])
        #expect(lines(make(lately, ["glutes"]))[1] == "DB Romanian deadlift 3 × 10") // not the barbell one, in the same place
        let old = try log([("2026-10-20", "DB Romanian deadlift", [set(20, 10)])])
        #expect(lines(make(old, ["glutes"]))[1] == "Romanian deadlift 3 × 10")
    }

    @Test func lessAfterAFullWeek() throws {
        let made = make(try log([("2026-12-22", "Hip thrust", Array(repeating: set(80, 8), count: 14))]), ["glutes"])
        #expect(made.trainedLately.map(\.muscle) == [.glutes] && made.trainedLately.map(\.sets) == [14])
        #expect(made.items.map(\.sets) == [2, 2, 2]) // 20 a week at most
        let most = make(try log([("2026-12-22", "Hip thrust", Array(repeating: set(80, 8), count: 30))]), ["glutes"])
        #expect(most.items.map(\.sets) == [2, 2]) // the user asked for it: never nothing
        #expect(make(try log([("2026-12-17", "Hip thrust", Array(repeating: set(80, 8), count: 14))]), ["glutes"]).trainedLately.isEmpty)
    }

    @Test func aShorterRestTakesLessTime() throws {
        let short = make(try log(restS: 60), ["glutes"]), usual = make(try log(), ["glutes"])
        #expect(short.minutes < usual.minutes && short.items == usual.items)
    }

    @Test func theNameIsNew() throws {
        #expect(make(try log(), ["arms", "glutes", "chest"], 60).name == "Glutes, chest and arms")
        let one = #"[{"id":"6F9619FF-8B86-4011-B42D-00CF4FC964B1","name":"glutes","items":[],"created_at":"2026-12-01T10:00:00Z","updated_at":"2026-12-01T10:00:00Z"}]"#
        #expect(make(try log(routines: one), ["glutes"]).name == "Glutes 2")
    }

    @Test func looksNewUntilSomeLiftingDays() throws {
        let days = (1...8).map { ("2026-12-0\($0)", "Hip thrust", [set(80, 8)]) }
        let (none, seven, eight) = (try log(), try log(Array(days.dropLast())), try log(days))
        #expect(RoutineMaker.looksNew(none) && RoutineMaker.looksNew(seven) && !RoutineMaker.looksNew(eight))
    }

    @Test func becomesADraftToChange() throws {
        let log = try log(), draft = RoutineDraft(make(log, ["glutes"]))
        #expect(draft.routineId == nil && draft.name == "Glutes" && draft.isDirty) // nothing is saved yet
        #expect(try draft.body(in: log).items.map(\.sets) == [3, 3, 2, 2].enumerated().map { [PlannedSets(sets: $1, reps: $0 == 3 ? 12 : 10, weightKg: nil, isWarmup: false)] })
    }

    /// Someone who did 120 kg × 3 must not be offered 120 kg for 10 reps.
    @Test(arguments: [(3, 10, ""), (7, 10, ""), (8, 10, "120"), (12, 10, "120"), (5, 5, "120"), (3, 5, "120"), (1, 5, "")])
    func aWeightOnlyFollowsAboutAsManyReps(done: Int, planned: Int, weight: String) throws {
        let squat = try log().exercises.first { $0.name == "Back squat" }!
        let last = [LiftSet(weightKg: 60, reps: 5, rpe: nil, side: nil, isWarmup: true), LiftSet(weightKg: 120, reps: done, rpe: nil, side: nil, isWarmup: false)]
        let sets = [PlannedSets(sets: 1, reps: 10, weightKg: nil, isWarmup: true), PlannedSets(sets: 2, reps: planned, weightKg: nil, isWarmup: false)].sets(for: squat, lastTime: last)
        #expect(sets.map(\.weight) == ["60", weight, weight]) // a warm-up follows as before
        #expect([PlannedSets(sets: 1, reps: planned, weightKg: 80, isWarmup: false)].sets(for: squat, lastTime: last).map(\.weight) == ["80"])
    }

    // MARK: Other exercises (klift ADR 0050)

    func choices(_ log: Log, _ key: String, _ minutes: Int = 45, _ setup: RoutineMaker.Setup = .gym, isNew: Bool = false, noBarbell: Bool = false, oneSided: Bool = false) -> [RoutineMaker] {
        RoutineMaker.choices(.init([key], minutes: minutes, setup: setup, isNew: isNew, noBarbell: noBarbell, oneSided: oneSided), log: log, now: noon)
    }
    func ids(_ made: RoutineMaker) -> Set<Int> { Set(made.items.map(\.id)) }

    @Test(arguments: RoutineMaker.Setup.allCases, ways)
    func everyChoiceKeepsTheLimits(setup: RoutineMaker.Setup, way: (isNew: Bool, noBarbell: Bool, oneSided: Bool)) throws {
        let log = try log(), byKey = Dictionary(uniqueKeysWithValues: log.routineGroups.map { ($0.key, $0) })
        for key in Self.every {
            for time in RoutineMaker.times {
                let all = choices(log, key, time, setup, isNew: way.isNew, noBarbell: way.noBarbell, oneSided: way.oneSided), what = "\(key) \(time) \(setup) \(way)"
                #expect(all.first == make(log, [key], time, setup, isNew: way.isNew, noBarbell: way.noBarbell, oneSided: way.oneSided), "\(what)")
                #expect(all.count <= 8 && Set(all.map(ids)).count == all.count, "\(what)")
                let picks = Dictionary(uniqueKeysWithValues: byKey[key]!.all.map { ($0.exerciseId, $0) })
                let first = all[0].items.reduce(0) { $0 + $1.sets }
                for made in all {
                    var sets: [String: Double] = [:]
                    for item in made.items {
                        for muscle in item.exercise.primaryMuscles { sets[muscle, default: 0] += Double(item.sets) }
                        for muscle in item.exercise.secondaryMuscles { sets[muscle, default: 0] += Double(item.sets) / 2 }
                        let pick = try #require(picks[item.id])
                        #expect(setup.has.contains(pick.setup) && (pick.simple || !way.isNew) && !(way.noBarbell && item.exercise.isBarbell), "\(what) \(item.exercise.name)")
                        #expect(!way.oneSided || !made.notOneSided.isEmpty || item.exercise.unilateral, "\(what) \(item.exercise.name)")
                    }
                    #expect(sets.values.allSatisfy { $0 <= 11 } && made.minutes <= time + 2 && made.items.reduce(0) { $0 + $1.sets } >= first - 2, "\(what)")
                    #expect(made.tooFew == all[0].tooFew && made.name == all[0].name, "\(what)")
                }
            }
        }
    }

    @Test func theChoicesDifferAndAreTheSameEveryTime() throws {
        let log = try log()
        for key in ["glutes", "legs", "chest", "back", "shoulders", "arms"] {
            let all = choices(log, key)
            #expect(all.count == 8 && all == choices(log, key), "\(key)")
            // the next one has at least two others; and all together there is much more than in one
            for (one, next) in zip(all, all.dropFirst()) { #expect(ids(next).subtracting(ids(one)).count >= 2, "\(key): \(lines(one)) \(lines(next))") }
            #expect(all.reduce(into: Set<Int>()) { $0.formUnion(ids($1)) }.count >= 2 * all[0].items.count - 1, "\(key)")
        }
        #expect(choices(log, "arms", 45, .none).count == 1) // nothing else to choose
        #expect(choices(log, "core").count >= 3 && choices(log, "core").allSatisfy { $0.items.count >= 3 })
        #expect(choices(log, "core", isNew: true).allSatisfy { !lines($0).contains { $0.hasPrefix("Hanging") } })
    }

    /// In a gym no choice opens with a bodyweight exercise, and each opens with a heavier kind.
    @Test func everyChoiceOpensWithAMainExercise() throws {
        let log = try log()
        for key in ["glutes", "legs", "chest", "back", "shoulders", "arms"] {
            let picks = Dictionary(uniqueKeysWithValues: log.routineGroups.first { $0.key == key }!.all.map { ($0.exerciseId, $0) })
            let heavy = Set(picks.values.filter { $0.reps <= 10 }.map(\.pattern))
            for made in choices(log, key) {
                let pick = picks[made.items[0].id]!
                #expect(pick.setup != "none" && heavy.contains(pick.pattern), "\(key): \(lines(made))")
            }
        }
    }

    @Test func aSavedOneGoesLast() throws {
        let first = make(try log(), ["glutes"]), second = choices(try log(), "glutes")[1]
        let items = first.items.map { #"{"exercise_id":\#($0.id),"wod_id":null,"sets":[]}"# }.joined(separator: ",")
        let saved = #"[{"id":"6F9619FF-8B86-4011-B42D-00CF4FC964B1","name":"Monday","items":[\#(items)],"created_at":"2026-12-01T10:00:00Z","updated_at":"2026-12-01T10:00:00Z"}]"#
        let again = choices(try log(routines: saved), "glutes")
        #expect(ids(again[0]) == ids(second) && ids(again.last!) == ids(first)) // under any name
    }

    @Test func aSessionCanBecomeARoutineOnce() throws {
        let id = UUID(uuidString: monday)!, lifts = [("2026-12-21", "Hip thrust", [set(80, 8)]), ("2026-12-21", "Step-up", [set(20, 10)])]
        let log = try log(lifts), both = log.entries.map { #"{"exercise_id":\#($0.exercise.id),"wod_id":null,"sets":[]}"# }
        func routine(_ items: [String]) -> String { #"[{"id":"6F9619FF-8B86-4011-B42D-00CF4FC964B1","name":"Monday","items":[\#(items.joined(separator: ","))],"created_at":"2026-12-01T10:00:00Z","updated_at":"2026-12-01T10:00:00Z"}]"# }
        #expect(log.canBecomeRoutine(id) && !log.canBecomeRoutine(UUID())) // nothing in it: nothing to save
        #expect(try !self.log(lifts, routines: routine(both.reversed())).canBecomeRoutine(id)) // the same ones in another order
        #expect(try self.log(lifts, routines: routine([both[0]])).canBecomeRoutine(id))
    }

    @Test func pastSessionsThatAreNoRoutineYet() throws {
        let again = entry(2, in: today, on: "2026-12-25", squat, [set(105, 5)]), later = noon.addingTimeInterval(86_400 * 3)
        #expect(try KliftKitTests.log([mondaySquat, again]).sessionsForRoutines(now: noon).map(\.performedOn) == ["2026-12-21"]) // the other one is still open
        #expect(try KliftKitTests.log([mondaySquat, again]).sessionsForRoutines(now: later).map(\.performedOn) == ["2026-12-25"]) // the same exercises: only the newest
        #expect(try KliftKitTests.log([mondaySquat]).sessionsForRoutines(now: later).map(\.performedOn) == ["2026-12-21"]) // nothing in the other one
        let saved = #""routines":[{"id":"6F9619FF-8B86-4011-B42D-00CF4FC964B1","name":"Squats","items":[{"exercise_id":1,"wod_id":null,"sets":[]}],"created_at":"2026-12-01T10:00:00Z","updated_at":"2026-12-01T10:00:00Z"}]"#
        let log = try API.decoder.decode(Log.self, from: Data(logJSON().replacingOccurrences(of: #""routines":[]"#, with: saved).utf8))
        #expect(log.sessionsForRoutines(now: later).isEmpty)
    }

    @Test func whatNeedsAWeight() throws {
        let needs = try log().exercises.filter(\.hasWeight).map(\.name)
        #expect(["DB bench press", "Leg press", "Triceps pushdown", "Goblet squat"].allSatisfy(needs.contains) && !needs.contains("Push-up") && !needs.contains("Back extension"))
    }

    @Test func anOlderCopyOrServerHasNoGroups() throws {
        #expect(try KliftKitTests.log().routineGroups.isEmpty)
    }
}
