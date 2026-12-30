import AuthenticationServices
import SwiftUI

struct SignInView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.webAuthenticationSession) private var browser

    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // The lifter waits with the bar overhead, in grey: you choose the colour after signing in (klift ADR 0067)
            if textSize.isAccessibilitySize { Spacer() } else { Lifter(pose: .low, suit: .steel).frame(maxWidth: .infinity, maxHeight: 500).frame(maxHeight: .infinity, alignment: .bottom).padding(.bottom, -12) }
            Floor()
            Text("Klift").font(.system(size: 72, weight: .semibold).width(.condensed)).padding(.top, 12)
            Text("Your training log").font(.title3).foregroundStyle(Color.quietOnDark).padding(.top, -8)
            Spacer().frame(height: 12)
            if let farewell = model.farewell {
                Text("Your account is deleted.")
                if farewell == .apple {
                    Text("Apple still has Klift on its list of apps you sign in to. [How to remove it](https://support.apple.com/102571)")
                        .tint(.blue) // a link must look like one
                }
            }
            if let problem = model.problem {
                Problem(problem).font(.callout)
            }
            Button {
                Task { await model.signIn(with: browser) }
            } label: {
                Group {
                    if model.isBusy { ProgressView() } else { Text("Sign in").font(.title3.weight(.semibold)) }
                }
                .frame(maxWidth: .infinity, minHeight: 44)
            }
            .mainAction().buttonBorderShape(.capsule)
            .disabled(model.isBusy)
        }
        .padding(20)
        .foregroundStyle(.white)
        .background(Color.rubber.ignoresSafeArea())
        .environment(\.colorScheme, .dark)
        .preferredColorScheme(.dark)
    }
}
