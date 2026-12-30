import KliftKit
import SwiftUI

/// One set on the scoreboard: the weight over the reps. Filled when done, outlined when it still has to be.
struct SetCell: View {
    enum State { case done, current, planned }

    let weight: Double
    let reps: String
    let isWarmup: Bool
    let state: State
    /// The weight still has to be chosen: "BW" would be wrong for a dumbbell.
    var isMissing = false
    var height = 60.0

    var body: some View {
        VStack(spacing: 0) {
            Text(weight > 0 ? plain(weight) : isMissing ? "kg?" : "BW").font(.system(size: height * 0.42, weight: .semibold).width(.condensed)).monospacedDigit()
            Text("× \(reps.isEmpty ? "–" : reps)\(isWarmup ? " W" : "")").font(.caption2).monospacedDigit()
        }
        .lineLimit(1).minimumScaleFactor(0.6)
        .foregroundStyle(state == .done ? AnyShapeStyle(.background) : state == .current ? AnyShapeStyle(.primary) : AnyShapeStyle(Color.quiet))
        .frame(maxWidth: .infinity).frame(height: height)
        .background(state == .done ? AnyShapeStyle(.primary) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 10))
        .overlay {
            RoundedRectangle(cornerRadius: 10).strokeBorder(state == .current ? AnyShapeStyle(Color.kliftRed) : AnyShapeStyle(.tertiary), lineWidth: state == .current ? 3 : 1)
                .opacity(state == .done ? 0 : 1)
        }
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
    let isDone: Bool
    /// The set to do now.
    var current: Int?
    /// Done, but not saved yet: a lift that waits (klift ADR 0067).
    var ticked: Set<Int> = []
    let onTap: (Int) -> Void
    @ViewBuilder let trailing: Trailing

    private func isMissing(_ weight: Double) -> Bool { weight == 0 && !isDone && exercise.hasWeight }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                LiftPicture(exercise: exercise)
                VStack(alignment: .leading, spacing: 2) {
                    Text(exercise.name).font(.headline)
                    if !detail.isEmpty { Text(detail).font(.footnote).foregroundStyle(Color.quiet).lineLimit(2) }
                }
                Spacer(minLength: 0)
                trailing
            }
            LazyVGrid(columns: SetCell.columns(sets.count), spacing: 6) {
                ForEach(Array(sets.enumerated()), id: \.offset) { index, set in
                    Button { onTap(index) } label: { SetCell(weight: set.weight, reps: exercise.times(set.reps), isWarmup: set.isWarmup, state: isDone || ticked.contains(index) ? .done : index == current ? .current : .planned, isMissing: isMissing(set.weight)) }
                        .accessibilityLabel("\(exercise.name), set \(index + 1)\(set.isWarmup ? ", warm-up" : ""): \(set.weight > 0 ? "\(plain(set.weight)) kg times " : isMissing(set.weight) ? "no weight yet, times " : "")\(exercise.times(set.reps))\(isDone ? "" : ", planned")")
                }
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 4)
    }
}
