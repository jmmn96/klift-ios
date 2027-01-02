import KliftKit
import SwiftUI

/// An open session (klift ADR 0069): one list, with every lift and its sets. You tick them in the order you like. Nothing here waits for the server.
struct LiveSession: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @AppStorage("bar") private var bar = 20.0
    @FocusState private var focus: SetSpot?
    @State private var isAdding = false
    let session: TrainingSession
    let log: Log
    let sheet: SessionSheet
    let onFinish: (Date) -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void

    var body: some View {
        let results = log.results(in: session.id), wods = model.steps(of: session.id).filter { if case .wod = $0.item { true } else { false } }
        let forgotten = model.forgotten(session)
        ScrollViewReader { scroll in
            List {
                Section {
                    if let forgotten { question(forgotten) } else { header }
                    if !session.notes.isEmpty { Text(session.notes).foregroundStyle(Color.quiet) }
                    if let problem = model.problem, model.draft == nil { Problem(problem) }
                }
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: 2, leading: 4, bottom: 2, trailing: 4))
                ForEach(sheet.lifts) { lift in
                    LiftSection(lift: lift, session: session, isAt: sheet.touched == lift.id, isFlagged: model.flagged == lift.id, focus: $focus)
                }
                if !results.isEmpty || !wods.isEmpty {
                    Section("WODs") {
                        ForEach(results) { DoneWod(result: $0) }
                        ForEach(wods) { WodStep(step: $0, session: session, log: log) }
                    }
                }
                Section {
                    if forgotten == nil {
                        Button("Add lift", systemImage: "plus") {
                            focus = nil
                            isAdding = true
                        }
                        .fontWeight(.semibold)
                        Button("Add WOD", systemImage: "plus") { model.wodDraft = WodDraft(session: session, today: calendarDay(.now)) }
                            .fontWeight(.semibold)
                            .disabled(model.isBusy)
                    }
                    // Last: it comes a moment after a tick, and no row may move then
                    UnsentNote(session: session.id)
                }
            }
            .listSectionSpacing(16)
            .contentMargins(.top, 8, for: .scrollContent)
            .scrollDismissesKeyboard(.interactively)
            // A lift is done: the next one comes to the top. Nothing else moves the list
            .onChange(of: sheet.lifts.filter(\.isComplete).map(\.id)) { old, new in
                guard let done = new.first(where: { !old.contains($0) }), let next = sheet.unfinished(after: done) else { return }
                show(next, in: scroll)
            }
            .onChange(of: model.flagged, initial: true) { _, lift in if let lift { show(lift, in: scroll) } }
            .onChange(of: focus?.set) { _, set in
                if let set { withAnimation { scroll.scrollTo(set, anchor: .center) } }
            }
            .safeAreaInset(edge: .bottom) { if focus == nil { bottom(forgotten == nil) } } // the keyboard has its own bar
            .sheet(isPresented: $isAdding) {
                ExerciseChoice { exercise in
                    if let lift = model.addLift(exercise) {
                        Task {
                            try? await Task.sleep(for: .seconds(0.5)) // the sheet slides away first
                            show(lift, in: scroll)
                        }
                    }
                }
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                if let focus, focus.field == .weight, let lift = sheet.lifts.first(where: { $0.draft.sets.contains { $0.id == focus.set } }) {
                    let step = lift.draft.exercise?.step ?? 2.5
                    Button("−\(shown(step))") { model.edit(lift.id) { $0.nudge(focus.set, by: -step, bar: bar) } }.accessibilityLabel("\(shown(step)) kg less")
                    Button("+\(shown(step))") { model.edit(lift.id) { $0.nudge(focus.set, by: step, bar: bar) } }.accessibilityLabel("\(shown(step)) kg more")
                }
                Spacer()
                RestCount()
                Button("Done") { focus = nil }
            }
        }
        .toolbar(.hidden, for: .tabBar) // nothing here but the session; Back leads to the tabs
    }

    private func show(_ lift: UUID, in scroll: ScrollViewProxy) {
        withAnimation(reducesMotion ? nil : .default) { scroll.scrollTo(lift, anchor: .top) }
    }

    /// The time and how far you are, in one line.
    private var header: some View {
        let progress = sheet.progress
        return HStack(alignment: .firstTextBaseline) {
            if let started = session.startedAt {
                SessionClock(started: started).font(.system(.title, weight: .semibold).width(.condensed))
            }
            Spacer(minLength: 12)
            Text("\(progress.done) of \(counted(progress.planned, .set))").font(.headline).monospacedDigit()
                .accessibilityLabel("\(progress.done) of \(progress.planned) sets done")
        }
    }

    /// On its own dark ground: the buttons are made for one.
    private func question(_ forgotten: Forgotten) -> some View {
        let isEmpty = log.entries(in: session.id).isEmpty && log.results(in: session.id).isEmpty
        return VStack(alignment: .leading, spacing: 10) {
            Text("Still training?").font(.title.weight(.bold)).accessibilityAddTraits(.isHeader)
            Text(forgotten.reason(session, isEmpty: isEmpty, now: model.now)).foregroundStyle(Color.quietOnDark)
            ForgottenButtons(session: session, forgotten: forgotten, isEmpty: isEmpty, onFinish: onFinish, onEdit: onEdit, onDelete: onDelete)
        }
        .foregroundStyle(.white)
        .padding(16)
        .background(Color.rubber, in: .rect(cornerRadius: 20))
        .environment(\.colorScheme, .dark)
        .buttonStyle(.borderless) // or a tap on the row presses all of them
    }

    /// The running rest, and finishing once every set is done.
    @ViewBuilder private func bottom(_ isGoingOn: Bool) -> some View {
        let isDone = isGoingOn && sheet.current == nil && !sheet.lifts.isEmpty && !model.steps(of: session.id).contains { if case .wod = $0.item { true } else { false } }
        if RestClock.shared.timer != nil || isDone {
            VStack(spacing: 10) {
                if RestClock.shared.timer != nil { RestBar().background(Color(.tertiarySystemFill), in: .capsule) }
                if isDone {
                    Button { onFinish(.now) } label: { Text("Finish session").font(.title3.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity, minHeight: 40) }
                        .mainAction()
                }
            }
            .padding(.horizontal, 20).padding(.vertical, 8)
            .background(.bar)
        }
    }
}

