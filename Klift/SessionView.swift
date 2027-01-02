import KliftKit
import SwiftUI

/// One session: what was done, and what the plan still has.
struct SessionView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var isEditing = false
    @State private var isDeleting = false
    @State private var isShowingTimer = false
    @State private var isAskingToFinish = false
    @State private var isAddingLift = false
    @State private var isAskingLook = false
    let id: UUID

    var body: some View {
        if let log = model.log, let session = log.session(id) {
            let entries = log.entries(in: id), results = log.results(in: id), isOpen = session.isOpen(at: model.now)
            let sheet = isOpen && model.sheet?.sessionId == id ? model.sheet : nil
            // A forgotten session is asked about as the list does it, whatever view you chose
            let isOneAtATime = model.me.sessionLook == .oneAtATime && model.forgotten(session) == nil
            Group {
                if let sheet, isOneAtATime {
                    OneAtATime(session: session, log: log, sheet: sheet, isAdding: $isAddingLift, onFinish: { finish(session, at: $0) })
                } else if let sheet {
                    LiveSession(session: session, log: log, sheet: sheet, onFinish: { finish(session, at: $0) }, onEdit: { isEditing = true }, onDelete: { isDeleting = true })
                } else {
                    closed(session, entries, results).disabled(model.isBusy)
                }
            }
            .refreshable { await model.load() }
            .navigationTitle(session.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                Button("Timer", systemImage: "timer") { isShowingTimer = true }
                Menu("More", systemImage: "ellipsis") {
                    if sheet != nil, model.forgotten(session) == nil {
                        // The same choice as in Settings, for every session
                        Button(isOneAtATime ? "Whole list" : "One at a time", systemImage: isOneAtATime ? "list.bullet" : "1.square") { model.me.sessionLook = isOneAtATime ? .list : .oneAtATime }
                        if isOneAtATime {
                            Button("Add lift", systemImage: "plus") { isAddingLift = true }
                            Button("Add WOD", systemImage: "plus") { model.wodDraft = WodDraft(session: session, today: calendarDay(.now)) }.disabled(model.isBusy)
                        }
                    }
                    Button("Edit session", systemImage: "pencil") { isEditing = true }.disabled(model.isBusy)
                    if !entries.isEmpty, !isOpen {
                        Button("Repeat today", systemImage: "arrow.clockwise") { Task { await model.repeatSession(session) } }
                    }
                    if !entries.isEmpty || results.contains(where: { $0.wodId != nil }) {
                        Button("Save as routine", systemImage: "list.bullet.rectangle") { model.routineDraft = RoutineDraft(from: session, in: log) }
                    }
                    Button("Delete session", systemImage: "trash", role: .destructive) { isDeleting = true }
                }
                .disabled(!isOpen && model.isBusy)
                }
                if let sheet, model.forgotten(session) == nil {
                    if #available(iOS 26, *) { ToolbarSpacer(.fixed, placement: .topBarTrailing) }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Finish") { if sheet.setsNotDone > 0 { isAskingToFinish = true } else { finish(session, at: .now) } }
                            .confirmationDialog(sheet.setsNotDone == 1 ? String(localized: "\(counted(sheet.setsNotDone, .set)) is not done. Finish anyway?")
                                : String(localized: "\(counted(sheet.setsNotDone, .set)) are not done. Finish anyway?"), isPresented: $isAskingToFinish, titleVisibility: .visible) {
                                Button("Finish anyway") { finish(session, at: .now) }
                            }
                    }
                }
            }
            .sheet(isPresented: $isEditing) { SessionForm(session: session) }
            .sheet(isPresented: $isShowingTimer) { TimerView() }
            .modifier(DeleteSessionAlert(session: session, isPresented: $isDeleting) { dismiss() })
            // Once, at the first open session, and never on top of something else
            .task(id: sheet != nil && model.forgotten(session) == nil && asksLook) {
                guard sheet != nil, model.forgotten(session) == nil, asksLook else { return }
                try? await Task.sleep(for: .seconds(0.6)) // a sheet that started the session slides away first
                if !Task.isCancelled { isAskingLook = true }
            }
            // Swiped away is the list, and it isn't asked again
            .sheet(isPresented: $isAskingLook, onDismiss: { if model.isSignedIn == true, model.me.sessionLook == nil { model.me.sessionLook = .list } }) {
                SessionLookQuestion { look in
                    model.me.sessionLook = look
                    isAskingLook = false
                }
            }
        } else {
            ContentUnavailableView("This session is gone", systemImage: "calendar.badge.exclamationmark", description: Text("It was deleted."))
        }
    }

    /// You weren't asked yet, and nothing else is open.
    private var asksLook: Bool {
        model.me.sessionLook == nil && model.draft == nil && model.wodDraft == nil && model.routineDraft == nil && model.runDraft == nil && model.activityDraft == nil
            && model.summary == nil && model.celebration == nil && !model.isMakingRoutine && model.changingPlan == nil && model.liftingDay == nil
            && model.stretchClock == nil && model.stretchToSee == nil && model.measuring == nil && !isEditing && !isDeleting && !isShowingTimer && !isAskingToFinish
    }

    private func finish(_ session: TrainingSession, at end: Date) {
        if model.finish(session, at: end) { dismiss() } // else a lift has to be put right first
    }

    private func closed(_ session: TrainingSession, _ entries: [Entry], _ results: [WodResult]) -> some View {
        let summary = model.log.flatMap { SessionSummary(id, in: $0) }
        return Page(isTitleInTop: true) {
            Section {
                UnsentNote(session: id)
                if !session.notes.isEmpty { Text(session.notes).foregroundStyle(Color.quiet) }
                if let problem = model.problem, model.draft == nil { Problem(problem) }
            }
            if !entries.isEmpty { Section(titled: String(localized: "Lifts")) { ForEach(entries) { DoneLift(entry: $0) } } }
            if !results.isEmpty { Section(titled: String(localized: "WODs")) { ForEach(results) { DoneWod(result: $0) } } }
            let isNew = model.log?.canBecomeRoutine(id) == true
            if !entries.isEmpty || isNew {
                Section {
                    if !entries.isEmpty { Button("Repeat today", systemImage: "arrow.clockwise") { Task { await model.repeatSession(session) } }.fontWeight(.semibold) }
                    if isNew, let log = model.log { Button("Save as routine", systemImage: "list.bullet.rectangle") { model.routineDraft = RoutineDraft(from: session, in: log) }.fontWeight(.semibold) }
                }
            }
            Section {
                Button("Add lift", systemImage: "plus") { model.addPastLift(to: id) }.fontWeight(.semibold)
                Button("Add WOD", systemImage: "plus") { model.wodDraft = WodDraft(session: session, today: calendarDay(.now)) }.fontWeight(.semibold)
            }
        } top: {
            VStack(alignment: .leading, spacing: 6) {
                Text(session.name).font(.system(.largeTitle, weight: .bold).width(.condensed)).accessibilityAddTraits(.isHeader)
                Text(session.when).foregroundStyle(Color.quietOnDark)
                if let summary {
                    Figures(items: [("Lifts", summary.lifts), ("Sets", summary.sets), ("WODs", summary.wods)].filter { $0.1 > 0 }.map { ($0.0, "\($0.1)") }).padding(.top, 10)
                }
            }
        }
    }
}

