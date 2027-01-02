import Foundation

/// What a class WOD works, from its movements and reps (klift ADR 0059). Apple's model on the iPhone only reads them
/// (`Klift/WodReader.swift`); the rules here decide the muscles.

/// One movement as the model read it.
public struct WodMove: Codable, Equatable, Sendable {
    public enum Unit: String, Codable, CaseIterable, Sendable { case reps, metres, calories, seconds }

    public let name: String
    /// One number for each set of a scheme: 21-15-9 is [21, 15, 9]. Empty when it isn't written.
    public let reps: [Int]
    /// How often that is repeated. 1 when once, or when nobody knows, as in an AMRAP.
    public let rounds: Int
    public let unit: Unit

    /// A model can answer anything: the numbers are kept within what a workout can have.
    public init(name: String, reps: [Int] = [], rounds: Int = 1, unit: Unit = .reps) {
        (self.name, self.unit) = (name, unit)
        self.reps = reps.prefix(100).map { min(100_000, max(0, $0)) }
        self.rounds = min(100, max(1, rounds))
    }

    public var total: Int? {
        let sum = reps.reduce(0, +) * rounds
        return sum > 0 ? sum : nil
    }
}

/// What was read in the text of a class WOD.
public struct WodReading: Codable, Equatable, Sendable {
    public struct KnownMove: Codable, Equatable, Sendable {
        /// As the catalogue calls it.
        public let name: String
        public internal(set) var total: Int?
        public let unit: WodMove.Unit

        /// "Thruster 45", "Run 1200 m", "Row 60 cal", "Plank 60 s", or only the name.
        public var label: String {
            let name = shownExerciseName(self.name)
            guard let total else { return name }
            return "\(name) \(total)" + (unit == .reps ? "" : unit == .metres ? " m" : unit == .calories ? " cal" : " s")
        }
    }

    /// The trimmed text that was read.
    public let text: String
    public let moves: [KnownMove]
    /// Names no movement is known by. They count for nothing.
    public let unknown: [String]
    public let muscles: WorkedMuscles

    private static let short = [
        "c2b": "chest-to-bar pull-ups", "ctb": "chest-to-bar pull-ups", "t2b": "toes-to-bar", "ttb": "toes-to-bar", "k2e": "knees-to-elbows",
        "hspu": "handstand push-ups", "hrpu": "hand-release push-ups", "bjo": "burpee box jump-overs", "bbjo": "burpee box jump-overs",
        "s2oh": "shoulder to overhead", "stoh": "shoulder to overhead", "g2oh": "ground to overhead", "gtoh": "ground to overhead",
        "hpc": "hang power cleans", "hps": "hang power snatches", "sdhp": "sumo deadlift high pulls", "ohs": "overhead squats", "dl": "deadlifts",
        "du": "double-unders", "dus": "double-unders", "dubs": "double-unders", "kb": "kettlebell", "kbs": "kettlebell swings", "db": "dumbbell",
        "cal": "calorie", "cals": "calories", "rds": "rounds",
    ]

    /// The text as the model gets it: no weights or box heights, which it takes for reps, distances in metres ("1k" it takes for 1),
    /// "4x6" as "6-6-6-6" and the short words in full, at which it guesses wrong.
    public static func spelledOut(_ text: String) -> String {
        var out = inMetres(text)
        // not "2 x 22.5 kg", which is two dumbbells
        for match in out.matches(of: /\b([2-9]|10) ?[x×] ?([1-9]|[12][0-9]|30)\b(?![.,]\d| ?(?:kg|lb|m\b))/).reversed() {
            out.replaceSubrange(match.range, with: Array(repeating: String(match.2), count: Int(match.1) ?? 1).joined(separator: "-"))
        }
        return withoutWeights(out).replacing(/\b[A-Za-z][A-Za-z0-9]+\b/) { short[$0.output.lowercased()] ?? String($0.output) }
    }

