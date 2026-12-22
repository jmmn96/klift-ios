import KliftKit
import SwiftUI

struct ExercisePicker: View {
    @Environment(AppModel.self) private var model
    @State private var query = ""
    @State private var isCreating = false
    let onPick: (Exercise) -> Void

    var body: some View {
        let name = query.trimmingCharacters(in: .whitespaces), isSearching = !name.isEmpty
        let found = (isSearching ? model.log?.search(query) : model.log?.recentExercises()) ?? []
        List {
            if isSearching, !found.contains(where: { $0.name.compare(name, options: .caseInsensitive) == .orderedSame }) {
                Section { Button("Create “\(name)”", systemImage: "plus") { isCreating = true } }
            }
            Section(isSearching ? (found.isEmpty ? "" : "Exercises") : "Recent lifts") {
                ForEach(found) { exercise in
                    Button { onPick(exercise) } label: {
                        HStack(spacing: 12) {
                            LiftPicture(exercise: exercise)
                            LabeledContent(exercise.name, value: exercise.category)
                        }
                        .contentShape(.rect)
                    }
                    .tint(.primary)
                }
            }
        }
        .navigationDestination(isPresented: $isCreating) {
            NewExerciseView(name: name) { made in
                isCreating = false // before the screen under it changes, or the form stays
                onPick(made)
            }
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Find an exercise")
        .autocorrectionDisabled()
        .navigationTitle("Pick an exercise")
        .navigationBarTitleDisplayMode(.inline)
    }
}
