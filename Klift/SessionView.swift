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
            let entries = log.entries(in: id), results = log.results(in: id), isOpen = session.isOpen(at: model.now)
            Group {
                if isOpen { LiveSession(session: session, log: log, onFinish: { finish(session, at: $0) }, onEdit: { isEditing = true }, onDelete: { isDeleting = true }) } else { closed(session, entries, results) }
            }
            .disabled(model.isBusy)
            .refreshable { await model.load() }
            .navigationTitle(session.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                Button("Timer", systemImage: "timer") { isShowingTimer = true }
                Menu("More", systemImage: "ellipsis") {
                    Button("Edit session", systemImage: "pencil") { isEditing = true }
                    if !entries.isEmpty, !isOpen {
                        Button("Repeat today", systemImage: "arrow.clockwise") { Task { await model.repeatSession(session) } }
                    }
                    if !entries.isEmpty || results.contains(where: { $0.wodId != nil }) {
                        Button("Save as routine", systemImage: "list.bullet.rectangle") { model.routineDraft = RoutineDraft(from: session, in: log) }
                    }
                    Button("Delete session", systemImage: "trash", role: .destructive) { isDeleting = true }
                }
                .disabled(model.isBusy)
                }
                if isOpen, model.canFinishInBar(session) {
                    if #available(iOS 26, *) { ToolbarSpacer(.fixed, placement: .topBarTrailing) }
                    ToolbarItem(placement: .topBarTrailing) { Button("Finish") { finish(session, at: .now) }.disabled(model.isBusy).accessibilityLabel("Finish session") }
                }
            }
            .sheet(isPresented: $isEditing) { SessionForm(session: session) }
            .sheet(isPresented: $isShowingTimer) { TimerView() }
            .modifier(DeleteSessionAlert(session: session, isPresented: $isDeleting) { dismiss() })
        } else {
            ContentUnavailableView("This session is gone", systemImage: "calendar.badge.exclamationmark", description: Text("It was deleted."))
        }
    }

    private func finish(_ session: TrainingSession, at end: Date) {
        let waits = model.hasLiftAside(in: id) // then that lift opens first
        model.finish(session, at: end)
        if !waits { dismiss() }
    }

    private func closed(_ session: TrainingSession, _ entries: [Entry], _ results: [WodResult]) -> some View {
        List {
            Section {
                Text(session.when)
                UnsentNote(session: id)
                if !session.notes.isEmpty { Text(session.notes).foregroundStyle(Color.quiet) }
                if let problem = model.problem, model.draft == nil { Problem(problem) }
                if model.hasLiftAside(in: id), let name = model.draft?.exercise?.name { Button("Back to \(name)", systemImage: "arrow.uturn.backward") { model.isLiftAside = false }.fontWeight(.semibold) }
            }
            if !entries.isEmpty { Section("Lifts") { ForEach(entries) { DoneLift(entry: $0) } } }
            if !results.isEmpty { Section("WODs") { ForEach(results) { DoneWod(result: $0) } } }
            let isNew = model.log?.canBecomeRoutine(id) == true
            if !entries.isEmpty || isNew {
                Section {
                    if !entries.isEmpty { Button("Repeat today", systemImage: "arrow.clockwise") { Task { await model.repeatSession(session) } }.fontWeight(.semibold) }
                    if isNew, let log = model.log { Button("Save as routine", systemImage: "list.bullet.rectangle") { model.routineDraft = RoutineDraft(from: session, in: log) }.fontWeight(.semibold) }
                }
            }
            Section {
                Button("Add lift", systemImage: "plus") { model.open(LiftDraft(sessionId: id)) }.fontWeight(.semibold)
                Button("Add WOD", systemImage: "plus") { model.wodDraft = WodDraft(session: session, today: calendarDay(.now)) }.fontWeight(.semibold)
            }
        }
    }
}

/// Something the plan of an open session still has. The main button opens the next one, so that row needs no button.
struct StepRow: View {
    @Environment(AppModel.self) private var model
    let step: Plan.Step
    let session: TrainingSession
    let log: Log
    let isNext: Bool

    var body: some View {
        Group {
            if case .lift(let id, let lines) = step.item, let exercise = log.exercise(id) {
                let waiting = isWaiting ? model.draft : nil
                let filled = waiting ?? log.planned(exercise, lines: lines, in: session)
                LiftBoard(exercise: exercise, detail: [log.source(of: filled, before: session).map { "Last time \(dayText($0.performedOn))" } ?? "First time", filled.stepToShow?.text ?? ""].filter { !$0.isEmpty }.joined(separator: " · "),
                          sets: filled.numbers, isDone: false, current: waiting.map { ($0.next?.number ?? 0) - 1 } ?? (isNext ? 0 : nil), ticked: Set(waiting?.sets.indices.filter { waiting?.sets[$0].isDone == true } ?? []), onTap: { model.begin(step, in: session, at: $0) }) { log(exercise.name) }
            } else if case .wod(let id) = step.item, let wod = log.wod(id) {
                HStack {
                    InfoRow(title: wod.name, detail: "WOD · \(firstLines(wod.description))")
                    log(wod.name)
                }
            }
        }
        .swipeActions { Button("Skip") { model.skip(step) } }
        .disabled(model.hasLiftAside(in: session.id) && !isWaiting) // one lift at a time: "Back to…" is the main button
    }

    /// The lift you left for a moment, with its ticked sets.
    private var isWaiting: Bool { if case .lift(let id, _) = step.item { isNext && model.hasLiftAside(in: session.id) && model.draft?.exercise?.id == id } else { false } }

    @ViewBuilder private func log(_ name: String) -> some View {
        if !isNext { Button("Log") { model.begin(step, in: session) }.buttonStyle(.bordered).accessibilityLabel("Log \(name)") }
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
                board("\(plain(entry.topWeight)) kg")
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
                if let problem = model.problem { Problem(problem) }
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
