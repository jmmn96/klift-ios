import KliftKit
import SwiftUI

/// The field that has the keyboard: of which set, and which number.
struct SetSpot: Hashable {
    let set: UUID
    let field: DraftSet.Field
}

/// One set as a row: the tick, kg × reps, RPE, the side for a one-sided lift, and the warm-up mark. The open session and the editor use it.
struct SetRow: View {
    @Environment(\.dynamicTypeSize) private var textSize
    let number: Int
    let set: DraftSet
    let exercise: Exercise?
    let focus: FocusState<SetSpot?>.Binding
    /// The text as it is now, and not as it was when the row was drawn: else the cursor jumps.
    let text: (DraftSet.Field) -> String
    let onType: (String, DraftSet.Field) -> Void
    let onToggle: () -> Void
    let onSide: () -> Void
    let onWarmup: () -> Void

    var body: some View {
        Group {
            if textSize.isAccessibilitySize { // the numbers under each other: in one row they would be a few points wide
                HStack(alignment: .top, spacing: 8) {
                    tick
                    VStack(spacing: 6) {
                        HStack(spacing: 8) { numbers }
                        HStack(spacing: 8) { marks }
                    }
                }
            } else {
                HStack(spacing: 8) {
                    tick
                    numbers
                    marks
                }
            }
        }
        .buttonStyle(.borderless)
        .listRowInsets(EdgeInsets(top: 2, leading: 12, bottom: 2, trailing: 12))
        .listRowSeparator(.hidden)
    }

    private var isFaded: Bool { self.set.isSuggested && !self.set.isDone }

    /// What VoiceOver and the UI tests call a row, apart from the same row of another lift.
    private var name: String { "\(exercise?.name ?? "Lift") \(number)" }

    private var tick: some View {
        Button {
            onToggle()
            if !set.isDone, set[.reps].isEmpty { focus.wrappedValue = SetSpot(set: set.id, field: .reps) } // done, but how many?
        } label: {
            Image(systemName: set.isDone ? "checkmark.circle.fill" : "circle")
                .font(.title2)
                .foregroundStyle(set.isDone ? Color.accentColor : Color.quiet)
                .frame(width: 36, height: 44)
        }
        .accessibilityLabel("Set \(number) done")
        .accessibilityIdentifier(name)
        .accessibilityAddTraits(set.isDone ? .isSelected : [])
    }

    @ViewBuilder private var numbers: some View {
        Group {
            field("kg", .weight, String(localized: "Set \(number) weight in kg"))
            Text("×").foregroundStyle(Color.quiet)
            field(exercise?.timed == true ? String(localized: "sec") : String(localized: "reps"), .reps, String(localized: "Set \(number) \(exercise?.countName ?? String(localized: "reps"))"))
        }
        .opacity(isFaded ? 0.45 : 1)
    }

    @ViewBuilder private var marks: some View {
        field("RPE", .rpe, String(localized: "Set \(number) RPE")).opacity(isFaded ? 0.45 : 1)
        if exercise?.unilateral == true {
            Button(set.side == nil ? String(localized: "L/R") : set.side == .left ? String(localized: "L") : String(localized: "R"), action: onSide)
                .foregroundStyle(set.side == nil ? Color.quiet : Color.primary)
                .frame(minWidth: 34, minHeight: 44)
                .accessibilityLabel("Set \(number) side")
                .accessibilityValue(set.side == .left ? "left" : set.side == .right ? "right" : "both")
        }
        Button(action: onWarmup) {
            Text("W").fontWeight(.semibold)
                .foregroundStyle(set.isWarmup ? Color.onAccent : Color.quiet)
                .frame(minWidth: 30, minHeight: 30)
                .background(set.isWarmup ? Color.accentColor : Color(.tertiarySystemFill), in: .circle)
                .frame(minHeight: 44)
        }
        .accessibilityLabel("Set \(number) is a warm-up")
        .accessibilityAddTraits(set.isWarmup ? .isSelected : [])
    }

    private func field(_ hint: String, _ field: DraftSet.Field, _ label: String) -> some View {
        let typed = Binding { text(field) } set: { onType($0, field) }
        return TextField(hint, text: field == .reps ? typed : typed.number)
            .keyboardType(field == .reps ? .numberPad : .decimalPad)
            .multilineTextAlignment(.center)
            .monospacedDigit()
            .focused(focus, equals: SetSpot(set: set.id, field: field))
            .frame(maxWidth: .infinity, minHeight: 36)
            .background(.fill.tertiary, in: .rect(cornerRadius: 8))
            .accessibilityLabel(label)
    }
}

/// "+2.5 kg", and the way back to last time's numbers (klift ADR 0058).
struct StepNote: View {
    @Environment(\.dynamicTypeSize) private var textSize
    let step: NextStep
    let onUndo: () -> Void

    var body: some View {
        // One line, but large text gets two rather than words cut off. One set at a time caps its text below these sizes: it has no height for two
        if textSize.isAccessibilitySize {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { parts }
                VStack(alignment: .leading, spacing: 8) { parts }
            }
        } else {
            HStack(spacing: 10) { parts }.lineLimit(1).minimumScaleFactor(0.7)
        }
    }

    @ViewBuilder private var parts: some View {
        Text("\(Image(systemName: step.isUp ? "arrow.up" : "arrow.down")) \(step.text)").fontWeight(.semibold)
            .accessibilityLabel("\(step.text) from last time")
        Button(action: onUndo) { Text("Same as last time").underline().contentShape(.rect.inset(by: -13)) }.buttonStyle(.borderless) // easier to hit than it is high
    }
}