/// One lift of the open session: what it is, what you did last time, and its sets. A view of its own, so that typing in one lift doesn't draw them all again.
private struct LiftSection: View {
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(AppModel.self) private var model
    @AppStorage("bar") private var bar = 20.0
    @State private var extra: LiftExtra?
    @State private var isRemoving = false
    let lift: SessionSheet.Lift
    let session: TrainingSession
    /// The one you are ticking or typing in: what is missing shows once you leave it.
    let isAt: Bool
    let isFlagged: Bool
    let focus: FocusState<SetSpot?>.Binding

    private var draft: LiftDraft { lift.draft }

    var body: some View {
        if let exercise = draft.exercise {
            Section {
                heading(exercise).id(lift.id)
                if exercise.isBarbell { load(exercise) }
                if !draft.notes.isEmpty {
                    Button { extra = .note } label: { Text(draft.notes).foregroundStyle(Color.quiet).frame(maxWidth: .infinity, alignment: .leading) }
                        .buttonStyle(.borderless)
                        .accessibilityHint("Changes the note")
                }
                ForEach(Array(draft.sets.enumerated()), id: \.element.id) { index, set in
                    row(index + 1, set, exercise)
                        .id(set.id)
                        .swipeActions { Button("Remove", role: .destructive) { model.edit(lift.id) { $0.remove(set.id) } } }
                    if lift.record == set.id { record }
                }
                if let problem = draft.problem, isFlagged || !isAt || draft.sets.contains(where: \.isDone) { Problem(problem).font(.callout) }
                Button("Add set", systemImage: "plus") { model.addSet(to: lift.id) }
                    .accessibilityIdentifier("Add set \(exercise.name)") // not shown
            }
        }
    }

    private func row(_ number: Int, _ set: DraftSet, _ exercise: Exercise) -> some View {
        SetRow(number: number, set: set, exercise: exercise, focus: focus,
               text: { field in model.sheet?.lift(lift.id)?.draft.sets.first { $0.id == set.id }?[field] ?? "" },
               onType: { text, field in model.edit(lift.id) { $0.type(text, in: field, of: set.id) } },
               onToggle: { model.toggleDone(set, number: number, of: lift.id) },
               onSide: { model.edit(lift.id) { $0.nextSide(set.id) } },
               onWarmup: { model.edit(lift.id) { $0.toggleWarmup(set.id) } })
    }

