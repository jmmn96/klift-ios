import KliftKit
import SwiftUI

struct NewExerciseView: View {
    @Environment(AppModel.self) private var model
    @State private var new: NewExercise
    let onCreated: (Exercise) -> Void

    init(name: String, onCreated: @escaping (Exercise) -> Void) {
        _new = State(initialValue: NewExercise(name: name))
        self.onCreated = onCreated
    }

    var body: some View {
        Form {
            if let problem = model.problem { Problem(problem) }
            Section {
                TextField("Name", text: $new.name)
                Picker("Equipment", selection: $new.equipment) {
                    ForEach(NewExercise.equipment, id: \.self) { Text(shownEquipment($0).prefix(1).uppercased() + shownEquipment($0).dropFirst()).tag($0) }
                }
                Toggle("One side at a time", isOn: $new.unilateral)
                Toggle("Counted in seconds", isOn: $new.timed)
            } footer: {
                Note { Text("Seconds are for holds, such as a plank. You can't change this later.") }
            }
            MuscleRows(muscles: $new.muscles)
        }
        .disabled(model.isBusy)
        .navigationTitle("New exercise")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Create") { Task { if let made = await model.create(new) { onCreated(made) } } }
                    .disabled(model.isBusy || new.name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .onAppear { model.problem = nil }
    }
}

/// Tap a muscle to make it primary, secondary, or neither.
struct MuscleRows: View {
    @Binding var muscles: WorkedMuscles

    var body: some View {
        Section {
            ForEach(Muscle.allCases) { muscle in
                let role = muscles.isPrimary(muscle) ? String(localized: "Primary") : muscles.isSecondary(muscle) ? String(localized: "Secondary") : ""
                Button { muscles.next(muscle) } label: {
                    LabeledContent(muscle.name) { Text(role).fontWeight(muscles.isPrimary(muscle) ? .semibold : .regular).foregroundStyle(muscles.isPrimary(muscle) ? Color.primary : Color.quiet) }
                }
                .tint(.primary)
            }
        } header: {
            Text("Muscles (optional)")
        } footer: {
            Note {
                Text("Tap once for primary, twice for secondary. Up to 6 of each.")
            }
        }
    }
}

/// Changes the muscles of an exercise or a WOD you made. The built-in ones come from Klift.
struct MusclesView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let name: String
    @State var choice: WorkedMuscles
    let save: (WorkedMuscles) async -> Bool

    var body: some View {
        NavigationStack {
            Form {
                if let problem = model.problem { Problem(problem) }
                MuscleRows(muscles: $choice)
            }
            .disabled(model.isBusy)
            .navigationTitle(name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { Task { if await save(choice) { dismiss() } } }.disabled(model.isBusy) }
            }
        }
        .onAppear { model.problem = nil }
    }
}

/// The primary and secondary muscles as rows, or that there are none.
struct MuscleLines: View {
    let muscles: WorkedMuscles

    var body: some View {
        if muscles.isEmpty { Text("No muscles set") }
        if !muscles.primaryMuscles.isEmpty { LabeledContent("Primary", value: Muscle.names(muscles.primaryMuscles)) }
        if !muscles.secondaryMuscles.isEmpty { LabeledContent("Secondary", value: Muscle.names(muscles.secondaryMuscles)) }
    }
}
