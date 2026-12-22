import SwiftUI

@main
struct KliftApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            Group {
                if model.isSignedIn { SessionsView() } else { SignInView() }
            }
            .environment(model)
        }
    }
}