    /// "1k", "5 km" and "1 mile (1.6 km)" as "1000 m", "5000 m" and "1600 m". A mile counts as 1600 m.
    private static func inMetres(_ text: String) -> String {
        func metres(_ number: Substring, _ each: Double) -> String {
            "\(Int(((Double(number.replacing(",", with: ".")) ?? 0) * each).rounded())) m"
        }
        // "500/400 m" and "15/12 cal" are for men and women, and no weights: the first one counts
        return text.replacing(/(?i)\b(\d+) ?\/ ?\d+(?=[ -]?(?:cals?|calories?|m|met(?:er|re)s?|km|k|miles?|reps?|secs?|seconds?|min)\b)/) { String($0.1) }
            .replacing(/(?i)\b(\d{1,3}(?:[.,]\d{1,2})?)[ -]?miles?\b(?: ?\( ?[\d.,]+ ?km ?\))?/) { metres($0.1, 1600) }
            .replacing(/(?i)\b(\d{1,3}(?:[.,]\d{1,2})?) ?(?:km|k)\b/) { metres($0.1, 1000) }
    }

    private static func withoutWeights(_ text: String) -> String {
        text
            // "43 kg (95 lb)", "2 x 22.5 kg", "43/30kg", "@ 100 kg", "61 cm"
            .replacing(/(?i)(?:(?:@|\bat\b) ?)?(?:\b2 ?[x×] ?|\b)\d+(?:[.,]\d+)?(?:(?: ?\/ ?|[-–])\d+(?:[.,]\d+)?)? ?(?:kgs?|kilos?|lbs?|poods?|cm|inch(?:es)?)\b(?: ?\/ ?\d+(?:[.,]\d+)? ?(?:kgs?|lbs?|cm)\b)*/, with: "")
            // the box in inches, next to the centimetres
            .replacing(/(?i)\( ?\d+(?: ?\/ ?\d+)? ?(?:in|ft) ?\)|\b\d+in\b/, with: "")
            // "@80%"
            .replacing(/(?:@ ?)?\b\d+(?:[.,]\d+)?(?:[-–]\d+)? ?%/, with: "")
            // "2x22.5" and "22.5s" are dumbbells
            .replacing(/(?:\b2 ?[x×] ?)\d+[.,]\d+s?\b(?! ?m\b)|\b\d+[.,]5s\b/, with: "")
            // "100/70" is the weight for men and for women. Not "21/15/9", which are reps, nor "1/2" or "10/10".
            .replacing(/(?:(?:@|\bat\b) ?)?\b\d+(?:[.,]\d+)?(?: ?\/ ?\d+(?:[.,]\d+)?)+s?\b/) { match in
                let numbers = match.output.split(separator: "/").compactMap { Double($0.filter { $0.isNumber || $0 == "." || $0 == "," }.replacing(",", with: ".")) }
                return numbers.count == 2 && numbers[0] > numbers[1] ? "" : String(match.output)
            }
            // what is left of them
            .replacing(/@(?![ \t]*\d)/, with: "")
            .replacing(/\([ \t,;\/]*\)/, with: "")
            .replacing(/[ \t]{2,}/, with: " ")
            .replacing(/[ \t]+(?=[,;:)])/, with: "")
            .replacing(/([,;])(?:[ \t]*[,;])+/) { String($0.1) }
            .replacing(/[,;](?=:)/, with: "")
            .replacing(/(?m)^[ \t]+|[ \t]*[,;\-–][ \t]*$|[ \t]+$/, with: "")
    }
}

