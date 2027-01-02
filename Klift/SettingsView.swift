import KliftKit
import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @AppStorage("bar") private var bar = 20.0
    @State private var isSigningOut = false
    @State private var isChangingHelp = false
    @FocusState private var isTyping: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    YourColours().padding(.vertical, 4)
                    YourName(isTyping: $isTyping).padding(.vertical, 4)
                } header: { Text("You") } footer: { Note { Text("Your lifter and the days you trained have your colour. Both stay on this iPhone, and signing out deletes them.") } }
                Section("App icon") { AppIcons() }
                Section {
                    Picker("Bar weight", selection: $bar) { ForEach([20.0, 15, 10], id: \.self) { Text("\(Int($0)) kg").tag($0) } }
                    Picker("Session view", selection: Binding { model.me.sessionLook ?? .list } set: { model.me.sessionLook = $0 }) {
                        Text("Whole list").tag(SessionLook.list)
                        Text("One at a time").tag(SessionLook.oneAtATime)
                    }
                }
                if let log = model.log {
                    Section {
                        Button { isChangingHelp = true } label: { LabeledContent("Training", value: log.profile?.level.name ?? String(localized: "Not set up")).foregroundStyle(Color.primary) }
                    }
                    HealthSection()
                }
                Section { NavigationLink("How Klift counts") { CountingView() } }
                Section("Your data") {
                    NavigationLink("Export and import") { CSVView() }
                    NavigationLink("Delete all data") { DeleteDataView() }
                }
                Section {
                    NavigationLink("Delete account") { DeleteAccountView() }
                    Button("Sign out", role: .destructive) { isSigningOut = true }
                        .confirmationDialog("Sign out of Klift?", isPresented: $isSigningOut, titleVisibility: .visible) {
                            Button("Sign out", role: .destructive) {
                                dismiss()
                                Task { await model.signOut() }
                            }
                        }
                } header: {
                    Text("Account")
                } footer: {
                    Note {
                        Text("Your log stays on the server. The copy on this iPhone and anything you haven't saved yet are deleted. Whether you use Apple Health is remembered here for when you sign in again.")
                    }
                }
            }
            .sheet(isPresented: $isChangingHelp) { HelpForm(model.log?.profile) }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}
