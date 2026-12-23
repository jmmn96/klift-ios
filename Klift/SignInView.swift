import AuthenticationServices
import SwiftUI

struct SignInView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.webAuthenticationSession) private var browser

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Spacer()
            Text("Klift").font(.system(size: 52, weight: .bold))
            Text("Your training log.").font(.title3).foregroundStyle(Color.quiet)
            Spacer()
            if let problem = model.problem {
                Problem(problem).font(.callout)
            }
            Button {
                Task { await model.signIn(with: browser) }
            } label: {
                Group {
                    if model.isBusy { ProgressView() } else { Text("Sign in").fontWeight(.semibold) }
                }
                .frame(maxWidth: .infinity, minHeight: 32)
            }
            .mainAction()
            .disabled(model.isBusy)
        }
        .padding(24)
    }
}
