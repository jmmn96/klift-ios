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
                }
                if let log = model.log {
                    Section {
                        Button { isChangingHelp = true } label: { LabeledContent("Training", value: log.profile?.level.name ?? "Not set up").foregroundStyle(Color.primary) }
                    }
                    if log.showsRuns { HealthSection() }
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
                Section("Credits") {
                    Text("Klift draws the Olympic lifts and the deadlift itself. The other moving drawings are adapted from [Everkinetic](https://github.com/everkinetic/data) by Greg Priday (one through [Zekt](https://github.com/SalvadorRomeroB/zekt-exercise-illustrations)): background removed, figure filled, two poses combined. They are under [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/).")
                        .tint(.blue) // the accent colour is that of the text: a link must look like one
                        .font(.footnote)
                }
            }
            .sheet(isPresented: $isChangingHelp) { HelpForm(model.log?.profile) }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}
