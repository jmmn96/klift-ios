import KliftKit
import SwiftUI

struct ExercisePicker: View {
    @Environment(AppModel.self) private var model
    @State private var query = ""
    let onPick: (Exercise) -> Void

    var body: some View {
        let isSearching = !query.trimmingCharacters(in: .whitespaces).isEmpty
        let found = (isSearching ? model.log?.search(query) : model.log?.recentExercises()) ?? []
        List {
            Section(isSearching ? "" : "Recent lifts") {
                ForEach(found) { exercise in
                    Button { onPick(exercise) } label: {
                        LabeledContent(exercise.name, value: exercise.category).contentShape(.rect)
                    }
                    .tint(.primary)
                }
            }
        }
        .overlay {
            if isSearching, found.isEmpty {
                ContentUnavailableView("No exercise called “\(query)”", systemImage: "magnifyingglass",
                                       description: Text("New exercises are added on the web."))
            }
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Find an exercise")
        .autocorrectionDisabled()
        .navigationTitle("Pick an exercise")
        .navigationBarTitleDisplayMode(.inline)
    }
}
