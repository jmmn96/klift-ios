import KliftKit
import SwiftUI

extension Color {
    static let rubber = Color(red: 0.082, green: 0.09, blue: 0.106) // the platform, #15171b
    static let kliftRed = Color(red: 0.843, green: 0.149, blue: 0.118) // #d7261e
}

/// The time left. The system counts it down by itself, also on the lock screen.
struct RestTime: View {
    let timer: RestTimer

    var body: some View {
        Group {
            if let span = timer.span { Text(timerInterval: span, countsDown: true) } else { Text(clockText(timer.left(at: .now))) }
        }
        .monospacedDigit()
    }
}

/// How much is left, as a line that empties.
struct RestProgress: View {
    let timer: RestTimer

    var body: some View {
        Group {
            if let span = timer.span {
                ProgressView(timerInterval: span, countsDown: true) { EmptyView() } currentValueLabel: { EmptyView() }
            } else {
                ProgressView(value: timer.left(at: .now), total: max(1, timer.total))
            }
        }
        .tint(.gray) // a rest isn't red: that means "do this now" (klift ADR 0061)
        .accessibilityHidden(true)
    }
}