extension WorkedMuscles {
    /// The rule of `muscles_of` in `app/wod_muscles.py` of klift, with a weight for each movement: it gives that to the muscles that
    /// drive it and half to those that help. Primary: drives a movement, and has a quarter of the whole. Secondary: an eighth.
    /// Most worked first, and at most 6 of each, which is all the server takes.
    static func of(_ moves: [(muscles: WorkedMuscles, weight: Double)]) -> WorkedMuscles {
        var points: [String: Double] = [:], order: [String] = [], drives: Set<String> = []
        for move in moves {
            drives.formUnion(move.muscles.primaryMuscles)
            for (keys, share) in [(move.muscles.primaryMuscles, 1.0), (move.muscles.secondaryMuscles, 0.5)] {
                for key in keys {
                    if points[key] == nil { order.append(key) }
                    points[key, default: 0] += share * move.weight
                }
            }
        }
        let whole = moves.reduce(0) { $0 + $1.weight } - 1e-9 // thirds don't add up exactly
        let ranked = order.enumerated().sorted { (points[$1.element]!, $0.offset) < (points[$0.element]!, $1.offset) }.map(\.element)
        let first = ranked.filter { drives.contains($0) && points[$0]! >= whole / 4 }
        let second = first.dropFirst(6) + ranked.filter { !first.contains($0) && points[$0]! >= whole / 8 }
        return WorkedMuscles(primary: Array(first.prefix(6)), secondary: Array(second.prefix(6)))
    }
}

/// The movements and words of a class WOD that the catalogue doesn't say.
enum WodWords {
    private static func m(_ primary: String, _ secondary: String) -> WorkedMuscles {
        WorkedMuscles(primary: primary.split(separator: " ").map(String.init), secondary: secondary.split(separator: " ").map(String.init))
    }

    /// Movements that are no exercise in the catalogue. The first six are those of `app/wod_muscles.py` in klift.
    static let own: [String: WorkedMuscles] = [
        "Run": m("quads calves", "glutes hamstrings"),
        "Row": m("quads glutes lats", "hamstrings lower_back upper_back biceps forearms"),
        "Overhead walk": m("front_delts triceps traps", "side_delts upper_back abs obliques"),
        "Burpee pull-up": m("chest quads lats", "triceps glutes front_delts upper_back biceps abs forearms"),
        "Jumping jack": m("calves", "side_delts quads"),
        "Handstand": m("front_delts triceps", "side_delts traps abs"),
        "Bike": m("quads", "glutes hamstrings calves"),
        "Ski erg": m("lats triceps abs", "upper_back glutes hamstrings"),
        "Burpee box jump-over": m("chest quads glutes", "triceps front_delts calves abs"),
        "Swim": m("lats", "upper_back triceps front_delts abs"),
        "Sled push": m("quads glutes calves", "hamstrings abs triceps"),
        "Sled pull": m("hamstrings glutes upper_back", "lats biceps forearms quads"),
        "Mountain climber": m("abs", "quads front_delts"),
    ]

