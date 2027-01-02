import KliftKit
import SwiftUI

/// The icons to choose from. `Scripts/icons.swift` draws the files.
enum AppIcon: String, CaseIterable, Identifiable {
    case platform = "AppIcon", chalk = "IconChalk", red = "IconRed", blue = "IconBlue", yellow = "IconYellow", steel = "IconSteel"

    var id: String { rawValue }
    var name: String { switch self { case .platform: String(localized: "Platform"); case .chalk: String(localized: "Chalk"); case .red: String(localized: "Red plate"); case .blue: String(localized: "Blue plate"); case .yellow: String(localized: "Yellow plate"); case .steel: String(localized: "Steel") } }
    /// What iOS calls it: nil is the one the app comes with.
    var file: String? { self == .platform ? nil : rawValue }

    fileprivate var ground: Color { switch self { case .platform: .rubber; case .chalk: Color(hex: 0xf6f6f3); case .red: .kliftRed; case .blue: Color(hex: 0x2453c9); case .yellow: Color(hex: 0xf2c200); case .steel: Color(hex: 0x2b2f36) } }
    @ViewBuilder fileprivate var mark: some View {
        switch self {
        case .platform: KliftMark(first: .kliftRed, second: Color(hex: 0xf2c200)).foregroundStyle(.white)
        case .chalk: KliftMark(first: .kliftRed, second: Color(hex: 0xf2c200)).foregroundStyle(Color.rubber)
        case .red, .blue: KliftMark().foregroundStyle(.white)
        case .yellow: KliftMark().foregroundStyle(Color.rubber)
        case .steel: KliftMark().foregroundStyle(Color.steel)
        }
    }
}

struct AppIcons: View {
    @State private var chosen = AppIcon.allCases.first { $0.file == UIApplication.shared.alternateIconName } ?? .platform
    @State private var problem: String?

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 16) {
            ForEach(AppIcon.allCases) { icon in
                Button { choose(icon) } label: {
                    VStack(spacing: 8) {
                        RoundedRectangle(cornerRadius: 16).fill(icon.ground).strokeBorder(Color.primary.opacity(0.14), lineWidth: 1).overlay { icon.mark.frame(height: 40) }.frame(width: 64, height: 64)
                            .padding(4).overlay { if chosen == icon { RoundedRectangle(cornerRadius: 20).strokeBorder(Color.primary, lineWidth: 3) } }
                        Text(icon.name).font(.footnote).multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(chosen == icon ? .isSelected : [])
            }
        }
        .padding(.vertical, 6)
        if let problem { Problem(problem) }
    }

    private func choose(_ icon: AppIcon) {
        guard icon != chosen else { return }
        Task {
            do {
                try await UIApplication.shared.setAlternateIconName(icon.file)
                (chosen, problem) = (icon, nil)
            } catch { problem = String(localized: "iOS didn't change the icon. Try again.") }
        }
    }
}
