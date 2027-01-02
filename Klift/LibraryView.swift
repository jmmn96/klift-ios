import KliftKit
import SwiftUI

/// What there is to do: exercises, routines and WODs (klift ADR 0037). Lifts are logged in a session (klift ADR 0028).
struct LibraryView: View {
    private enum Shelf: String, CaseIterable, Identifiable {
        case exercises = "Exercises", routines = "Routines", wods = "WODs", stretching = "Stretching"
        var id: String { rawValue }
        var name: String { switch self { case .exercises: String(localized: "Exercises"); case .routines: String(localized: "Routines"); case .wods: String(localized: "WODs"); case .stretching: String(localized: "Stretching") } }
        var prompt: String {
            switch self {
            case .exercises: String(localized: "Snatch, row, hamstrings…")
            case .routines: String(localized: "Find a routine")
            case .wods: String(localized: "Find a WOD")
            case .stretching: String(localized: "Find a stretch")
            }
        }
    }

    @Environment(AppModel.self) private var model
    @State private var shelf = Shelf.exercises
    @State private var query = ""
    @State private var group: String?
    @State private var muscle: MuscleChoice?
    @State private var isCreating = false
    @State private var isSearching = false
    @State private var isChoosingSession = false
    @State private var chosenSession: TrainingSession?
    @State private var stretch: StretchSheet?

    var body: some View {
        List {
            Section {
                // Stretching only with a server that knows it
                Picker("Show", selection: $shelf) { ForEach(Shelf.allCases.filter { $0 != .stretching || model.log?.knowsStretching == true }) { Text($0.name).tag($0) } }.pickerStyle(.segmented)
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
            if let log = model.log {
                switch shelf {
                case .exercises: ExerciseRows(log: log, query: query, group: group, muscle: muscle)
                case .routines: RoutineRows(log: log, query: query) { isChoosingSession = true }
                case .wods: WodRows(log: log, query: query)
                case .stretching: StretchRows(log: log, query: query) { stretch = $0 }
                }
            }
        }
        .searchable(text: $query, isPresented: $isSearching, placement: .navigationBarDrawer(displayMode: .always), prompt: shelf.prompt) // iOS 27 hides it otherwise
        .scrollDismissesKeyboard(.immediately)
        .autocorrectionDisabled()
        .navigationTitle("Library")
        .toolbar {
            ToolbarItemGroup(placement: .topBarLeading) {
                Menu("New", systemImage: "plus") {
                    Button("New exercise", systemImage: "dumbbell") { isCreating = true }
                    Button("New routine", systemImage: "list.bullet.rectangle") { model.routineDraft = RoutineDraft() }
                    if model.log?.routineGroups.isEmpty == false { Button("Suggest a routine", systemImage: "list.bullet.rectangle") { model.isMakingRoutine = true } }
                    Button("Log a class WOD", systemImage: "stopwatch") { model.wodDraft = WodDraft(session: nil, today: calendarDay(.now)) }
                }
                if shelf == .exercises, let all = model.log?.exercises {
                    Menu("Filter", systemImage: group == nil && muscle == nil ? "line.3.horizontal.decrease" : "line.3.horizontal.decrease.circle.fill") {
                        MusclePicker(choice: Binding { muscle } set: { (muscle, group) = ($0, nil) }).pickerStyle(.menu)
                        Picker("Group", selection: Binding { group } set: { (group, muscle) = ($0, nil) }) {
                            Text("All").tag(String?.none)
                            ForEach(ExerciseRows.groups(all), id: \.self) { Text(shownCategory($0)).tag(String?.some($0)) }
                        }
                    }
                }
            }
        }
        .onChange(of: shelf) { (query, isSearching) = ("", false) } // or the keyboard covers half of a small screen
        .sheet(isPresented: $isChoosingSession, onDismiss: { // the editor is a sheet too: only one at a time
            if let session = chosenSession, let log = model.log { model.routineDraft = RoutineDraft(from: session, in: log) }
            chosenSession = nil
        }) { PastSessions { chosenSession = $0 } }
        .modifier(StretchSheets(sheet: $stretch))
        .sheet(isPresented: $isCreating) {
            NavigationStack {
                NewExerciseView(name: "") { _ in isCreating = false }
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { isCreating = false } } }
            }
        }
    }
}