    private func heading(_ exercise: Exercise) -> some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                about(exercise)
                // Keeps its line once it is done: nothing moves when a set is ticked
                if let step = draft.suggestedStep {
                    let isShown = draft.stepToShow != nil
                    StepNote(step: step) { model.edit(lift.id) { $0.useLastTime() } }
                        .font(.footnote)
                        .padding(.leading, 54) // in line with the name, after the picture
                        .opacity(isShown ? 1 : 0).disabled(!isShown).accessibilityHidden(!isShown)
                }
            }
            Spacer(minLength: 0)
            LiftMenu(lift: lift, extra: $extra, isRemoving: $isRemoving)
        }
        // One sheet and one question for the whole lift, on a row that is always there
        .modifier(LiftSheets(lift: lift, session: session.id, extra: $extra, isRemoving: $isRemoving))
    }

    /// The picture, the name and last time: a tap shows how it is done.
    private func about(_ exercise: Exercise) -> some View {
        Button {
            focus.wrappedValue = nil // what is typed is in the lift already
            extra = .details
        } label: {
            HStack(alignment: .top, spacing: 10) {
                if Drawings.shared.pictures[exercise.name] != nil, !exercise.custom { // data
                    LiftPicture(exercise: exercise)
                } else {
                    Image(systemName: "dumbbell").foregroundStyle(Color.quiet).frame(width: 44, height: 44).accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 2) {
                    // In one text, so the arrow stays with the last word of a long name
                    Text("\(exercise.shownName)\u{00A0}\(Text(Image(systemName: "chevron.right")).font(.footnote).foregroundStyle(Color.quiet))")
                        .font(.headline).foregroundStyle(Color.primary)
                    Text(lastTime(exercise)).font(.footnote).foregroundStyle(Color.quiet).lineLimit(textSize.isAccessibilitySize ? nil : 2) // large text: all of it
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.borderless) // or a tap on the row presses every button in it
        .accessibilityLabel(exercise.shownName)
        .accessibilityValue(lastTime(exercise))
        .accessibilityHint("Shows how it's done")
        .accessibilityAddTraits(.isHeader)
    }

    private func lastTime(_ exercise: Exercise) -> String {
        guard let last = model.log?.source(of: draft, before: session) else { return String(localized: "Nothing logged before this") }
        return String(localized: "Last time \(dayText(last.performedOn)): \(last.summary)")
    }

    /// What goes on the bar for the next set. A tap opens the bar, to change it by plates.
    private func load(_ exercise: Exercise) -> some View {
        let set = draft.next?.set ?? draft.sets.last
        return Button { extra = .plates } label: {
            Text(plateLine(set.flatMap { parseNumber($0.weight) }, bar: bar)).font(.footnote).foregroundStyle(Color.quiet).lineLimit(1).minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.borderless)
        .listRowSeparator(.hidden)
        .accessibilityHint("Shows the bar, to change the weight by plates")
    }

    /// Three white lights, as on a platform, at the set that was a new best (klift ADR 0067).
    private var record: some View {
        HStack(spacing: 10) {
            ThreeLights(size: 14).padding(.horizontal, 8).padding(.vertical, 5).background(Color.rubber, in: .capsule)
            Text("New best").font(.subheadline.weight(.semibold))
        }
        .accessibilityElement(children: .combine)
        .listRowSeparator(.hidden)
        .sensoryFeedback(.success, trigger: lift.record)
    }
}

/// What a tap on a lift can open.
enum LiftExtra: String, Identifiable { case exercise, details, note, plates; var id: String { rawValue } }

/// The "…" of a lift, in the list and in the view of one set. The one who has it has `LiftSheets` too.
struct LiftMenu: View {
    @Environment(AppModel.self) private var model
    let lift: SessionSheet.Lift
    @Binding var extra: LiftExtra?
    @Binding var isRemoving: Bool

    var body: some View {
        if let exercise = lift.draft.exercise {
            Menu {
                Button("Change exercise", systemImage: "arrow.left.arrow.right") { extra = .exercise }
                Button("Note", systemImage: "note.text") { extra = .note }
                if let settings = model.log?.settings {
                    Picker("Rest after each set", systemImage: "timer", selection: Binding { settings.exerciseRest[exercise.id] } set: { rest in Task { await model.setRest(rest, of: exercise.id) } }) {
                        Text("Default (\(settings.restS == 0 ? String(localized: "off") : clockText(Double(settings.restS))))").tag(Int?.none)
                        Text("Off").tag(Int?.some(0))
                        ForEach(Set(Settings.restSteps + [settings.exerciseRest[exercise.id] ?? 0]).subtracting([0]).sorted(), id: \.self) {
                            Text(clockText(Double($0))).tag(Int?.some($0))
                        }
                    }
                    .pickerStyle(.menu)
                }
                Button("Remove", systemImage: "trash", role: .destructive) {
                    // What was done would be gone: that is asked about
                    if lift.draft.entryId != nil || lift.draft.sets.contains(where: \.isDone) { isRemoving = true } else { model.removeLift(lift.id) }
                }
            } label: {
                Image(systemName: "ellipsis").font(.headline).frame(width: 44, height: 44).contentShape(.rect)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Options for \(exercise.shownName)")
        }
    }
}

/// The sheets of one lift, and the question before it is removed.
struct LiftSheets: ViewModifier {
    @Environment(AppModel.self) private var model
    let lift: SessionSheet.Lift?
    let session: UUID
    /// The set whose plates are shown. Without one it is the next to do.
    var set: UUID?
    @Binding var extra: LiftExtra?
    @Binding var isRemoving: Bool

    func body(content: Content) -> some View {
        content
            .sheet(item: $extra) { extra in
                if let lift, let exercise = lift.draft.exercise {
                    switch extra {
                    case .exercise: ExerciseChoice { model.change($0, of: lift.id) }
                    case .details: LiftDetailsSheet(exercise: exercise, session: session)
                    case .note: NoteSheet(lift: lift.id)
                    case .plates: PlateSheet(lift: lift.id, chosen: set)
                    }
                }
            }
            .confirmationDialog("Remove \(lift?.draft.exercise?.shownName ?? "")?", isPresented: $isRemoving, titleVisibility: .visible) {
                Button("Remove", role: .destructive) { if let lift { model.removeLift(lift.id) } }
            }
    }
}

/// "20 kg bar + 25 · 10 each side"
func plateLine(_ weight: Double?, bar: Double) -> String {
    guard let weight else { return String(localized: "Tap for the plates") }
    guard let load = PlateLoad(total: weight, bar: bar) else { return String(localized: "Lighter than the \(shown(bar)) kg bar") }
    let line = load.plates.isEmpty ? String(localized: "Empty \(shown(bar)) kg bar")
        : String(localized: "\(shown(bar)) kg bar + \(load.plates.map { shown($0) }.joined(separator: " · ")) each side")
    return load.left > 0 ? String(localized: "\(line) (\(shown(load.left)) kg won't load)") : line
}

/// The bar of the next set, with plates to tap.
private struct PlateSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @AppStorage("bar") private var bar = 20.0
    let lift: UUID
    var chosen: UUID?

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                if let draft = model.sheet?.lift(lift)?.draft, let set = draft.sets.first(where: { $0.id == chosen }) ?? draft.next?.set ?? draft.sets.last {
                    let weight = parseNumber(set.weight), plates = weight.flatMap { PlateLoad(total: $0, bar: bar) }
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(weight.map { shown($0) } ?? "–").font(.board(.largeTitle)).monospacedDigit()
                        Text("kg").foregroundStyle(Color.quietOnDark)
                    }
                    BarView(plates: plates?.plates ?? []) { kilos in model.edit(lift) { $0.nudge(set.id, by: -2 * kilos, bar: bar) } }
                        .opacity(plates == nil ? 0.45 : 1)
                    Text(plateLine(weight, bar: bar)).font(.footnote).foregroundStyle(Color.quietOnDark).multilineTextAlignment(.center)
                    PlatePills { kilos in model.edit(lift) { $0.nudge(set.id, by: 2 * kilos, bar: bar) } }
                    HStack(spacing: 10) {
                        let step = draft.exercise?.step ?? 2.5
                        Button("−\(shown(step))") { model.edit(lift) { $0.nudge(set.id, by: -step, bar: bar) } }.accessibilityLabel("\(shown(step)) kg less")
                        Button("+\(shown(step))") { model.edit(lift) { $0.nudge(set.id, by: step, bar: bar) } }.accessibilityLabel("\(shown(step)) kg more")
                    }
                    .buttonStyle(QuietButton())
                }
                Spacer(minLength: 0)
            }
            .padding(20)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .background(Color.rubber.ignoresSafeArea())
            .navigationTitle(model.sheet?.lift(lift)?.draft.exercise?.shownName ?? "")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .environment(\.colorScheme, .dark)
        .presentationDetents([.medium, .large])
    }
}

