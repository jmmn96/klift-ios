import KliftKit
import SwiftUI

/// Logs a WOD result, or changes one. The rules are in `WodDraft`.
struct WodEditor: View {
    @Environment(AppModel.self) private var model
    @State private var isPicking = false
    @State private var isDiscarding = false
    @State private var isDeleting = false
    @State private var isChoosingMuscles = false
    /// The named WOD whose text had no movement in it.
    @State private var nothingFoundIn: Int?

    var body: some View {
        NavigationStack {
            if let draft = model.wodDraft, let log = model.log {
                form(draft, log)
                    .disabled(model.isBusy)
                    .scrollDismissesKeyboard(.interactively)
                    .navigationTitle(draft.resultId == nil ? "Log a WOD" : "Change result")
                    .navigationBarTitleDisplayMode(.inline)
                    .navigationDestination(isPresented: $isPicking) {
                        WodPicker { wod in
                            model.wodDraft?.choose(wod)
                            isPicking = false
                        }
                    }
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancel") { if draft.isDirty, draft.resultId == nil { isDiscarding = true } else { model.wodDraft = nil } }
                                .confirmationDialog("Throw away this result?", isPresented: $isDiscarding, titleVisibility: .visible) {
                                    Button("Throw away", role: .destructive) { model.wodDraft = nil }
                                    Button("Keep editing", role: .cancel) {}
                                }
                        }
                        ToolbarItem(placement: .confirmationAction) { Button("Save") { Task { await model.saveWod() } }.disabled(model.isBusy) }
                    }
            }
        }
        .interactiveDismissDisabled(model.isBusy || model.wodDraft?.isDirty == true)
        .onAppear { model.problem = nil }
    }

    private func form(_ draft: WodDraft, _ log: Log) -> some View {
        let wod = draft.wodId.flatMap(log.wod)
        // Read a moment after the typing stops. On the form: a row below the screen starts nothing.
        let unread = draft.needsReading && WodReader.isAvailable ? draft.text.trimmed : ""
        return Form {
            if let problem = model.problem { Problem(problem) }
            Section {
                Button { isPicking = true } label: { LabeledContent("Workout", value: wod?.name ?? String(localized: "Class WOD")).foregroundStyle(Color.primary) }
                DatePicker("Date", selection: Binding { calendarDate(draft.day) ?? .now } set: { model.wodDraft?.day = calendarDay($0) }, displayedComponents: .date)
            } footer: {
                Note {
                    if let id = draft.sessionId, let session = log.session(id) { Text("In \(session.name), \(dayText(session.performedOn)). Another date moves it to that day's session.") }
                }
            }
            if let wod {
                Section {
                    if !wod.description.isEmpty { Text(wod.description) }
                    if let cap = wod.timeCapS { LabeledContent("Time cap", value: "\(cap / 60) min") }
                    let best = log.bestResults(of: wod.id)
                    Text(best.isEmpty ? String(localized: "First time logging this one") : String(localized: "Your best: \(best.map { "\($0.scaleName) \($0.shownScore) (\(shortDay($0.performedOn)))" }.joined(separator: ", "))"))
                        .foregroundStyle(Color.quiet)
                }
            } else {
                Section {
                    TextField("Title", text: text(\.title))
                    TextField("Workout as written", text: text(\.text), axis: .vertical).lineLimit(3...10)
                    Picker("Scored by", selection: Binding { draft.type } set: { model.wodDraft?.type = $0 }) { ForEach(ScoreType.allCases) { Text($0.name).tag($0) } }
                    if draft.resultId == nil { Toggle("Save as a named WOD", isOn: Binding { draft.savesAsNamed } set: { model.wodDraft?.savesAsNamed = $0 }) }
                }
            }
            Section("Score") {
                score(draft)
                Picker("Scale", selection: Binding { draft.scale } set: { model.wodDraft?.scale = $0 }) { ForEach(Scale.allCases) { Text($0.name).tag($0) } }
                    .pickerStyle(.segmented)
                number("RPE", "1–10", \.rpe, decimal: true)
            }
            // After the score: above it, the score was below the screen of an iPhone SE
            if let wod {
                if wod.primaryMuscles != nil { // an older server doesn't know them
                    Section("Muscles") {
                        MuscleLines(muscles: wod.muscles)
                        if wod.isCustom { Button("Change muscles", systemImage: "pencil") { isChoosingMuscles = true } }
                        if wod.isCustom, wod.muscles.isEmpty, !wod.description.trimmed.isEmpty, WodReader.isAvailable { fillIn(wod) }
                    }
                    .sheet(isPresented: $isChoosingMuscles) { MusclesView(name: wod.name, choice: wod.muscles) { await model.setMuscles($0, of: wod) } }
                }
            } else {
                classMuscles(draft)
            }
            Section("Notes") { TextField("Scaling, splits, how it felt", text: text(\.notes), axis: .vertical) }
            if draft.resultId != nil {
                Section {
                    Button("Delete result", role: .destructive) { isDeleting = true }
                        .confirmationDialog("Delete this result?", isPresented: $isDeleting, titleVisibility: .visible) {
                            Button("Delete result", role: .destructive) { Task { await model.deleteWod() } }
                        }
                }
            }
        }
        .task(id: unread) {
            guard !unread.isEmpty, (try? await Task.sleep(for: .seconds(1))) != nil else { return }
            await model.readWod()
        }
    }

    /// The muscles of a class WOD: read in its text, and to see and change.
    private func classMuscles(_ draft: WodDraft) -> some View {
        Section {
            if draft.needsReading, model.readingWod == draft.text.trimmed {
                reading
            } else if draft.needsReading, model.unreadableWod == draft.text.trimmed {
                quiet(String(localized: "The model could not read this. Choose the muscles yourself."))
            } else if !draft.isChosenByHand, let read = draft.currentReading {
                quiet(read.moves.isEmpty ? String(localized: "No movements found in the text") : String(localized: "Read: \(read.moves.map(\.label).joined(separator: ", "))"))
                if !read.unknown.isEmpty { quiet(String(localized: "Not recognised: \(read.unknown.joined(separator: ", "))")) }
            }
            NavigationLink {
                Form { MuscleRows(muscles: Binding { model.wodDraft?.muscles ?? WorkedMuscles() } set: { model.wodDraft?.muscles = $0 }) }
                    .navigationTitle("Muscles").navigationBarTitleDisplayMode(.inline)
            } label: {
                let names = Muscle.names(draft.muscles.primaryMuscles + draft.muscles.secondaryMuscles)
                InfoRow(title: String(localized: "Muscles"), detail: names.isEmpty ? String(localized: "Choose them and this WOD counts on the body map") : names)
            }
            if draft.isChosenByHand, !draft.text.trimmed.isEmpty, WodReader.isAvailable {
                Button("Fill in from the workout", systemImage: "text.viewfinder") { model.wodDraft?.forgetChosen() }
            }
        } header: {
            Text("Muscles")
        } footer: {
            if WodReader.isAvailable { Note { Text("Apple's model on this iPhone reads the movements and reps. Check them: it can be wrong.") } }
        }
    }

    @ViewBuilder private func fillIn(_ wod: Wod) -> some View {
        if model.readingWod == wod.description.trimmed {
            reading
        } else {
            Button("Fill in from the workout", systemImage: "text.viewfinder") {
                Task { nothingFoundIn = await model.readMuscles(of: wod) ? nil : wod.id }
            }
            if nothingFoundIn == wod.id { quiet(model.unreadableWod == wod.description.trimmed ? String(localized: "The model could not read this. Choose the muscles yourself.") : String(localized: "No movements found in the text")) }
        }
    }

    private var reading: some View {
        HStack(spacing: 8) {
            ProgressView()
            quiet(String(localized: "Reading your workout…"))
        }
    }

    private func quiet(_ text: String) -> some View { Text(text).font(.subheadline).foregroundStyle(Color.quiet) }

    @ViewBuilder private func score(_ draft: WodDraft) -> some View {
        switch draft.type {
        case .time:
            if draft.isCapped { number(String(localized: "Reps finished"), "180", \.reps) } else {
                number(String(localized: "Minutes"), "4", \.minutes)
                number(String(localized: "Seconds"), "32", \.seconds)
            }
            Toggle("Hit the time cap", isOn: Binding { draft.isCapped } set: { model.wodDraft?.isCapped = $0 })
        case .roundsReps:
            number(String(localized: "Rounds"), "12", \.rounds)
            number(String(localized: "Extra reps"), "7", \.reps)
        case .reps: number(String(localized: "Total reps"), "250", \.reps)
        case .load: number(String(localized: "Load in kg"), "95", \.load, decimal: true)
        case .calories: number(String(localized: "Calories"), "60", \.amount, decimal: true)
        case .distance: number(String(localized: "Metres"), "5000", \.amount, decimal: true)
        }
    }

    private func number(_ label: String, _ hint: String, _ field: WritableKeyPath<WodDraft, String>, decimal: Bool = false) -> some View {
        LabeledContent(label) {
            TextField(hint, text: decimal ? text(field).number : text(field)).keyboardType(decimal ? .decimalPad : .numberPad).multilineTextAlignment(.trailing).monospacedDigit()
        }
    }

    private func text(_ field: WritableKeyPath<WodDraft, String>) -> Binding<String> {
        Binding { model.wodDraft?[keyPath: field] ?? "" } set: { model.wodDraft?[keyPath: field] = $0 }
    }
}