    /// Words of a class, and what they mean there. They go before the catalogue: "pull-ups" in a WOD are kipping ones and "squats" air squats.
    static let table: [String: [String]] = [
        "Kipping pull-up": ["pull-up", "kipping pullup", "pullup"],
        "Pull-up": ["strict pull-up", "strict pullup", "L pull-up"],
        "Chest-to-bar pull-up": ["chest to bar", "c2b", "ctb", "c2b pull-up", "ctb pull-up", "c2b pullup"],
        "Kettlebell swing (American)": ["swing", "kettlebell swing", "kbs"],
        "Kettlebell swing (Russian)": ["russian swing", "russian kettlebell swing", "russian kbs"],
        "Ring muscle-up": ["muscle-up"],
        "Handstand push-up": ["hspu", "handstand pushup", "ring handstand push-up"],
        "Push-up": ["pushup", "hand-release push-up", "ring push-up", "HRPU"],
        "Toes-to-bar": ["t2b", "ttb", "toes to bar"],
        "Knees-to-elbows": ["k2e"],
        "Double-under": ["du", "dub", "double under", "single under", "skipping", "jump rope", "rope skip"],
        "Sumo deadlift high pull": ["sdhp"],
        "Overhead squat": ["ohs"],
        "Burpee box jump-over": ["bjo", "burpee box jump-over", "burpee box jump over", "BBJO"],
        "Burpee": ["burpee"],
        "Bar-facing burpee": ["burpee over bar", "burpee over the bar", "bar facing burpee", "lateral burpee over bar"],
        "Burpee pull-up": ["burpee pull-up"],
        "Clean": ["squat clean", "dumbbell clean", "sandbag clean", "ball clean", "medicine ball clean", "med ball clean"],
        "Air squat": ["squat", "bodyweight squat"],
        "Back squat": ["bs"],
        "Front squat": ["fs"],
        "Deadlift": ["dl", "DLs"],
        "Pistol squat": ["pistol"],
        "Clean & jerk": ["c&j", "ground to overhead", "g2oh", "gtoh"],
        "Push jerk": ["jerk", "shoulder to overhead", "s2oh", "stoh"],
        "Strict press": ["press", "shoulder press", "strict press"],
        "DB shoulder press": ["dumbbell press", "dumbbell shoulder press", "dumbbell strict press"],
        "DB thruster": ["dumbbell thruster"],
        "DB snatch": ["dumbbell snatch"],
        "Single-arm DB row": ["dumbbell row", "kettlebell row", "gorilla row", "renegade row"],
        "GHD sit-up": ["ghd", "ghd sit-up", "ghd situp"],
        "Sit-up": ["situp", "abmat"],
        "Back extension": ["back extension", "hip extension"],
        "Farmer carry": ["farmers carry", "farmer walk"],
        "Wall walk": ["wall climb"],
        "Wall ball": ["wb", "wall ball"],
        "Walking lunge": ["lunge", "walking lunge"],
        "Overhead walking lunge": ["overhead lunge"],
        "Devil press": ["man maker", "devils press"],
        "Run": ["run", "running", "sprint", "jog"],
        "Row": ["row", "rower", "rowing", "cal row", "calorie row", "row calories", "row erg", "erg row"],
        "Overhead walk": ["overhead walk"],
        "Jumping jack": ["jumping jack"],
        "Handstand": ["handstand", "handstand walk", "handstand hold"],
        "Bike": ["bike", "biking", "cycling", "bike erg", "assault bike", "echo bike", "air bike"],
        "Ski erg": ["ski", "ski erg", "skierg"],
        "Swim": ["swim", "swimming"],
        "Sled push": ["sled push"],
        "Sled pull": ["sled pull", "sled drag"],
        "Mountain climber": ["mountain climber"],
    ]

    /// What a class in Spain writes. The model passes many of these on as they are.
    static let spanish: [String: [String]] = [
        "Run": ["carrera", "correr"],
        "Row": ["remo"],
        "Air squat": ["sentadilla"],
        "Push-up": ["flexion"],
        "Kipping pull-up": ["dominada"],
        "Deadlift": ["peso muerto"],
        "Walking lunge": ["zancada"],
        "Sit-up": ["abdominal"],
        "Box jump": ["salto al cajon"],
        "Double-under": ["saltos dobles", "salto doble de comba", "comba"],
    ]

    /// Words that only mean that when they are the whole name: an upright row is no rowing, and a Z press no strict press.
    static let onlyAlone: Set<String> = ["row", "press", "remo"]

    private static let same = ["db": "dumbbell", "kb": "kettlebell", "oh": "overhead"]
    private static let filler: Set<String> = ["the", "a", "an", "alternating", "alt", "unbroken", "total", "rep", "max"]

    /// The words of a name, to compare one by one: no plural, and "db" is "dumbbell".
    static func words(_ name: String) -> [String] {
        Log.normal(name.folding(options: .diacriticInsensitive, locale: nil)).split(separator: " ").map { singular(String($0)) }.map { same[$0] ?? $0 }.filter { !filler.contains($0) }
    }

    /// Short words such as "kbs" and "ohs" are names, not plurals.
    private static func singular(_ word: String) -> String {
        if word == "ups" || word == "dus" { return String(word.dropLast()) }
        guard word.count > 3, word.hasSuffix("s"), !word.hasSuffix("ss") else { return word }
        return String(word.dropLast(["ches", "shes", "sses", "xes"].contains { word.hasSuffix($0) } ? 2 : 1))
    }