extension Entry {
    /// "RPE 8, 8, 8.5", when any was given.
    var effort: String {
        let rpes = sets.compactMap(\.rpe).map { shown($0) }
        return rpes.isEmpty ? "" : "RPE " + rpes.joined(separator: Language.current == .spanish ? " · " : ", ") // a comma is the decimal mark there
    }
}

struct EntryRow: View {
    let entry: Entry

    var body: some View {
        HStack {
            LiftPicture(exercise: entry.exercise, size: 36)
            InfoRow(title: entry.exercise.shownName, detail: [entry.summary, entry.notes].filter { !$0.isEmpty }.joined(separator: " · "))
            if entry.topWeight > 0 {
                PlateStack(exercise: entry.exercise, weight: entry.topWeight)
                board("\(shown(entry.topWeight)) kg")
            }
        }
        .accessibilityElement(children: .combine)
    }
}

struct ResultRow: View {
    let result: WodResult

    var body: some View {
        InfoRow(title: result.title, detail: [result.scaleName, result.notes].filter { !$0.isEmpty }.joined(separator: " · "), value: result.shownScore)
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
            CardForm {
                if let problem = model.problem { Problem(problem) }
                TextField("Name (optional)", text: $name)
                DatePicker("Date", selection: $day, displayedComponents: .date)
                if session != nil {
                    Section(titled: String(localized: "Times")) {
                        time(String(localized: "Started"), $start)
                        time(String(localized: "Finished"), $end)
                    }
                    Section(titled: String(localized: "Notes")) { TextField("Optional", text: $notes, axis: .vertical) }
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
