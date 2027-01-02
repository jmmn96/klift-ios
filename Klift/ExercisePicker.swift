import KliftKit
import SwiftUI

/// Chooses a muscle or a part of the body, or none.
struct MusclePicker: View {
    @Binding var choice: MuscleChoice?

    var body: some View {
        Picker("Muscle", selection: $choice) {
            Text("Any muscle").tag(MuscleChoice?.none)
            Section { ForEach(MuscleChoice.parts) { Text($0.name).tag(MuscleChoice?.some($0)) } }
            Section { ForEach(MuscleChoice.single) { Text($0.name).tag(MuscleChoice?.some($0)) } }
        }
    }
}

/// What mainly works a muscle, and what also does (klift #123).
struct MuscleSections<Row: View>: View {
    let found: Log.Found
    @ViewBuilder let row: (Exercise) -> Row

    var body: some View {
        if let name = found.choice?.name.lowercased() {
            if !found.main.isEmpty { Section("Mainly \(name)") { ForEach(found.main) { row($0) } } }
            if !found.also.isEmpty { Section("Also works \(name)") { ForEach(found.also) { row($0) } } }
        }
    }
}

struct ExercisePicker: View {
    @Environment(AppModel.self) private var model
    @State private var query = ""
    @State private var muscle: MuscleChoice?
    @State private var isCreating = false
    @State private var isTyping = false
    let onPick: (Exercise) -> Void

    var body: some View {
        let name = query.trimmingCharacters(in: .whitespaces), isSearching = !name.isEmpty || muscle != nil
        let found = model.log?.find(query, muscle: muscle, limit: 30) ?? Log.Found()
        List {
            if found.choice == nil { create(name, found) }
            let named = isSearching ? found.named : model.log?.recentExercises() ?? []
            if !named.isEmpty { Section(isSearching ? "Exercises" : "Recent lifts") { ForEach(named) { row($0) } } }
            MuscleSections(found: found) { row($0) }
            if found.choice != nil { create(name, found) } // someone who types a muscle is looking, not making one
        }
        .navigationDestination(isPresented: $isCreating) {
            NewExerciseView(name: name) { made in
                isCreating = false // before the screen under it changes, or the form stays
                onPick(made)
            }
        }
        .toolbar { ToolbarItem(placement: .primaryAction) { MuscleMenu(choice: $muscle) } }
        .searchable(text: $query, isPresented: $isTyping, placement: .navigationBarDrawer(displayMode: .always), prompt: "Name or muscle")
        .autocorrectionDisabled()
        .navigationTitle("Pick an exercise")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder private func create(_ name: String, _ found: Log.Found) -> some View {
        if !name.isEmpty, !(found.named + found.main + found.also).contains(where: { [$0.name, $0.shownName].contains { $0.compare(name, options: .caseInsensitive) == .orderedSame } }) {
            Section { Button("Create “\(name)”", systemImage: "plus") { isCreating = true } }
        }
    }

    private func row(_ exercise: Exercise) -> some View {
        Button {
            isTyping = false // or iOS 27 leaves the search field on the next screen
            onPick(exercise)
        } label: {
            HStack(spacing: 12) {
                LiftPicture(exercise: exercise)
                LabeledContent(exercise.shownName, value: shownCategory(exercise.category))
            }
            .contentShape(.rect)
        }
        .tint(.primary)
    }
}

private struct MuscleMenu: View {
    @Binding var choice: MuscleChoice?
    var body: some View {
        Menu("Muscle", systemImage: choice == nil ? "line.3.horizontal.decrease" : "line.3.horizontal.decrease.circle.fill") { MusclePicker(choice: $choice) }
    }
}
