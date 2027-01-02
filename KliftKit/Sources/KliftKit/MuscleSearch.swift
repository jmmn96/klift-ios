import Foundation

/// A muscle, or a part of the body, to find exercises by. The same words and order as `web/find.js` in klift.
public struct MuscleChoice: Hashable, Identifiable, Sendable {
    public let name: String
    public let muscles: [Muscle]
    /// Other words people type. Only whole: "but" is on the way to "butterfly".
    private let words: [String]
    private let apiName, spanishName: String
    public var id: String { apiName }

    private init(_ apiName: String, _ spanishName: String, _ muscles: [Muscle]) {
        (self.apiName, self.spanishName, self.muscles) = (apiName, spanishName, muscles)
        name = Language.current == .spanish ? spanishName : apiName
        words = (Self.other[apiName] ?? []) + (Self.spanishWords[apiName] ?? [])
    }

    private static let other: [String: [String]] = [
        "Legs": ["leg", "thighs"], "Shoulders": ["delts", "delt"], "Core": ["stomach", "six pack"], "Chest": ["pecs", "pec"], "Glutes": ["butt", "bum"],
        "Quads": ["quadriceps"], "Hamstrings": ["hams"], "Calves": ["calf"],
    ]
    /// Spanish words people type, on top of the Spanish names. Without accents: the search takes them off.
    private static let spanishWords: [String: [String]] = [
        "Hamstrings": ["isquios"], "Core": ["abdomen"], "Traps": ["trapecio"], "Calves": ["gemelo"], "Lats": ["dorsal"],
    ]

    /// Parts of the body, as in "Your week".
    public static var parts: [MuscleChoice] {
        MuscleGroup.allCases.map { Self($0.rawValue.capitalized, SpanishNames.muscleGroups[$0] ?? $0.rawValue, $0.muscles) }
    }
    /// The chest is already a part.
    public static var single: [MuscleChoice] {
        Muscle.allCases.filter { $0 != .chest }.map { Self($0.apiName, SpanishNames.muscles[$0] ?? $0.apiName, [$0]) }
    }

    /// What someone means by "hams", "biceps" or "upper back". Nil for anything else, and for less than three letters.
    public static func meant(by text: String) -> MuscleChoice? {
        let text = Log.searchKey(text)
        guard text.count >= 3 else { return nil }
        // English and Spanish, in both languages
        return (parts + single).first { Log.searchKey($0.apiName).hasPrefix(text) || Log.searchKey($0.spanishName).hasPrefix(text) || $0.words.contains(text) }
    }
}

extension Log {
    public struct Found: Sendable {
        /// By name or alias.
        public var named: [Exercise] = []
        /// The muscle in the text, or the chosen one, with what mainly works it and what also works it. None of `named` is in there again.
        public var choice: MuscleChoice?
        public var main: [Exercise] = [], also: [Exercise] = []
        public init() {}
        init(named: [Exercise], choice: MuscleChoice? = nil, main: [Exercise] = [], also: [Exercise] = []) {
            (self.named, self.choice, self.main, self.also) = (named, choice, main, also)
        }
        public var isEmpty: Bool { named.isEmpty && main.isEmpty && also.isEmpty }
    }

    /// Exercises by name, and by the muscle they work (klift #123). With a chosen muscle, the text searches the names among its exercises.
    public func find(_ text: String, muscle chosen: MuscleChoice? = nil, limit: Int = .max) -> Found {
        let named = search(text, limit: chosen == nil ? limit : .max)
        guard let choice = chosen ?? MuscleChoice.meant(by: text) else { return Found(named: named) }
        let names = Set(named.map(\.id)), keys = Set(choice.muscles.map(\.rawValue)), hasText = !Self.searchKey(text).isEmpty
        let uses = Dictionary(entries.map { ($0.exercise.id, 1) }, uniquingKeysWith: +)
        func matching(_ list: KeyPath<Exercise, [String]>) -> [Exercise] {
            exercises.filter { !keys.isDisjoint(with: $0[keyPath: list]) && (chosen == nil ? !names.contains($0.id) : !hasText || names.contains($0.id)) }.sorted {
                // First what works little else: a hip thrust before a snatch. Then what you do most
                func rank(_ e: Exercise) -> (Int, Int, String) { (e.primaryMuscles.filter { !keys.contains($0) }.count, -(uses[e.id] ?? 0), e.shownName) }
                return rank($0) < rank($1)
            }
        }
        let main = matching(\.primaryMuscles), ids = Set(main.map(\.id))
        return Found(named: chosen == nil ? named : [], choice: choice, main: main, also: matching(\.secondaryMuscles).filter { !ids.contains($0.id) })
    }
}