    static let byWords: [[String]: String] = Dictionary([table, spanish].flatMap { $0.flatMap { name, said in said.map { (words($0), name) } } }) { first, _ in first }

    /// A normal set of a movement in this unit: what weighs one movement against another. Nil: the unit makes no sense for it.
    static func normalSet(of name: String, unit: WodMove.Unit, isBarbell: Bool) -> Double? {
        let cardio = ["Run": 400.0, "Row": 500, "Ski erg": 500, "Bike": 1000, "Swim": 100]
        let lower = name.lowercased()
        switch unit {
        case .seconds: return 60
        case .calories: return cardio[name] == nil ? nil : 15
        case .metres:
            if let metres = cardio[name] { return metres }
            return ["lunge", "carry", "sled", "handstand", "walk", "burpee"].contains { lower.contains($0) } && name != "Handstand push-up" ? 20 : nil
        case .reps:
            if cardio[name] != nil { return nil }
            if ["Rope climb", "Wall walk", "Turkish get-up"].contains(name) { return 2 }
            if isBarbell { return name == "Thruster" ? 10 : 5 }
            if lower.contains("muscle-up") { return 3 }
            if name != "Burpee pull-up", lower.contains("pull-up") || lower.contains("chin-up") || lower.contains("handstand push-up") || name == "Ring dip" { return 5 }
            if lower.contains("sit-up") || ["Air squat", "Jumping jack", "Mountain climber"].contains(name) { return 15 }
            return name == "Double-under" ? 50 : 10
        }
    }
}

