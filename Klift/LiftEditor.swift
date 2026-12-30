import KliftKit
import SwiftUI

/// Logs a new lift or changes one. The rules are in `LiftDraft`.
struct LiftEditor: View {
    private struct Spot: Hashable { let set: UUID; let field: DraftSet.Field }

    @Environment(AppModel.self) private var model
    @AppStorage("bar") private var bar = 20.0
    @FocusState private var focus: Spot?
    @State private var isPicking = false
    @State private var isDiscarding = false
    @State private var isDeleting = false
    @State private var showsAllSets = false
    @State private var showsDetails = false

    var body: some View {
        NavigationStack {
            Group {
                if let draft = model.draft, let exercise = draft.exercise, !isPicking {
                    if draft.entryId == nil, !showsAllSets {
                        SetFocus(draft: draft, exercise: exercise) { isPicking = true }.id(lift(draft)) // the next lift starts as a new screen
                    } else {
                        form(draft, exercise)
                    }
                } else {
                    ExercisePicker { exercise in
                        model.pick(exercise)
                        isPicking = false
                    }
                }
            }
            .toolbar {
                if let session = liveSession, !isPicking {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Back to the session", systemImage: "chevron.down") { model.leaveLift() }.labelStyle(.iconOnly).disabled(model.isBusy)
                    }
                    ToolbarItem(placement: .principal) {
                        if let started = session.startedAt, !showsAllSets { SessionClock(started: started).font(.system(.title2, weight: .semibold).width(.condensed)).frame(minWidth: 90).multilineTextAlignment(.center).foregroundStyle(.white) }
                    }
                } else {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") {
                            if isPicking { isPicking = false } else if model.draft?.isDirty == true { isDiscarding = true } else { model.draft = nil }
                        }
                        .disabled(model.isBusy)
                        .modifier(ThrowAway(isAsking: $isDiscarding))
                    }
                }
                if let draft = model.draft, draft.exercise != nil, draft.entryId == nil, !isPicking {
                    ToolbarItem(placement: .topBarTrailing) {
                        if showsAllSets { Button("One set") { showsAllSets = false } } else { Button("All sets", systemImage: "list.bullet") { showsAllSets = true }.labelStyle(.iconOnly) }
                    }
                }
            }
        }
        .onAppear { model.problem = nil }
        .sheet(isPresented: $showsDetails) { if let draft = model.draft, let exercise = draft.exercise { LiftDetailsSheet(exercise: exercise, session: draft.sessionId) } }
    }

    /// A new lift in the session that is going on: then you can look at the session and come back.
    private var liveSession: TrainingSession? {
        guard let draft = model.draft, draft.entryId == nil, draft.exercise != nil, let session = model.openSession, session.id == draft.sessionId else { return nil }
        return session
    }

    private func lift(_ draft: LiftDraft) -> Int { model.log?.entries(in: draft.sessionId).count ?? 0 }

    private func form(_ draft: LiftDraft, _ exercise: Exercise) -> some View {
        ScrollViewReader { scroll in
            sets(draft, exercise)
                .onChange(of: focus?.set) { _, set in
                    guard let set else { return }
                    withAnimation { scroll.scrollTo(set, anchor: .center) }
                }
        }
    }

    private func sets(_ draft: LiftDraft, _ exercise: Exercise) -> some View {
        List {
            Section {
                Button { isPicking = true } label: {
                    LabeledContent { Text("Change") } label: { Text(exercise.name).font(.headline).foregroundStyle(Color.primary) }
                }
            }
            Section { load(draft, exercise) }
                .listRowBackground(Color.rubber)
            Section {
                if let step = draft.stepToShow { StepNote(step: step) }
                ForEach(Array(draft.sets.enumerated()), id: \.element.id) { index, set in
                    row(index + 1, set, oneSided: exercise.unilateral)
                        .id(set.id)
                        .swipeActions { Button("Remove", role: .destructive) { model.draft?.remove(set.id) } }
                }
                Button("Add set", systemImage: "plus") { model.draft?.addSet() }
            } footer: {
                Note {
                    if draft.sets.contains(where: { $0.isSuggested && !$0.isDone }) {
                        Text("Faded sets are \(draft.stepToShow == nil ? "from last time" : "a suggestion"). Only the sets you tick or type in are saved.")
                    }
                }
            }
            Section("Note") {
                TextField("Optional", text: Binding { model.draft?.notes ?? "" } set: { model.draft?.notes = $0 }, axis: .vertical)
            }
            if let settings = model.log?.settings {
                Section {
                    Picker("Rest after each set", selection: Binding { settings.exerciseRest[exercise.id] } set: { rest in Task { await model.setRest(rest, of: exercise.id) } }) {
                        Text("Default (\(settings.restS == 0 ? "off" : clockText(Double(settings.restS))))").tag(Int?.none)
                        Text("Off").tag(Int?.some(0))
                        ForEach(Set(Settings.restSteps + [settings.exerciseRest[exercise.id] ?? 0]).subtracting([0]).sorted(), id: \.self) {
                            Text(clockText(Double($0))).tag(Int?.some($0))
                        }
                    }
                }
            }
            if draft.entryId == nil { Section { Button("How it's done, and your records", systemImage: "figure.strengthtraining.traditional") { showsDetails = true } } }
            if liveSession != nil, draft.isDirty { Section { Button("Throw away this lift", role: .destructive) { isDiscarding = true }.modifier(ThrowAway(isAsking: $isDiscarding)) } }
            if draft.entryId != nil {
                Section {
                    Button("Delete lift", role: .destructive) { isDeleting = true }
                        .confirmationDialog("Delete this lift?", isPresented: $isDeleting, titleVisibility: .visible) {
                            Button("Delete lift", role: .destructive) { Task { await model.deleteLift() } }
                        }
                }
            }
        }
        .disabled(model.isBusy)
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle(draft.entryId == nil ? "Add lift" : "Change lift")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) { if focus == nil { saveBar(draft) } } // the keyboard has its own bar
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                if let focus, focus.field == .weight {
                    let step = exercise.step ?? 2.5
                    Button("−\(plain(step))") { model.draft?.nudge(focus.set, by: -step, bar: bar) }.accessibilityLabel("\(plain(step)) kg less")
                    Button("+\(plain(step))") { model.draft?.nudge(focus.set, by: step, bar: bar) }.accessibilityLabel("\(plain(step)) kg more")
                }
                Spacer()
                RestCount()
                Button("Done") { focus = nil }
            }
        }
    }

    /// The set in hand: the one being typed in, else the next one to do.
    private func current(_ draft: LiftDraft) -> DraftSet? {
        draft.sets.first { $0.id == focus?.set } ?? draft.sets.first { !$0.isDone } ?? draft.sets.last
    }

    /// What to load for the set in hand, and plates to tap.
    @ViewBuilder private func load(_ draft: LiftDraft, _ exercise: Exercise) -> some View {
        if let set = current(draft) {
            let weight = parseNumber(set.weight), plates = weight.flatMap { PlateLoad(total: $0, bar: bar) }
            VStack(spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("Set \((draft.sets.firstIndex { $0.id == set.id } ?? 0) + 1)").foregroundStyle(.white.opacity(0.7))
                    Spacer()
                    Text(weight.map(plain) ?? "–").font(.board(.largeTitle)).monospacedDigit()
                    Text("kg").foregroundStyle(.white.opacity(0.7))
                }
                if exercise.isBarbell {
                    BarView(plates: plates?.plates ?? []) { model.draft?.nudge(set.id, by: -2 * $0, bar: bar) }
                        .opacity(plates == nil ? 0.45 : 1)
                }
                if focus == nil { // while typing, the row needs the room, and the keyboard has −/+
                    Text(caption(exercise, weight, plates)).font(.footnote).foregroundStyle(.white.opacity(0.7))
                    HStack(spacing: 6) {
                        let step = exercise.step ?? 2.5
                        stepButton("−\(plain(step))", "\(plain(step)) kg less on set") { model.draft?.nudge(set.id, by: -step, bar: bar) }
                        if exercise.isBarbell {
                            ForEach([25, 20, 15, 10, 5, 2.5], id: \.self) { plate in
                                Button { model.draft?.nudge(set.id, by: 2 * plate, bar: bar) } label: {
                                    Text(plain(plate)).font(.footnote.weight(.semibold)).minimumScaleFactor(0.7).lineLimit(1)
                                        .foregroundStyle(plate == 15 || plate == 5 ? Color.rubber : .white)
                                        .frame(maxWidth: .infinity, minHeight: 38)
                                        .background(Color.plate(plate), in: .circle)
                                }
                                .accessibilityLabel("Add a pair of \(plain(plate)) kg plates")
                            }
                        }
                        stepButton("+\(plain(step))", "\(plain(step)) kg more on set") { model.draft?.nudge(set.id, by: step, bar: bar) }
                    }
                    .buttonStyle(.borderless)
                }
            }
            .foregroundStyle(.white)
        }
    }

    private func stepButton(_ title: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.footnote.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.6).foregroundStyle(.white).frame(maxWidth: .infinity, minHeight: 38)
                .background(.white.opacity(0.16), in: .rect(cornerRadius: 10))
        }
        .accessibilityLabel(label)
    }

    private func caption(_ exercise: Exercise, _ weight: Double?, _ load: PlateLoad?) -> String {
        guard exercise.isBarbell else {
            return ["dumbbell": "Weight per hand", "kettlebell": "Weight per bell", "bodyweight": "Bodyweight: add kg only if you load it"][exercise.equipment] ?? ""
        }
        guard weight != nil else { return "Tap a plate, or type a weight" }
        guard let load else { return "Lighter than the \(plain(bar)) kg bar" }
        return (load.plates.isEmpty ? "Empty \(plain(bar)) kg bar" : "\(plain(bar)) kg bar + \(load.plates.map(plain).joined(separator: " · ")) each side")
            + (load.left > 0 ? " (\(plain(load.left)) kg won't load)" : "")
    }

    private func saveBar(_ draft: LiftDraft) -> some View {
        VStack(spacing: 8) {
            RestBar().background(Color(.tertiarySystemFill), in: .capsule)
            if let problem = model.problem {
                Problem(problem).font(.callout)
            }
            Button {
                focus = nil
                Task { await model.saveLift() }
            } label: {
                Group {
                    if model.isBusy { ProgressView() } else { Text(saveTitle(draft)).fontWeight(.semibold) }
                }
                .frame(maxWidth: .infinity, minHeight: 28)
            }
            .mainAction()
            .disabled(model.isBusy)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .background(.bar)
    }

    private func saveTitle(_ draft: LiftDraft) -> String {
        if draft.entryId != nil { return "Save changes" }
        let count = draft.countToSave
        return count == 0 ? "Save lift" : "Save \(count) set\(count == 1 ? "" : "s")"
    }

    private func row(_ number: Int, _ set: DraftSet, oneSided: Bool) -> some View {
        HStack(spacing: 8) {
            Button {
                model.toggleDone(set, number: number)
                if !set.isDone, set[.reps].isEmpty { focus = Spot(set: set.id, field: .reps) } // done, but how many?
            } label: {
                Image(systemName: set.isDone ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(set.isDone ? Color.accentColor : Color.quiet)
                    .frame(width: 36, height: 44)
            }
            .accessibilityLabel("Set \(number) done")
            .accessibilityAddTraits(set.isDone ? .isSelected : [])
            Group {
                field("kg", set, .weight, "Set \(number) weight in kg")
                Text("×").foregroundStyle(Color.quiet)
                field(model.draft?.exercise?.timed == true ? "sec" : "reps", set, .reps, "Set \(number) \(model.draft?.exercise?.countName ?? "reps")")
                field("RPE", set, .rpe, "Set \(number) RPE")
            }
            .opacity(set.isSuggested && !set.isDone ? 0.45 : 1)
            if oneSided {
                Button(set.side?.rawValue ?? "L/R") { model.draft?.nextSide(set.id) }
                    .foregroundStyle(set.side == nil ? Color.quiet : Color.primary)
                    .frame(width: 34, height: 44)
                    .accessibilityLabel("Set \(number) side")
                    .accessibilityValue(set.side == .left ? "left" : set.side == .right ? "right" : "both")
            }
            Button { model.draft?.toggleWarmup(set.id) } label: {
                Text("W").fontWeight(.semibold)
                    .foregroundStyle(set.isWarmup ? Color.onAccent : Color.quiet)
                    .frame(width: 30, height: 30)
                    .background(set.isWarmup ? Color.accentColor : Color(.tertiarySystemFill), in: .circle)
                    .frame(height: 44)
            }
            .accessibilityLabel("Set \(number) is a warm-up")
            .accessibilityAddTraits(set.isWarmup ? .isSelected : [])
        }
        .buttonStyle(.borderless)
        .listRowInsets(EdgeInsets(top: 2, leading: 12, bottom: 2, trailing: 12))
        .listRowSeparator(.hidden)
    }

    private func field(_ hint: String, _ set: DraftSet, _ field: DraftSet.Field, _ label: String) -> some View {
        TextField(hint, text: Binding { self.text(set.id, field) } set: { model.draft?.type($0, in: field, of: set.id) })
            .keyboardType(field == .reps ? .numberPad : .decimalPad)
            .multilineTextAlignment(.center)
            .monospacedDigit()
            .focused($focus, equals: Spot(set: set.id, field: field))
            .frame(maxWidth: .infinity, minHeight: 36)
            .background(.fill.tertiary, in: .rect(cornerRadius: 8))
            .accessibilityLabel(label)
    }

    private func text(_ id: UUID, _ field: DraftSet.Field) -> String {
        model.draft?.sets.first { $0.id == id }?[field] ?? ""
    }
}

private struct ThrowAway: ViewModifier {
    @Environment(AppModel.self) private var model
    @Binding var isAsking: Bool

    func body(content: Content) -> some View {
        content.confirmationDialog("Throw away this lift?", isPresented: $isAsking, titleVisibility: .visible) {
            Button("Throw away", role: .destructive) { model.draft = nil }
            Button("Keep editing", role: .cancel) {}
        }
    }
}
