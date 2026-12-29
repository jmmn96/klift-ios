import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @AppStorage("bar") private var bar = 20.0
    @State private var isSigningOut = false
    @State private var isChangingHelp = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Bar", selection: $bar) { ForEach([20.0, 15, 10], id: \.self) { Text("\(Int($0)) kg").tag($0) } }
                } footer: {
                    Note {
                        Text("Used to work out the plates on each side.")
                    }
                }
                if let log = model.log {
                    Section {
                        Button { isChangingHelp = true } label: { LabeledContent("Your training", value: log.profile?.level.name ?? "Not set up").foregroundStyle(Color.primary) }
                    } footer: {
                        Note {
                            Text("Weights only, weights and runs, or runs planned for you.")
                        }
                    }
                    if log.showsRuns { HealthSection() }
                }
                Section("Your data") {
                    NavigationLink("Export and import") { CSVView() }
                    NavigationLink("Delete all my data") { DeleteDataView() }
                }
                Section {
                    NavigationLink("Delete my account") { DeleteAccountView() }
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
                        Text("Your log stays on the server. The copy on this iPhone and anything you haven't saved yet are deleted.")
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
