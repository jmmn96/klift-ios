import ActivityKit
import AppIntents
import KliftKit
import SwiftUI
import WidgetKit

@main
struct KliftWidgets: WidgetBundle {
    var body: some Widget {
        PlanWidget()
        WeekWidget()
        RaceWidget()
        GymActivity()
    }
}

/// The lift being logged and the rest, on the lock screen and in the Dynamic Island.
struct GymActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: GymAttributes.self) { context in
            LockScreen(state: context.state, isStale: context.isStale)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .foregroundStyle(.white)
                .activityBackgroundTint(.rubber)
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let state = context.state, isOver = state.isOver(context.isStale)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { Heading(state: state).padding(.leading, 4) }
                DynamicIslandExpandedRegion(.trailing) { TimeLeft(state: state, isOver: isOver).font(.title2.weight(.semibold)).padding(.trailing, 4) }
                DynamicIslandExpandedRegion(.bottom) { Controls(state: state, isOver: isOver) }
            } compactLeading: {
                Group {
                    if let lift = state.lift { Text(lift.next.map { "\($0.number)/\(lift.count)" } ?? "\(lift.count)/\(lift.count)") } else { Image(systemName: "timer") }
                }
                .foregroundStyle(Color.kliftRed)
                .monospacedDigit()
            } compactTrailing: {
                if let timer = state.timer, !isOver {
                    RestTime(timer: timer).multilineTextAlignment(.trailing).frame(width: 46)
                } else {
                    Text(state.lift?.next.map { $0.weight.isEmpty ? $0.text : "\(Double($0.weight).map(shown) ?? $0.weight) kg" } ?? String(localized: "activity.done", defaultValue: "Done")).monospacedDigit()
                }
            } minimal: {
                if let timer = state.timer, !isOver {
                    RestTime(timer: timer).font(.caption2).minimumScaleFactor(0.6)
                } else {
                    Image(systemName: "figure.strengthtraining.traditional").foregroundStyle(Color.kliftRed)
                }
            }
            .keylineTint(.kliftRed)
        }
    }
}

extension GymAttributes.ContentState {
    /// The app doesn't run when the rest ends. The system marks the activity stale then, sooner or later.
    func isOver(_ isStale: Bool) -> Bool { timer.map { $0.isOver || (isStale && $0.end != nil) } ?? true }
}

private struct LockScreen: View {
    let state: GymAttributes.ContentState
    let isStale: Bool

    var body: some View {
        let isOver = state.isOver(isStale)
        VStack(spacing: 7) {
            HStack(alignment: .center) {
                Heading(state: state)
                Spacer()
                TimeLeft(state: state, isOver: isOver).font(.system(size: 34, weight: .semibold))
            }
            if let timer = state.timer, !isOver { RestProgress(timer: timer) }
            Controls(state: state, isOver: isOver)
        }
    }
}

/// "Back squat" and "Set 2 of 4", or what the timer is for.
private struct Heading: View {
    let state: GymAttributes.ContentState

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            if let lift = state.lift {
                Text(lift.exercise).font(.headline).lineLimit(1)
                Text(lift.problem ?? lift.next.map { $0.isWarmup ? String(localized: "Set \($0.number) of \(lift.count) · warm-up") : String(localized: "Set \($0.number) of \(lift.count)") } ?? String(localized: "All \(lift.count) sets done"))
                    .font(.subheadline).opacity(0.75).lineLimit(2)
            } else if let timer = state.timer {
                Text(timer.label).font(.headline).lineLimit(2)
            }
        }
    }
}

private struct TimeLeft: View {
    let state: GymAttributes.ContentState
    let isOver: Bool

    var body: some View {
        if let timer = state.timer {
            if isOver { Text(state.lift == nil ? timer.doneText : String(localized: "Go")).lineLimit(1).minimumScaleFactor(0.6) } else {
                RestTime(timer: timer).multilineTextAlignment(.trailing).opacity(timer.isPaused ? 0.6 : 1)
            }
        }
    }
}

private struct Controls: View {
    let state: GymAttributes.ContentState
    let isOver: Bool

    var body: some View {
        VStack(spacing: 7) {
            if let next = state.lift?.next {
                HStack(spacing: 8) {
                    Button(intent: NudgeSetIntent(-next.step)) { pill("−\(shown(next.step))") }.frame(width: 64).accessibilityLabel("\(shown(next.step)) kg less")
                    Text(next.text).font(.title3.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity)
                    Button(intent: NudgeSetIntent(next.step)) { pill("+\(shown(next.step))") }.frame(width: 64).accessibilityLabel("\(shown(next.step)) kg more")
                }
            }
            HStack(spacing: 8) {
                if let lift = state.lift {
                    if let next = lift.next {
                        Button(intent: DoneSetIntent()) { pill(String(localized: "Set \(next.number) done"), isMain: true) }
                    } else {
                        Button(intent: SaveLiftIntent()) { pill(lift.toSave == 1 ? String(localized: "Save 1 set") : String(localized: "Save \(lift.toSave) sets"), isMain: true) }
                    }
                }
                if let timer = state.timer {
                    if isOver {
                        if state.lift == nil { Button(intent: StopRestIntent()) { pill(String(localized: "Dismiss")) } }
                    } else {
                        if state.lift == nil {
                            Button(intent: AddRestIntent(-15)) { pill("−15 s") }.accessibilityLabel("15 seconds less")
                            Button(intent: PauseRestIntent()) { pill(timer.isPaused ? String(localized: "Resume") : String(localized: "Pause")) }
                        }
                        Button(intent: AddRestIntent(15)) { pill("+15 s") }.frame(maxWidth: state.lift == nil ? .infinity : 64).accessibilityLabel("15 seconds more")
                        Button(intent: StopRestIntent()) { pill(String(localized: "Skip")) }.frame(maxWidth: state.lift == nil ? .infinity : 64).accessibilityLabel("Skip the rest")
                    }
                }
            }
        }
        .buttonStyle(.plain)
    }

    private func pill(_ text: String, isMain: Bool = false) -> some View {
        Text(text).font(.subheadline.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 34)
            .background(isMain ? AnyShapeStyle(Color.kliftRed) : AnyShapeStyle(.white.opacity(0.16)), in: .capsule)
    }
}