private struct NoteSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @FocusState private var isTyping: Bool
    let lift: UUID

    var body: some View {
        NavigationStack {
            Form {
                TextField("Optional", text: Binding { model.sheet?.lift(lift)?.draft.notes ?? "" } set: { text in model.edit(lift) { $0.notes = text } }, axis: .vertical)
                    .focused($isTyping)
            }
            .navigationTitle("Note")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .onAppear { isTyping = true }
        }
        .presentationDetents([.medium])
    }
}

/// The exercise picker on a sheet of its own.
struct ExerciseChoice: View {
    @Environment(\.dismiss) private var dismiss
    let onPick: (Exercise) -> Void

    var body: some View {
        NavigationStack {
            ExercisePicker { exercise in
                onPick(exercise)
                dismiss()
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }
}

/// A WOD the plan of the session still has.
struct WodStep: View {
    @Environment(AppModel.self) private var model
    let step: Plan.Step
    let session: TrainingSession
    let log: Log

    var body: some View {
        if case .wod(let id) = step.item, let wod = log.wod(id) {
            HStack {
                InfoRow(title: wod.name, detail: "WOD · \(firstLines(wod.description))")
                Button("Log") { model.wodDraft = WodDraft(session: session, today: calendarDay(.now), wod: wod) }
                    .buttonStyle(.bordered).accessibilityLabel("Log \(wod.name)")
            }
            .swipeActions { Button("Skip") { model.skip(step) } }
        }
    }
}

struct DoneLift: View {
    @Environment(AppModel.self) private var model
    let entry: Entry

    var body: some View {
        LiftBoard(exercise: entry.exercise, detail: [entry.effort, entry.notes].filter { !$0.isEmpty }.joined(separator: " · "),
                  sets: entry.sets.map { ($0.weightKg, $0.reps, $0.isWarmup) }) { model.open(entry) } trailing: {
            Button("Change \(entry.exercise.shownName)", systemImage: "pencil") { model.open(entry) }.labelStyle(.iconOnly).buttonStyle(.borderless)
        }
    }
}

struct DoneWod: View {
    @Environment(AppModel.self) private var model
    let result: WodResult

    var body: some View {
        Button { model.wodDraft = WodDraft(editing: result) } label: { ResultRow(result: result) }
            .tint(.primary)
            .accessibilityHint("Opens the result to change it")
    }
}

/// Above the tabs while a session is open and you are somewhere else in the app.
struct LiveBar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let session = model.openSession, let started = session.startedAt {
            Button { model.show(session.id) } label: {
                HStack(spacing: 10) {
                    Circle().fill(Color.kliftRed).frame(width: 10, height: 10)
                    Text(session.name).fontWeight(.semibold).lineLimit(1)
                    Spacer(minLength: 0)
                    if model.forgotten(session) != nil {
                        Text("Still training?").foregroundStyle(Color.quiet)
                    } else {
                        Text(started, style: .timer).monospacedDigit().multilineTextAlignment(.trailing).frame(maxWidth: 84, alignment: .trailing)
                    }
                    Image(systemName: "chevron.up").font(.footnote.weight(.semibold)).foregroundStyle(Color.quiet)
                }
                .font(.subheadline)
                .padding(.horizontal, 16).padding(.vertical, 8)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel("Back to \(session.name)")
        }
    }
}
