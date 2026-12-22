import Foundation

/// An exercise of your own. A muscle is primary or secondary, not both, and there are at most 6 of each.
public struct NewExercise: Encodable, Equatable, Sendable {
    public static let equipment = ["barbell", "dumbbell", "kettlebell", "bodyweight", "machine", "cable", "medicine_ball", "other"]

    public var name: String
    public var equipment = "barbell"
    public var unilateral = false
    public private(set) var primaryMuscles: [String] = []
    public private(set) var secondaryMuscles: [String] = []

    public init(name: String) { self.name = name.trimmed }

    /// To change the muscles of one you made.
    public init(_ exercise: Exercise) {
        (name, equipment, unilateral) = (exercise.name, exercise.equipment, exercise.unilateral)
        (primaryMuscles, secondaryMuscles) = (exercise.primaryMuscles, exercise.secondaryMuscles)
    }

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
