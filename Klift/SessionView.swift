import KliftKit
import SwiftUI

/// One session: what was done, and what the plan still has.
struct SessionView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var isEditing = false
    @State private var isDeleting = false
    @State private var isShowingTimer = false
    let id: UUID

    var body: some View {
        if let log = model.log, let session = log.session(id) {
            let entries = log.entries(in: id), results = log.results(in: id), steps = model.steps(of: id)
            List {
                Section {
                    Text(session.when)
                    if !session.notes.isEmpty { Text(session.notes).foregroundStyle(.secondary) }
                    if let problem = model.problem, model.draft == nil { Text(problem).foregroundStyle(.red) }
                }
                if !entries.isEmpty {
                    Section("Lifts") {
                        ForEach(entries) { entry in
                            LiftBoard(exercise: entry.exercise, detail: [entry.effort, entry.notes].filter { !$0.isEmpty }.joined(separator: " · "),
                                      sets: entry.sets.map { ($0.weightKg, $0.reps, $0.isWarmup) }, isDone: true) { _ in model.draft = LiftDraft(editing: entry, in: id) } trailing: {
                                Button("Change \(entry.exercise.name)", systemImage: "pencil") { model.draft = LiftDraft(editing: entry, in: id) }.labelStyle(.iconOnly).buttonStyle(.borderless)
                            }
                        }
                    }
                }
                if !results.isEmpty {
                    Section("WODs") {
                        ForEach(results) { result in
                            Button { model.wodDraft = WodDraft(editing: result) } label: { ResultRow(result: result) }
                                .tint(.primary)
                                .accessibilityHint("Opens the result to change it")
                        }
                    }
                }
                if !steps.isEmpty {
                    Section("Still to do") { ForEach(steps) { StepRow(step: $0, session: session, log: log) } }
                }
                Section {
                    Button("Add lift", systemImage: "plus") { model.draft = LiftDraft(sessionId: id) }.fontWeight(.semibold)
                    Button("Add WOD", systemImage: "plus") { model.wodDraft = WodDraft(session: session, today: calendarDay(.now)) }.fontWeight(.semibold)
                }
                if session.isOpen(at: .now) {
                    Section {
                        Button { Task { if await model.finish(session) { dismiss() } } } label: {
                            Text("Finish session").fontWeight(.semibold).frame(maxWidth: .infinity)
                        }
                        .mainAction()
                    }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
            }
            .disabled(model.isBusy)
            .refreshable { await model.load() }
            .navigationTitle(session.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                Button("Timer", systemImage: "timer") { isShowingTimer = true }
                Menu("More", systemImage: "ellipsis") {
                    Button("Edit session", systemImage: "pencil") { isEditing = true }
                    if !entries.isEmpty, !session.isOpen(at: .now) {
                        Button("Repeat today", systemImage: "arrow.clockwise") { Task { await model.repeatSession(session) } }
                    }
                    if !entries.isEmpty || results.contains(where: { $0.wodId != nil }) {
                        Button("Save as routine", systemImage: "list.bullet.rectangle") { model.routineDraft = RoutineDraft(from: session, in: log) }
                    }
                    Button("Delete session", systemImage: "trash", role: .destructive) { isDeleting = true }
                }
                .disabled(model.isBusy)
            }
            .sheet(isPresented: $isEditing) { SessionForm(session: session) }
            .sheet(isPresented: $isShowingTimer) { TimerView() }
            .alert("Delete \(session.name)?", isPresented: $isDeleting) {
                Button("Cancel", role: .cancel) {}
                Button("Delete", role: .destructive) { Task { if await model.delete(id) { dismiss() } } }
            } message: {
                Text(entries.isEmpty && results.isEmpty ? "Nothing is logged in it."
                    : "This also deletes \([entries.isEmpty ? nil : counted(entries.count, "lift"), results.isEmpty ? nil : counted(results.count, "WOD")].compactMap(\.self).joined(separator: " and ")). It can't be undone.")
            }
        } else {
            ContentUnavailableView("This session is gone", systemImage: "calendar.badge.exclamationmark", description: Text("It was deleted."))
        }
    }
}

private struct StepRow: View {
    @Environment(AppModel.self) private var model
    let step: Plan.Step
    let session: TrainingSession
    let log: Log

    /// Opens logging, on the set that was tapped. That does not mark it as done.
    private func start(_ exercise: Exercise, _ lines: [PlannedSets], at set: Int? = nil) {
        model.draft = LiftDraft(sessionId: session.id)
        model.pick(exercise, planned: lines)
        model.firstSet = set
    }

