import KliftKit
import SwiftUI

/// The loaded bar, drawn as on the web. Tapping a plate takes that pair off.
struct BarView: View {
    let plates: [Double]
    var onTake: ((Double) -> Void)?

    var body: some View {
        HStack(spacing: 2) {
            sleeve
            side(plates.reversed())
            collar
            RoundedRectangle(cornerRadius: 2).fill(steel).frame(minWidth: 24, maxWidth: 200, minHeight: 8, maxHeight: 8)
            collar
            side(plates)
            sleeve
        }
        .frame(height: 76)
        .frame(maxWidth: .infinity)
        .clipped()
        .accessibilityHidden(true)
    }

    private let steel = LinearGradient(colors: [Color(white: 0.89), Color(white: 0.57)], startPoint: .top, endPoint: .bottom)
    private var sleeve: some View { RoundedRectangle(cornerRadius: 3).fill(steel).frame(width: 22, height: 14) }
    private var collar: some View { RoundedRectangle(cornerRadius: 2).fill(Color(white: 0.75)).frame(width: 8, height: 24) }

    private func side(_ plates: [Double]) -> some View {
        ForEach(Array(plates.enumerated()), id: \.offset) { _, plate in
            RoundedRectangle(cornerRadius: 4)
                .fill(Color.plate(plate))
                .strokeBorder(.black.opacity(0.4))
                .frame(width: Self.size(plate).width * scale, height: 76 * Self.size(plate).height)
                .onTapGesture { onTake?(plate) }
        }
    }

    /// Very heavy bars get thinner plates instead of running off the screen.
    private var scale: Double { min(1, 100 / max(1, plates.reduce(0) { $0 + Self.size($1).width })) }

    static func size(_ plate: Double) -> (width: Double, height: Double) {
        switch plate {
        case 25: (26, 1)
        case 20: (22, 1)
        case 15: (18, 1)
        case 10: (15, 1)
        case 5: (12, 0.62)
        case 2.5: (9, 0.48)
        case 2: (8, 0.44)
        case 1.5: (8, 0.4)
        case 1.25: (7, 0.38)
        case 1: (7, 0.35)
        default: (6, 0.3)
        }
    }
}

/// One side of the bar in miniature, to read a weight at a glance.
struct PlateStack: View {
    @AppStorage("bar") private var bar = 20.0
    let exercise: Exercise
    let weight: Double

    var body: some View {
        if exercise.isBarbell, let load = PlateLoad(total: weight, bar: bar), !load.plates.isEmpty {
            HStack(spacing: 1) {
                ForEach(Array(load.plates.enumerated()), id: \.offset) { _, plate in
                    RoundedRectangle(cornerRadius: 1).fill(Color.plate(plate)).strokeBorder(.black.opacity(0.35), lineWidth: 0.5)
                        .frame(width: 4, height: max(6, 20 * BarView.size(plate).height))
                }
            }
            .accessibilityHidden(true)
        }
    }
}
