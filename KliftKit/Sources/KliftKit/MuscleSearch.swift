import Foundation

/// A muscle, or a part of the body, to find exercises by. The same words and order as `web/find.js` in klift.
public struct MuscleChoice: Hashable, Identifiable, Sendable {
    public let name: String
    public let muscles: [Muscle]
    /// Other words people type. Only whole: "but" is on the way to "butterfly".
    private let words: [String]
    public var id: String { name }

    private init(_ name: String, _ muscles: [Muscle], _ words: [String] = []) { (self.name, self.muscles, self.words) = (name, muscles, words) }

    private static let other: [String: [String]] = [
        "Legs": ["leg", "thighs"], "Shoulders": ["delts", "delt"], "Core": ["stomach", "six pack"], "Chest": ["pecs", "pec"], "Glutes": ["butt", "bum"],
        "Quads": ["quadriceps"], "Hamstrings": ["hams"], "Calves": ["calf"],
    ]
    /// Parts of the body, as in "Your week".
    public static let parts = MuscleGroup.allCases.map { Self($0.name, $0.muscles, other[$0.name] ?? []) }
    /// The chest is already a part.
    public static let single = Muscle.allCases.filter { $0 != .chest }.map { Self($0.name, [$0], other[$0.name] ?? []) }

    /// What someone means by "hams", "biceps" or "upper back". Nil for anything else, and for less than three letters.
    public static func meant(by text: String) -> MuscleChoice? {
        let text = Log.normal(text)
        guard text.count >= 3 else { return nil }
        return (parts + single).first { Log.normal($0.name).hasPrefix(text) || $0.words.contains(text) }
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
        let names = Set(named.map(\.id)), keys = Set(choice.muscles.map(\.rawValue)), hasText = !Self.normal(text).isEmpty
        let uses = Dictionary(entries.map { ($0.exercise.id, 1) }, uniquingKeysWith: +)
        func matching(_ list: KeyPath<Exercise, [String]>) -> [Exercise] {
            exercises.filter { !keys.isDisjoint(with: $0[keyPath: list]) && (chosen == nil ? !names.contains($0.id) : !hasText || names.contains($0.id)) }.sorted {
                // First what works little else: a hip thrust before a snatch. Then what you do most
                func rank(_ e: Exercise) -> (Int, Int, String) { (e.primaryMuscles.filter { !keys.contains($0) }.count, -(uses[e.id] ?? 0), e.name) }
                return rank($0) < rank($1)
            }
        }
        let main = matching(\.primaryMuscles), ids = Set(main.map(\.id))
        return Found(named: chosen == nil ? named : [], choice: choice, main: main, also: matching(\.secondaryMuscles).filter { !ids.contains($0.id) })
    }
}