    var body: some View {
        if case .lift(let id, let lines) = step.item, let exercise = log.exercise(id) {
            LiftBoard(exercise: exercise, detail: log.lastTime(id, before: session).map { "Last time \(dayText($0.performedOn))" } ?? "First time",
                      sets: log.plannedSets(exercise, lines: lines, in: session), isDone: false, onTap: { start(exercise, lines, at: $0) }) {
                Button("Log") { start(exercise, lines) }
                    .buttonStyle(.bordered)
                    .accessibilityLabel("Log \(exercise.name)")
            }
            .swipeActions { Button("Skip") { model.skip(step) } }
        } else if case .wod(let id) = step.item, let wod = log.wod(id) {
            HStack {
                InfoRow(title: wod.name, detail: "WOD · \(firstLines(wod.description))")
                Button("Log") { model.wodDraft = WodDraft(session: session, today: calendarDay(.now), wod: wod) }
                    .buttonStyle(.bordered)
                    .accessibilityLabel("Log \(wod.name)")
            }
            .swipeActions { Button("Skip") { model.skip(step) } }
        }
    }
}

extension Entry {
    /// "RPE 8, 8, 8.5", when any was given.
    var effort: String {
        let rpes = sets.compactMap(\.rpe).map(plain)
        return rpes.isEmpty ? "" : "RPE " + rpes.joined(separator: ", ")
    }
}

struct EntryRow: View {
    let entry: Entry

    var body: some View {
        HStack {
            LiftPicture(exercise: entry.exercise, size: 36)
            InfoRow(title: entry.exercise.name, detail: [entry.summary, entry.notes].filter { !$0.isEmpty }.joined(separator: " · "))
            if entry.topWeight > 0 {
                PlateStack(exercise: entry.exercise, weight: entry.topWeight)
                Text("\(plain(entry.topWeight)) kg").fontWeight(.medium).monospacedDigit()
            }
        }
        .accessibilityElement(children: .combine)
    }
}

struct ResultRow: View {
    let result: WodResult

    var body: some View {
        InfoRow(title: result.title, detail: [result.scaleName, result.notes].filter { !$0.isEmpty }.joined(separator: " · "), value: result.score)
    }
}

/// Changes a session, or adds one for an earlier day.
struct SessionForm: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let session: TrainingSession?
    @State private var day: Date
    @State private var name: String
    @State private var notes: String
    @State private var start: Date?
    @State private var end: Date?

    init(session: TrainingSession?) {
        self.session = session
        _day = State(initialValue: session?.day ?? .now)
        _name = State(initialValue: session?.title ?? "")
        _notes = State(initialValue: session?.notes ?? "")
        _start = State(initialValue: session?.startedAt)
        _end = State(initialValue: session?.endedAt)
    }

    var body: some View {
        NavigationStack {
            Form {
                if let problem = model.problem { Text(problem).foregroundStyle(.red) }
                TextField("Name (optional)", text: $name)
                DatePicker("Date", selection: $day, displayedComponents: .date)
                if session != nil {
                    Section("Times") {
                        time("Started", $start)
                        time("Finished", $end)
                    }
                    Section("Notes") { TextField("Optional", text: $notes, axis: .vertical) }
                }
            }
            .navigationTitle(session == nil ? "Add a past session" : "Edit session")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(session == nil ? "Add" : "Save") { Task { await save() } }.disabled(model.isBusy) }
            }
        }
    }

    @ViewBuilder private func time(_ label: String, _ value: Binding<Date?>) -> some View {
        Toggle(label, isOn: Binding { value.wrappedValue != nil } set: { value.wrappedValue = $0 ? .now : nil })
        if let date = value.wrappedValue {
            DatePicker("\(label) at", selection: Binding { date } set: { value.wrappedValue = $0 }, displayedComponents: .hourAndMinute)
        }
    }

    private func save() async {
        guard let session else {
            await model.startSession(title: name, on: calendarDay(day))
            if model.problem == nil { dismiss() }
            return
        }
        let started = start.map(onDay)
        var ended = end.map(onDay)
        if let from = started, let to = ended, to < from { ended = Calendar.current.date(byAdding: .day, value: 1, to: to) } // finished after midnight
        let body = API.SessionBody(performedOn: calendarDay(day), title: name, notes: notes, startedAt: started, endedAt: ended)
        if await model.update(session.id, body) { dismiss() }
    }

    /// The picker changes hours and minutes only: put them on the session's day.
    private func onDay(_ time: Date) -> Date {
        let clock = Calendar.current.dateComponents([.hour, .minute, .second], from: time)
        return Calendar.current.date(bySettingHour: clock.hour ?? 0, minute: clock.minute ?? 0, second: clock.second ?? 0, of: day) ?? time
    }
}
