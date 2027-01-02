import KliftKit
import SwiftUI

/// What is kept once you agreed to the notice that names routes.
struct RouteWaiting: Identifiable {
    let id = UUID()
    let keep: () -> Void
}

extension AppModel {
    /// Keeps at once, or first asks to agree.
    func keepingRoute(_ waiting: Binding<RouteWaiting?>, _ keep: @escaping () -> Void) {
        if log?.needsToAgreeToRoutes == true { waiting.wrappedValue = RouteWaiting(keep: keep) } else { keep() }
    }
}

extension View {
    func asksToKeepRoutes(_ waiting: Binding<RouteWaiting?>) -> some View { modifier(AsksToKeepRoutes(waiting: waiting)) }
}

private struct AsksToKeepRoutes: ViewModifier {
    @Binding var waiting: RouteWaiting?
    @State private var agreed: RouteWaiting?

    func body(content: Content) -> some View {
        // what waited is kept once the sheet is gone: two screens at once don't show
        content.sheet(item: $waiting, onDismiss: {
            let now = agreed
            agreed = nil
            now?.keep()
        }) { asked in AgreeToRoutesView { agreed = asked } }
    }
}

/// The red button of a route, over its width. While it can't be tapped it is grey with words you can read: the system's pale
/// version of the red one loses them. The grey lies on the button, so that it is as high either way and nothing moves.
struct RouteAction: View {
    let title: String
    let isOff: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) { words.foregroundStyle(.white) }
            .mainAction()
            .disabled(isOff)
            .overlay {
                if isOff {
                    words.foregroundStyle(Color.quiet).frame(maxHeight: .infinity).background(Color(.systemGray5), in: .capsule)
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
            }
    }

    private var words: some View { Text(title).fontWeight(.semibold).frame(maxWidth: .infinity) }
}

extension View {
    /// For what stays at the bottom of a map: with the largest text it would leave no room for the map and the words above it.
    func capsTextSize() -> some View { dynamicTypeSize(...DynamicTypeSize.accessibility1) }
}

/// The same three statements as the web app's agreement (klift ADR 0043): the server takes it only with all of them.
private struct AgreeToRoutesView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var isOldEnough = false
    @State private var agreesToStore = false
    let onAgreed: () -> Void

    var body: some View {
        NavigationStack {
            CardForm {
                if let problem = model.problem { Problem(problem) }
                Section {
                    Text("Klift can now keep the routes of your runs in your account. A route can show where you live.")
                    Link("Read the privacy notice", destination: model.privacyPage) // in Spanish when the app is
                    if Language.current != .spanish { Link(destination: URL(string: model.web.appending(path: "privacy.html").absoluteString + "#es") ?? model.web) { Text(verbatim: "En español") } }
                }
                Section {
                    Toggle("I am 16 or older, and I live in the United Kingdom or Spain", isOn: $isOldEnough)
                    // your own statement, word for word as on the web: not one of Klift's buttons, where "my" has no place
                    Toggle(isOn: $agreesToStore) { Text("I agree that Klift stores my training, bodyweight and heart rate. They can say something about my health") }
                }
            }
            .safeAreaInset(edge: .bottom) { buttons }
            .navigationTitle("Keep routes")
            .navigationBarTitleDisplayMode(.inline)
        }
        .onAppear { model.problem = nil }
    }

    private var buttons: some View {
        VStack(spacing: 4) {
            RouteAction(title: String(localized: "Agree"), isOff: !isOldEnough || !agreesToStore || model.isBusy) {
                Task {
                    guard await model.agreeToRoutes() else { return }
                    onAgreed()
                    dismiss()
                }
            }
            Button { dismiss() } label: { Text("Not now").frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect) }.buttonStyle(.borderless)
        }
        .padding(.horizontal, 16).padding(.vertical, 8)
        .capsTextSize()
        .background(.bar)
    }
}