struct WodPicker: View {
    static var groups: [(String, String)] {
        [("girl", String(localized: "The Girls")), ("hero", String(localized: "Hero WODs")), ("benchmark", String(localized: "Benchmarks")), ("custom", String(localized: "Your own"))]
    }

    @Environment(AppModel.self) private var model
    @State private var query = ""
    @State private var isTyping = false
    var namedOnly = false
    let onPick: (Wod?) -> Void

    var body: some View {
        let found = model.log?.searchWods(query) ?? []
        List {
            if query.isEmpty, !namedOnly { Button("Class WOD: type it in", systemImage: "square.and.pencil") { pick(nil) } }
            ForEach(Self.groups, id: \.0) { key, name in
                let wods = found.filter { $0.category == key }
                if !wods.isEmpty {
                    Section(name) {
                        ForEach(wods) { wod in Button { pick(wod) } label: { InfoRow(title: wod.name, detail: firstLines(wod.description)) }.tint(.primary) }
                    }
                }
            }
        }
        .searchable(text: $query, isPresented: $isTyping, placement: .navigationBarDrawer(displayMode: .always), prompt: "Find a WOD")
        .autocorrectionDisabled()
        .navigationTitle("Pick a WOD")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func pick(_ wod: Wod?) {
        isTyping = false // or iOS 27 leaves the search field on the next screen
        onPick(wod)
    }
}

func firstLines(_ text: String) -> String {
    text.split(separator: "\n").prefix(3).joined(separator: " · ").replacingOccurrences(of: ": · ", with: ": ")
}
