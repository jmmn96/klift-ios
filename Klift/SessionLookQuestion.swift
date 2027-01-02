import KliftKit
import SwiftUI

/// Asked once, at the first open session: the whole list, or one set at a time (klift ADR 0072).
struct SessionLookQuestion: View {
    let onChoose: (SessionLook) -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                Text("How do you want to log?").font(.title.weight(.bold)).multilineTextAlignment(.center).accessibilityAddTraits(.isHeader)
                card(.list, String(localized: "The whole list"), String(localized: "See every exercise and set, in any order")) {
                    VStack(spacing: 8) {
                        ForEach(0..<3, id: \.self) { row in
                            HStack(spacing: 10) {
                                Image(systemName: row < 2 ? "checkmark.circle.fill" : "circle")
                                Capsule().frame(height: 8).opacity(0.25)
                                Capsule().frame(width: 40, height: 8).opacity(0.25)
                            }
                        }
                    }
                }
                card(.oneAtATime, String(localized: "One at a time"), String(localized: "One set fills the screen, then its rest")) {
                    VStack(spacing: 6) {
                        Text("100").font(.system(size: 40, weight: .semibold).width(.condensed))
                        Capsule().fill(Color.kliftRed).frame(width: 110, height: 18)
                    }
                }
                Text("You can change it in Settings.").font(.footnote).foregroundStyle(Color.quiet)
            }
            .padding(20)
        }
        .scrollBounceBehavior(.basedOnSize)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private func card(_ look: SessionLook, _ title: String, _ line: String, @ViewBuilder drawing: () -> some View) -> some View {
        Button { onChoose(look) } label: {
            VStack(spacing: 14) {
                drawing().frame(maxWidth: 220, minHeight: 80).dynamicTypeSize(.large).accessibilityHidden(true)
                VStack(spacing: 4) {
                    Text(title).font(.title3.weight(.semibold))
                    Text(line).font(.subheadline).foregroundStyle(Color.quiet).multilineTextAlignment(.center)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(18)
            .background(.fill.tertiary, in: .rect(cornerRadius: 20))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}
