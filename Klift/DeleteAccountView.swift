import AuthenticationServices
import SwiftUI

/// The log and the sign-in, gone (klift ADR 0062), as in the web app. You type DELETE, and sign in once more before anything is deleted.
struct DeleteAccountView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.webAuthenticationSession) private var browser
    @State private var word = ""

    var body: some View {
        Form {
            Section {
                Text("This deletes everything Klift stores about you, and your sign-in and email address, for all your devices. It can't be undone.")
                NavigationLink("Export everything first") { CSVView() }
            } footer: {
                Note {
                    Text("Backups still hold your data for up to 7 days. What you exported, or saved in other apps, stays there.")
                }
            }
            Section {
                TextField("Type DELETE to confirm", text: $word)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                Button("Sign in and delete", systemImage: "trash", role: .destructive) { Task { await model.deleteAccount(with: browser) } }
                    .disabled(!["DELETE", "BORRAR"].contains(word.trimmingCharacters(in: .whitespaces).uppercased())) // not shown
                if let problem = model.problem { Problem(problem) } // here and not at the top, which can be out of view
            } footer: {
                Note {
                    Text("You sign in once more to show that it's you. Nothing is deleted before that.")
                }
            }
            Section {
                Link(destination: model.privacyPage) { Label("Privacy notice", systemImage: "safari") }
            }
        }
        .disabled(model.isBusy)
        .overlay { if model.isBusy { ProgressView() } }
        .navigationTitle("Delete account")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { model.problem = nil }
    }
}
