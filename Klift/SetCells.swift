import KliftKit
import SwiftUI

/// One set that was done, on the scoreboard: the weight over the reps.
struct SetCell: View {
    let weight: Double
    let reps: String
    let isWarmup: Bool

    var body: some View {
        VStack(spacing: 0) {
            Text(weight > 0 ? shown(weight) : String(localized: "BW")).font(.system(size: 25, weight: .semibold).width(.condensed)).monospacedDigit()
            Text("× \(reps.isEmpty ? "–" : reps)\(isWarmup ? " " + String(localized: "W") : "")").font(.caption2).monospacedDigit()
        }
        .lineLimit(1).minimumScaleFactor(0.6)
        .foregroundStyle(.background)
        .frame(maxWidth: .infinity).frame(height: 60)
        .background(.primary, in: .rect(cornerRadius: 10))
        .contentShape(.rect)
    }

    /// Up to five in a row.
    static func columns(_ count: Int) -> [GridItem] { Array(repeating: GridItem(.flexible(), spacing: 6), count: min(5, max(4, count))) }
}

/// A lift on the scoreboard of a session.
struct LiftBoard<Trailing: View>: View {
    let exercise: Exercise
    let detail: String
    let sets: [(weight: Double, reps: Int, isWarmup: Bool)]
    let onTap: () -> Void
    @ViewBuilder let trailing: Trailing

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                LiftPicture(exercise: exercise)
                VStack(alignment: .leading, spacing: 2) {
                    Text(exercise.shownName).font(.headline)
                    if !detail.isEmpty { Text(detail).font(.footnote).foregroundStyle(Color.quiet).lineLimit(2) }
                }
                Spacer(minLength: 0)
                trailing
            }
            LazyVGrid(columns: SetCell.columns(sets.count), spacing: 6) {
                ForEach(Array(sets.enumerated()), id: \.offset) { index, set in
                    Button(action: onTap) { SetCell(weight: set.weight, reps: exercise.times(set.reps), isWarmup: set.isWarmup) }
                        .accessibilityLabel(label(index + 1, set))
                }
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 4)
    }

    /// "Back squat, set 2, warm-up: 60 kg times 5"
    private func label(_ number: Int, _ set: (weight: Double, reps: Int, isWarmup: Bool)) -> String {
        let name = String(localized: "\(exercise.shownName), set \(number)"), warmup = set.isWarmup ? ", " + String(localized: "warm-up") : ""
        let work = set.weight > 0 ? String(localized: "\(shown(set.weight)) kg times \(exercise.times(set.reps))") : exercise.times(set.reps)
        return "\(name)\(warmup): \(work)"
    }
}
