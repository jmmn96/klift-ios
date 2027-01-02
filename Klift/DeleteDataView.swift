import KliftKit
import SwiftUI

/// Everything Klift stores about you, gone (klift ADR 0041). You type DELETE first, as in the web app. The sign-in stays: `DeleteAccountView` deletes that too.
struct DeleteDataView: View {
    @Environment(AppModel.self) private var model
    @State private var word = ""

    var body: some View {
        Form {
            Section {
                Text("This deletes every lift, WOD, run, plan, routine and weigh-in, your own exercises and your settings, for all your devices. It can't be undone.")
                NavigationLink("Export everything first") { CSVView() }
            } footer: {
                Note {
                    Text("Backups still hold the data for up to 7 days. What you exported, or saved in other apps, stays there.")
                }
            }
            Section {
                TextField("Type DELETE to confirm", text: $word)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                Button("Delete everything", systemImage: "trash", role: .destructive) { Task { await model.deleteAllData() } }
                    .disabled(!["DELETE", "BORRAR"].contains(word.trimmingCharacters(in: .whitespaces).uppercased())) // not shown
                if let problem = model.problem { Problem(problem) } // here and not at the top, which can be out of view
            } footer: {
                Note {
                    Text("You are signed out when it is done. To use Klift again, open it in the browser first and agree to the privacy notice.")
                }
            }
            Section {
                Link(destination: model.privacyPage) { Label("Privacy notice", systemImage: "safari") }
            } footer: {
                Note {
                    Text("Your sign-in and email address stay. To delete those too, choose Delete account in Settings.")
                }
            }
        }
        .disabled(model.isBusy)
        .overlay { if model.isBusy { ProgressView() } }
        .navigationTitle("Delete all data")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { model.problem = nil }
    }
}

extension AppModel {
    /// The notice has both languages on one page: `#es` is the Spanish one.
    var privacyPage: URL {
        let page = web.appending(path: "privacy.html")
        return Language.current == .spanish ? URL(string: page.absoluteString + "#es") ?? page : page
    }
}
