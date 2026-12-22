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
            if let problem = model.problem { Text(problem).foregroundStyle(.red) }
            Section {
                TextField("Name", text: $new.name)
                Picker("Equipment", selection: $new.equipment) {
                    ForEach(NewExercise.equipment, id: \.self) { Text($0.replacingOccurrences(of: "_", with: " ").capitalized).tag($0) }
                }
                Toggle("One side at a time", isOn: $new.unilateral)
            }
            MuscleRows(new: $new)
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
private struct MuscleRows: View {
    @Binding var new: NewExercise

    var body: some View {
        Section {
            ForEach(Muscle.allCases) { muscle in
                let role = new.isPrimary(muscle) ? "Primary" : new.isSecondary(muscle) ? "Secondary" : ""
                Button { new.next(muscle) } label: {
                    LabeledContent(muscle.name) { Text(role).fontWeight(new.isPrimary(muscle) ? .semibold : .regular).foregroundStyle(new.isPrimary(muscle) ? Color.kliftRed : .secondary) }
                }
                .tint(.primary)
            }
        } header: {
            Text("Muscles (optional)")
        } footer: {
            Text("Tap once for primary, twice for secondary. Up to 6 of each. They count on the body map.")
        }
    }
}

/// Changes the muscles of an exercise you made. The built-in ones come from Klift.
struct MusclesView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var choice: NewExercise
    private let exercise: Exercise

    init(exercise: Exercise) {
        self.exercise = exercise
        _choice = State(initialValue: NewExercise(exercise))
    }

    var body: some View {
        NavigationStack {
            Form {
                if let problem = model.problem { Text(problem).foregroundStyle(.red) }
                MuscleRows(new: $choice)
            }
            .disabled(model.isBusy)
            .navigationTitle(exercise.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { Task { if await model.setMuscles(choice, of: exercise.id) { dismiss() } } }.disabled(model.isBusy) }
            }
        }
        .onAppear { model.problem = nil }
    }
}
