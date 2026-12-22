import AuthenticationServices
import SwiftUI

struct SignInView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.webAuthenticationSession) private var browser

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Spacer()
            Text("Klift").font(.system(size: 52, weight: .bold))
            Text("Your training log.").font(.title3).foregroundStyle(.secondary)
            Spacer()
            if let problem = model.problem {
                Text(problem).font(.callout).foregroundStyle(.red)
            }
            Button {
                Task { await model.signIn(with: browser) }
            } label: {
                Group {
                    if model.isBusy { ProgressView() } else { Text("Sign in").fontWeight(.semibold) }
                }
                .frame(maxWidth: .infinity, minHeight: 32)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(model.isBusy)
        }
        .padding(24)
    }
}