extension Log {
    /// The movements the catalogue, your own exercises and the words of a class know, and what they work together.
    public func reading(of moves: [WodMove], in text: String) -> WodReading {
        let usable = exercises.filter { !$0.muscles.isEmpty }
        var own: [[String]: Exercise] = [:], built: [[String]: Exercise] = [:]
        // a name goes before an alias of another exercise
        for names in [usable.map { ($0, [$0.name]) }, usable.map { ($0, $0.aliases) }] {
            for (exercise, list) in names {
                for words in list.map(WodWords.words) where !words.isEmpty {
                    if exercise.custom { own[words] = own[words] ?? exercise } else { built[words] = built[words] ?? exercise }
                }
            }
        }
        let named = Dictionary(usable.map { ($0.name, $0) }) { first, _ in first }
        func movement(_ name: String) -> (name: String, muscles: WorkedMuscles, isBarbell: Bool)? {
            if let muscles = WodWords.own[name] { return (name, muscles, false) }
            return named[name].map { ($0.name, $0.muscles, $0.isBarbell) }
        }
        func exact(_ words: [String]) -> (name: String, muscles: WorkedMuscles, isBarbell: Bool)? {
            if let exercise = own[words] { return (exercise.name, exercise.muscles, exercise.isBarbell) }
            if let name = WodWords.byWords[words] { return movement(name) }
            return built[words].map { ($0.name, $0.muscles, $0.isBarbell) }
        }
        let known = Set(own.keys).union(built.keys).union(WodWords.byWords.keys).filter { !($0.count == 1 && WodWords.onlyAlone.contains($0[0])) }
        func find(_ name: String) -> (name: String, muscles: WorkedMuscles, isBarbell: Bool)? {
            let given = WodWords.words(name)
            if given.isEmpty { return nil }
            if let found = exact(given) { return found }
            // The longest known name whose words are all in this one, in that order. Of two as long, the one whose words are together:
            // a "dumbbell push press" is a push press, not a dumbbell press.
            let inside = known.compactMap { words -> (words: [String], together: Int)? in
                var at: [Int] = []
                for word in words {
                    guard let i = given.indices.dropFirst(at.last.map { $0 + 1 } ?? 0).first(where: { given[$0] == word }) else { return nil }
                    at.append(i)
                }
                return (words, at.last! - at[0] == words.count - 1 ? 1 : 0)
            }
            let best = inside.max {
                ($0.words.count, $0.together, $0.words.joined().count, $1.words.joined(separator: " ")) < ($1.words.count, $1.together, $1.words.joined().count, $0.words.joined(separator: " "))
            }
            return best.flatMap { exact($0.words) }
        }

        // "21-15-9" on a line of its own counts for every movement under it, down to the next such line
        var scheme: [Int]?, current: [Int]?
        var under: [(words: [String], scheme: [Int])] = [], numbered: [(words: [String], numbers: [Int])] = []
        for line in text.split(whereSeparator: \.isNewline) {
            if let match = line.wholeMatch(of: /\s*(\d{1,3}(?:(?: ?- ?| )\d{1,3}){1,11})(?: reps)?(?: for time)?:?\s*/) {
                current = match.1.split { !$0.isNumber }.compactMap { Int($0) }
                scheme = scheme ?? current
                continue
            }
            let said = WodReading.spelledOut(String(line))
            if said.contains(where: \.isNumber) {
                numbered.append((WodWords.words(said), said.split { !$0.isNumber }.compactMap { Int($0) }))
            } else if let current {
                under.append((WodWords.words(said), current))
            }
        }
        let written = WodWords.words(WodReading.spelledOut(text))

        var found: [(move: WodReading.KnownMove, muscles: WorkedMuscles, isBarbell: Bool)] = [], unknown: [String] = []
        var schemed: Set<String> = []
        for var move in moves {
            if move.reps.isEmpty {
                // A model can make one up. With no number and no word of it in the text, it did.
                if !written.isEmpty, !WodWords.words(move.name).contains(where: { word in written.contains { $0.hasPrefix(word) } }) { continue }
                if let scheme, move.unit == .reps { move = WodMove(name: move.name, reps: scheme, rounds: move.rounds) }
            }
            guard let movement = find(move.name) else {
                let name = move.name.trimmed
                if !name.isEmpty, !unknown.contains(name) { unknown.append(name) }
                continue
            }
            // The model splits a scheme between its movements, so the text says the reps of one written under it without a number.
            let name = WodWords.words(move.name)
            let hasOwn = !move.reps.isEmpty && numbered.contains { line in name.allSatisfy(line.words.contains) && move.reps.allSatisfy(line.numbers.contains) }
            if move.unit == .reps, !hasOwn {
                // "pull-ups" is its own line before it is a part of "chest-to-bar pull-ups"
                let same = under.filter { $0.words == name }
                let lines = same.isEmpty ? under.filter { line in name.allSatisfy(line.words.contains) } : same
                if !lines.isEmpty {
                    if !schemed.insert(movement.name).inserted { continue } // listed once for each part of the scheme
                    move = WodMove(name: move.name, reps: lines.flatMap(\.scheme), rounds: move.rounds)
                }
            }
            if let i = found.firstIndex(where: { $0.move.name == movement.name }) {
                let before = found[i].move
                found[i].move.total = before.unit == move.unit ? before.total.flatMap { total in move.total.map { total + $0 } } : nil
            } else {
                found.append((.init(name: movement.name, total: move.total, unit: move.unit), movement.muscles, movement.isBarbell))
            }
        }
        // How many normal sets each one is. Kept near the average, so many light reps don't win and nothing disappears.
        let sets = found.map { item in
            item.move.total.flatMap { total in WodWords.normalSet(of: item.move.name, unit: item.move.unit, isBarbell: item.isBarbell).map { Double(total) / $0 } }
        }
        let counted = sets.compactMap(\.self), average = counted.reduce(0, +) / Double(max(1, counted.count))
        let weights = counted.count == found.count ? counted.map { min(2 * average, max(average / 2, $0)) } : found.map { _ in 1 }
        return WodReading(text: text.trimmed, moves: found.map(\.move), unknown: unknown,
                          muscles: .of(zip(found, weights).map { ($0.muscles, $1) }))
    }
}
