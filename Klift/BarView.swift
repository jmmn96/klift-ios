import KliftKit
import SwiftUI

/// The loaded bar, drawn as on the web. Tapping a plate takes that pair off.
struct BarView: View {
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    let plates: [Double]
    /// How many pairs are on it, while a new record loads. Nil = all.
    var loaded: Int?
    var onTake: ((Double) -> Void)?

    var body: some View {
        HStack(spacing: 2) {
            sleeve
            side(isLeft: true)
            collar
            RoundedRectangle(cornerRadius: 2).fill(steel).frame(minWidth: 24, maxWidth: 200, minHeight: 8, maxHeight: 8)
            collar
            side(isLeft: false)
            sleeve
        }
        .frame(height: 76)
        .frame(maxWidth: .infinity)
        .clipped()
        .animation(reducesMotion ? nil : .spring(duration: 0.28, bounce: 0.1), value: plates)
        .accessibilityHidden(true)
    }

    private let steel = LinearGradient(colors: [Color(white: 0.89), Color(white: 0.57)], startPoint: .top, endPoint: .bottom)
    private var sleeve: some View { RoundedRectangle(cornerRadius: 3).fill(steel).frame(width: 22, height: 14) }
    private var collar: some View { RoundedRectangle(cornerRadius: 2).fill(Color(white: 0.75)).frame(width: 8, height: 24) }

    /// A plate and its place, counted from the middle: a plate added on the outside leaves the others where they are.
    private struct Place: Hashable { let index: Int; let plate: Double }

    private func side(isLeft: Bool) -> some View {
        let places = plates.enumerated().map { Place(index: $0.offset, plate: $0.element) }, away = isLeft ? -36.0 : 36
        return ForEach(isLeft ? places.reversed() : places, id: \.self) { place in
            let plate = place.plate, isOn = place.index < loaded ?? .max
            RoundedRectangle(cornerRadius: 4)
                .fill(Color.plate(plate))
                .strokeBorder(.black.opacity(0.4))
                .frame(width: Self.size(plate).width * scale, height: 76 * Self.size(plate).height)
                .opacity(isOn ? 1 : 0).offset(x: isOn ? 0 : away)
                .transition(.offset(x: away).combined(with: .opacity))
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

/// Plates to tap: each puts a pair on the bar.
struct PlatePills: View {
    let onAdd: (Double) -> Void

    var body: some View {
        HStack(spacing: 8) {
            ForEach([25, 20, 15, 10, 5, 2.5], id: \.self) { plate in
                Button { onAdd(plate) } label: {
                    Text(shown(plate)).font(.subheadline.weight(.semibold)).minimumScaleFactor(0.7).lineLimit(1)
                        .foregroundStyle(plate == 15 || plate == 5 ? Color.rubber : .white)
                        .frame(maxWidth: .infinity).frame(height: 44)
                        .background(Color.plate(plate), in: .capsule)
                }
                .accessibilityLabel("Add a pair of \(shown(plate)) kg plates")
            }
        }
        .buttonStyle(.plain)
    }
}

/// − and + of a number, with the number between them.
struct RepsStepper: View {
    let text: String
    let less: String
    let more: String
    let onChange: (Int) -> Void

    var body: some View {
        HStack(spacing: 0) {
            Button { onChange(-1) } label: { Image(systemName: "minus").frame(width: 48, height: 48).background(.white.opacity(0.14), in: .circle) }.accessibilityLabel(less)
            Text(text).font(.headline).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity)
            Button { onChange(1) } label: { Image(systemName: "plus").frame(width: 48, height: 48).background(.white.opacity(0.14), in: .circle) }.accessibilityLabel(more)
        }
        .font(.headline)
        .buttonStyle(.plain)
        .padding(5)
        .background(.white.opacity(0.08), in: .capsule)
    }
}
