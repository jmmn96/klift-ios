import Foundation

/// The muscles of an exercise or a WOD of your own. A muscle is primary or secondary, not both, and there are at most 6 of each.
public struct WorkedMuscles: Codable, Equatable, Sendable {
    public private(set) var primaryMuscles: [String]
    public private(set) var secondaryMuscles: [String]

    public init(primary: [String] = [], secondary: [String] = []) { (primaryMuscles, secondaryMuscles) = (primary, secondary) }

    public var isEmpty: Bool { primaryMuscles.isEmpty && secondaryMuscles.isEmpty }

    public func isPrimary(_ muscle: Muscle) -> Bool { primaryMuscles.contains(muscle.rawValue) }
    public func isSecondary(_ muscle: Muscle) -> Bool { secondaryMuscles.contains(muscle.rawValue) }

    /// Nothing, then primary, then secondary, then nothing again. A full list is passed over.
    public mutating func next(_ muscle: Muscle) {
        let key = muscle.rawValue
        if isPrimary(muscle) {
            primaryMuscles.removeAll { $0 == key }
            if secondaryMuscles.count < 6 { secondaryMuscles.append(key) }
        } else if isSecondary(muscle) {
            secondaryMuscles.removeAll { $0 == key }
        } else if primaryMuscles.count < 6 {
            primaryMuscles.append(key)
        } else if secondaryMuscles.count < 6 {
            secondaryMuscles.append(key)
        }
    }
}

/// An exercise of your own.
public struct NewExercise: Encodable, Equatable, Sendable {
    public static let equipment = ["barbell", "dumbbell", "kettlebell", "bodyweight", "machine", "cable", "medicine_ball", "other"]

    public var name: String
    public var equipment = "barbell"
    public var unilateral = false
    /// Counted in seconds. It can't change later (klift ADR 0052).
    public var timed = false
    public var muscles = WorkedMuscles()

    public init(name: String) { self.name = name.trimmed }

    private enum CodingKeys: CodingKey { case name, equipment, unilateral, timed }

    /// The server wants the muscles next to the name.
    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(name, forKey: .name)
        try c.encode(equipment, forKey: .equipment)
        try c.encode(unilateral, forKey: .unilateral)
        try c.encode(timed, forKey: .timed)
        try muscles.encode(to: encoder)
    }
}
