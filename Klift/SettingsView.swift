import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @AppStorage("bar") private var bar = 20.0
    @State private var isSigningOut = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Bar", selection: $bar) { ForEach([20.0, 15, 10], id: \.self) { Text("\(Int($0)) kg").tag($0) } }
                } footer: {
                    Text("Used to work out the plates on each side.")
                }
                Section {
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
                    Text("Your log stays on the server. A lift you are still logging is deleted from this iPhone.")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}
