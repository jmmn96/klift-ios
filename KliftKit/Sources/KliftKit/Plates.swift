import Foundation

/// What to change for the next set: "Same weight", "1.25 kg more on each side", "2 kg less".
public func weightChange(from old: Double, to new: Double, isBarbell: Bool) -> String {
    let difference = abs(new - old) / (isBarbell ? 2 : 1)
    if difference < 0.001 { return tr("Same weight") }
    let kg = shown(difference)
    if new > old { return isBarbell ? tr("\(kg) kg more on each side") : tr("\(kg) kg more") }
    return isBarbell ? tr("\(kg) kg less on each side") : tr("\(kg) kg less")
}

public struct PlateLoad: Equatable, Sendable {
    public static let all: [Double] = [25, 20, 15, 10, 5, 2.5, 2, 1.5, 1.25, 1, 0.5]

    /// One side of the bar, heaviest first.
    public let plates: [Double]
    /// What these plates can't make up, on both sides together.
    public let left: Double

    /// Nil when the total is lighter than the bar.
    public init?(total: Double, bar: Double) {
        var side = (total - bar) / 2, plates: [Double] = []
        guard side > -1e-9 else { return nil }
        for plate in Self.all {
            while side >= plate - 1e-9 {
                plates.append(plate)
                side -= plate
            }
        }
        (self.plates, left) = (plates, (side * 200).rounded() / 100)
    }
}