private struct ExerciseRows: View {
    private static let first = ["Snatch", "Clean", "Jerk", "Clean & jerk", "Pull", "Squat", "Deadlift & hinge", "Press", "Pull-up & back", "Single leg"]
    static func groups(_ all: [Exercise]) -> [String] {
        func rank(_ group: String) -> (Int, String) { (first.firstIndex(of: group) ?? first.count, group) }
        return Set(all.map(\.category)).sorted { rank($0) < rank($1) }
    }

    let log: Log
    let query: String
    let group: String?
    let muscle: MuscleChoice?

    var body: some View {
        if query.trimmingCharacters(in: .whitespaces).isEmpty, muscle == nil {
            if group == nil, !log.entries.isEmpty { Section("Recent") { ForEach(log.recentExercises(5)) { row($0) } } }
            ForEach(Self.groups(log.exercises).filter { group == nil || $0 == group }, id: \.self) { name in
                Section(shownCategory(name)) {
                    ForEach(log.exercises.filter { $0.category == name }.sorted { $0.shownName.localizedStandardCompare($1.shownName) == .orderedAscending }) { row($0) }
                }
            }
        } else {
            let found = log.find(query, muscle: muscle)
            ForEach(found.named) { row($0) }
            MuscleSections(found: found) { row($0) }
            if found.isEmpty { ContentUnavailableView.search(text: query).listRowBackground(Color.clear) }
        }
    }

    private func row(_ exercise: Exercise) -> some View {
        let best = log.bests[exercise.id]?.heaviest, muscles = Muscle.names(exercise.primaryMuscles)
        return NavigationLink(value: Route.exercise(exercise.id)) {
            HStack(spacing: 12) {
                LiftPicture(exercise: exercise)
                InfoRow(title: exercise.shownName, detail: muscles.isEmpty ? String(localized: "No muscles set") : muscles, value: best.map { exercise.text($0.weightKg, $0.reps) } ?? "")
            }
        }
    }
}

/// Tap a routine to change it. Start makes a session of it.
private struct RoutineRows: View {
    @Environment(AppModel.self) private var model
    let log: Log
    let query: String
    let onPastSession: () -> Void

    var body: some View {
        let words = query.trimmingCharacters(in: .whitespaces)
        let found = log.routines.filter { words.isEmpty || $0.name.localizedStandardContains(words) }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        Section {
            ForEach(found) { routine in
                HStack {
                    Button { model.routineDraft = RoutineDraft(editing: routine) } label: { InfoRow(title: routine.name, detail: details(routine)) }
                        .tint(.primary)
                        .accessibilityHint("Opens the routine to change it")
                    Button("Start") { Task { await model.start(routine) } }.buttonStyle(.bordered).accessibilityLabel("Start routine \(routine.name)")
                }
                .buttonStyle(.borderless)
            }
            if !log.routineGroups.isEmpty { Button("Suggest a routine", systemImage: "list.bullet.rectangle") { model.isMakingRoutine = true } }
            if !log.sessionsForRoutines(now: model.now).isEmpty { Button("From a past session", systemImage: "clock.arrow.circlepath", action: onPastSession) }
            Button("New routine", systemImage: "plus") { model.routineDraft = RoutineDraft() }
        } footer: {
            if log.routines.isEmpty { Note { Text("A routine is a list of lifts and WODs you do more often.") } }
        }
        .disabled(model.isBusy)
    }

    private func details(_ routine: Routine) -> String {
        let names = routine.items.compactMap { $0.exerciseId.flatMap(log.exercise)?.shownName ?? $0.wodId.flatMap(log.wod)?.name }.joined(separator: ", ")
        return names + (log.lastDone(routine).map { " · \(dayText($0.performedOn))" } ?? "")
    }
}

