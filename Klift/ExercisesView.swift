import KliftKit
import SwiftUI

/// Every exercise, to look at. Lifts are logged in a session (klift ADR 0028).
struct ExercisesView: View {
    private static let first = ["Snatch", "Clean", "Jerk", "Clean & jerk", "Pull", "Squat", "Deadlift & hinge", "Press", "Pull-up & back", "Single leg"]

    @Environment(AppModel.self) private var model
    @State private var query = ""
    @State private var group: String?

    var body: some View {
        let all = model.log?.exercises ?? [], groups = Set(all.map(\.category)).sorted { rank($0) < rank($1) }
        List {
            if query.trimmingCharacters(in: .whitespaces).isEmpty {
                ForEach(groups.filter { group == nil || $0 == group }, id: \.self) { name in
                    Section(name) {
                        ForEach(all.filter { $0.category == name }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }) { row($0) }
                    }
                }
            } else {
                ForEach(model.log?.search(query, limit: .max) ?? []) { row($0) }
            }
        }
        .overlay { if !query.isEmpty, model.log?.search(query).isEmpty == true { ContentUnavailableView.search(text: query) } }
        .searchable(text: $query, prompt: "Snatch, OHS, row…")
        .autocorrectionDisabled()
        .navigationTitle(group ?? "Exercises")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Menu("Group", systemImage: group == nil ? "line.3.horizontal.decrease" : "line.3.horizontal.decrease.circle.fill") {
                    Picker("Group", selection: $group) {
                        Text("All").tag(String?.none)
                        ForEach(groups, id: \.self) { Text($0).tag(String?.some($0)) }
                    }
                }
            }
        }
    }

    private func row(_ exercise: Exercise) -> some View {
        let best = model.log?.bests[exercise.id]?.heaviest, muscles = Muscle.names(exercise.primaryMuscles)
        return NavigationLink(value: Route.exercise(exercise.id)) {
            HStack(spacing: 12) {
                LiftPicture(exercise: exercise)
                InfoRow(title: exercise.name, detail: muscles.isEmpty ? "No muscles set" : muscles, value: best.map { "\(plain($0.weightKg)) kg × \($0.reps)" } ?? "")
            }
        }
    }

    private func rank(_ group: String) -> (Int, String) { (Self.first.firstIndex(of: group) ?? Self.first.count, group) }
}

struct ExerciseView: View {
    @Environment(AppModel.self) private var model
    @State private var isEditing = false
    let id: Int

    var body: some View {
        if let log = model.log, let exercise = log.exercise(id) {
            List {
                Section { MoveView(exercise: exercise) }.listRowBackground(Color.rubber).listRowInsets(EdgeInsets())
                Section {
                    Text("\(exercise.category) · \(exercise.equipment.replacingOccurrences(of: "_", with: " ").capitalized)" + (exercise.unilateral ? " · One side at a time" : ""))
                        .foregroundStyle(Color.quiet)
                    if exercise.primaryMuscles.isEmpty, exercise.secondaryMuscles.isEmpty { Text("No muscles set") }
                    if !exercise.primaryMuscles.isEmpty { LabeledContent("Primary", value: Muscle.names(exercise.primaryMuscles)) }
                    if !exercise.secondaryMuscles.isEmpty { LabeledContent("Secondary", value: Muscle.names(exercise.secondaryMuscles)) }
                    if exercise.custom { Button("Change muscles", systemImage: "pencil") { isEditing = true } }
                }
                LiftDetails(exercise: exercise, last: log.lastTime(id), bests: log.bests[id])
                if log.bests[id] != nil { NavigationLink("Records", value: Route.records(id)) }
            }
            .navigationTitle(exercise.name)
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $isEditing) { MusclesView(exercise: exercise) }
        } else {
            ContentUnavailableView("That exercise no longer exists", systemImage: "dumbbell")
        }
    }
}

/// Last time's sets, and the real 1RM and 3RM: the heaviest working set of at least that many reps.
struct LiftDetails: View {
    let exercise: Exercise
    let last: Entry?
    let bests: Bests?

    var body: some View {
        Section("Last time") {
            if let last {
                Text(dayText(last.performedOn)).foregroundStyle(Color.quiet)
                ForEach(Array(last.sets.enumerated()), id: \.offset) { index, set in
                    HStack {
                        Text("\(index + 1)").foregroundStyle(Color.quiet).frame(width: 24, alignment: .leading)
                        board(set.weightKg > 0 ? "\(plain(set.weightKg)) kg × \(set.reps)" : "\(set.reps) reps")
                        if let side = set.side { Text(side.rawValue) }
                        if let rpe = set.rpe { Text("@\(plain(rpe))").foregroundStyle(Color.quiet) }
                        Spacer()
                        if set.isWarmup { Text("Warm-up").font(.footnote).foregroundStyle(Color.quiet) }
                    }
                    .monospacedDigit()
                }
                if !last.notes.isEmpty { Text(last.notes).foregroundStyle(Color.quiet) }
            } else {
                Text("Nothing logged before this").foregroundStyle(Color.quiet)
            }
        }
        Section {
            ForEach([1, 3], id: \.self) { reps in
                if let best = bests?.best(atLeast: reps) {
                    InfoRow(title: "\(reps)RM", detail: (best.reps > reps ? "\(best.reps) reps · " : "") + dayText(best.performedOn), value: "\(plain(best.weightKg)) kg")
                } else {
                    InfoRow(title: "\(reps)RM", detail: bests?.bestRepsBodyweight.map { "Bodyweight: best \($0) reps" } ?? "No working set yet", value: "–")
                }
            }
        }
    }
}