/// The sessions that aren't a routine yet. A tap opens one in the routine editor.
private struct PastSessions: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let onChoose: (TrainingSession) -> Void

    var body: some View {
        NavigationStack {
            List {
                if let log = model.log {
                    Section {
                        ForEach(log.sessionsForRoutines(now: model.now)) { session in
                            Button { onChoose(session); dismiss() } label: {
                                InfoRow(title: session.name, detail: "\(dayText(session.performedOn)) · \(log.contents(of: session))")
                            }
                            .tint(.primary)
                            .accessibilityHint("Opens it as a new routine")
                        }
                    } footer: {
                        Note { Text("Weights aren't copied: a routine starts from what you did last time.") }
                    }
                }
            }
            .navigationTitle("From a past session")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }
}

private extension Log {
    func contents(of session: TrainingSession) -> String {
        var seen = Set<String>()
        return (entries(in: session.id).map(\.exercise.shownName) + results(in: session.id).compactMap { $0.wodId.flatMap(wod)?.name }).filter { seen.insert($0).inserted }.joined(separator: ", ")
    }
}

/// The named WODs, with your best score. A tap logs one.
private struct WodRows: View {
    @Environment(AppModel.self) private var model
    let log: Log
    let query: String

    var body: some View {
        let found = log.searchWods(query)
        ForEach(WodPicker.groups, id: \.0) { key, name in
            let wods = found.filter { $0.category == key }
            if !wods.isEmpty {
                Section(name) {
                    ForEach(wods) { wod in
                        Button { model.wodDraft = WodDraft(session: nil, today: calendarDay(.now), wod: wod) } label: {
                            InfoRow(title: wod.name, detail: firstLines(wod.description), value: log.bestResults(of: wod.id).first?.shownScore ?? "")
                        }
                        .tint(.primary)
                        .accessibilityHint("Logs it")
                    }
                }
            }
        }
        if found.isEmpty { ContentUnavailableView.search(text: query).listRowBackground(Color.clear) }
    }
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
                    Text("\(shownCategory(exercise.category)) · \(shownEquipment(exercise.equipment).firstUppercased)" + (exercise.unilateral ? " · " + String(localized: "One side at a time") : ""))
                        .foregroundStyle(Color.quiet)
                    MuscleLines(muscles: exercise.muscles)
                    if exercise.custom { Button("Change muscles", systemImage: "pencil") { isEditing = true } }
                }
                LiftDetails(exercise: exercise, last: log.lastTime(id), bests: log.bests[id])
                if log.bests[id] != nil { NavigationLink("Records and progress", value: Route.records(id)) }
            }
            .navigationTitle(exercise.shownName)
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $isEditing) { MusclesView(name: exercise.shownName, choice: exercise.muscles) { await model.setMuscles($0, of: exercise) } }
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
                        board(exercise.text(set.weightKg, set.reps))
                        if let side = set.side { Text(side == .left ? String(localized: "L") : String(localized: "R")) }
                        if let rpe = set.rpe { Text("@\(shown(rpe))").foregroundStyle(Color.quiet) }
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
        if exercise.timed { longest } else { repMaxes }
    }

    /// No 1RM in seconds: the longest hold, and the heaviest one (klift ADR 0052).
    private var longest: some View {
        Section {
            let most = max(bests?.bestRepsBodyweight ?? 0, bests?.repMaxes.map(\.reps).max() ?? 0)
            InfoRow(title: String(localized: "Longest"), detail: most == 0 ? String(localized: "No working set yet") : "", value: most == 0 ? "–" : exercise.count(most))
            if let top = bests?.heaviest { InfoRow(title: String(localized: "Heaviest"), detail: dayText(top.performedOn), value: exercise.text(top.weightKg, top.reps)) }
        }
    }

    private var repMaxes: some View {
        Section {
            ForEach([1, 3], id: \.self) { reps in
                if let best = bests?.best(atLeast: reps) {
                    InfoRow(title: String(localized: "\(reps)RM"), detail: (best.reps > reps ? counted(best.reps, .rep) + " · " : "") + dayText(best.performedOn), value: "\(shown(best.weightKg)) kg")
                } else {
                    InfoRow(title: String(localized: "\(reps)RM"), detail: bests?.bestRepsBodyweight.map { String(localized: "Bodyweight: best \($0) reps") } ?? String(localized: "No working set yet"), value: "–")
                }
            }
        }
    }
}
