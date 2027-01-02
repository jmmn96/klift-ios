import KliftKit
import SwiftUI

/// A lift of a session that is over: a new one, or one to change. The rules are in `LiftDraft`; the open session has its own list (`LiveSession`).
struct LiftEditor: View {
    @Environment(AppModel.self) private var model
    @AppStorage("bar") private var bar = 20.0
    @FocusState private var focus: SetSpot?
    @State private var isPicking = false
    @State private var isDiscarding = false
    @State private var isDeleting = false
    @State private var showsDetails = false

    var body: some View {
        NavigationStack {
            Group {
                if let draft = model.draft, let exercise = draft.exercise, !isPicking {
                    form(draft, exercise)
                } else {
                    ExercisePicker { exercise in
                        model.pick(exercise)
                        isPicking = false
                    }
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        if isPicking { isPicking = false } else if model.isDraftChanged { isDiscarding = true } else { model.draft = nil }
                    }
                    .confirmationDialog(isSaved ? "Throw away the changes?" : "Throw away this lift?", isPresented: $isDiscarding, titleVisibility: .visible) {
                        Button("Throw away", role: .destructive) { model.draft = nil }
                        Button("Keep editing", role: .cancel) {}
                    }
                }
            }
        }
        .sheet(isPresented: $showsDetails) { if let draft = model.draft, let exercise = draft.exercise { LiftDetailsSheet(exercise: exercise, session: draft.sessionId) } }
    }

    /// Is it in the log already?
    private var isSaved: Bool { model.draft?.entryId != nil || model.draft?.liftId != nil }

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
                    LabeledContent { Text("Change") } label: { Text(exercise.shownName).font(.headline).foregroundStyle(Color.primary) }
                }
            }
            Section { load(draft, exercise) }
                .listRowBackground(Color.rubber)
            Section {
                if let step = draft.stepToShow { StepNote(step: step) { model.draft?.useLastTime() } }
                ForEach(Array(draft.sets.enumerated()), id: \.element.id) { index, set in
                    SetRow(number: index + 1, set: set, exercise: exercise, focus: $focus,
                           text: { field in model.draft?.sets.first { $0.id == set.id }?[field] ?? "" },
                           onType: { model.draft?.type($0, in: $1, of: set.id) },
                           onToggle: { model.toggleDone(set, number: index + 1) },
                           onSide: { model.draft?.nextSide(set.id) },
                           onWarmup: { model.draft?.toggleWarmup(set.id) })
                        .id(set.id)
                        .swipeActions { Button("Remove", role: .destructive) { model.draft?.remove(set.id) } }
                }
                Button("Add set", systemImage: "plus") { model.draft?.addSet() }
            } footer: {
                Note {
                    if draft.sets.contains(where: { $0.isSuggested && !$0.isDone }) {
                        if draft.stepToShow == nil {
                            Text("Faded sets are from last time. Only the sets you tick or type in are saved.")
                        } else {
                            Text("Faded sets are a suggestion. Only the sets you tick or type in are saved.")
                        }
                    }
                }
            }
            Section("Note") {
                TextField("Optional", text: Binding { model.draft?.notes ?? "" } set: { model.draft?.notes = $0 }, axis: .vertical)
            }
            if let settings = model.log?.settings {
                Section {
                    Picker("Rest after each set", selection: Binding { settings.exerciseRest[exercise.id] } set: { rest in Task { await model.setRest(rest, of: exercise.id) } }) {
                        Text("Default (\(settings.restS == 0 ? String(localized: "off") : clockText(Double(settings.restS))))").tag(Int?.none)
                        Text("Off").tag(Int?.some(0))
                        ForEach(Set(Settings.restSteps + [settings.exerciseRest[exercise.id] ?? 0]).subtracting([0]).sorted(), id: \.self) {
                            Text(clockText(Double($0))).tag(Int?.some($0))
                        }
                    }
                }
            }
            if !isSaved { Section { Button("How it's done, and your records", systemImage: "figure.strengthtraining.traditional") { showsDetails = true } } }
            if isSaved {
                Section {
                    Button("Delete lift", role: .destructive) { isDeleting = true }
                        .confirmationDialog("Delete this lift?", isPresented: $isDeleting, titleVisibility: .visible) {
                            Button("Delete lift", role: .destructive) { model.deleteLift() }
                        }
                }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle(isSaved ? "Change lift" : "Add lift")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) { if focus == nil { saveBar(draft) } } // the keyboard has its own bar
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                if let focus, focus.field == .weight {
                    let step = exercise.step ?? 2.5
                    Button("−\(shown(step))") { model.draft?.nudge(focus.set, by: -step, bar: bar) }.accessibilityLabel("\(shown(step)) kg less")
                    Button("+\(shown(step))") { model.draft?.nudge(focus.set, by: step, bar: bar) }.accessibilityLabel("\(shown(step)) kg more")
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
                    Text(weight.map { shown($0) } ?? "–").font(.board(.largeTitle)).monospacedDigit()
                    Text("kg").foregroundStyle(.white.opacity(0.7))
                }
                if exercise.isBarbell {
                    BarView(plates: plates?.plates ?? []) { model.draft?.nudge(set.id, by: -2 * $0, bar: bar) }
                        .opacity(plates == nil ? 0.45 : 1)
                }
                if focus == nil { // while typing, the row needs the room, and the keyboard has −/+
                    Text(caption(exercise, weight)).font(.footnote).foregroundStyle(.white.opacity(0.7))
                    HStack(spacing: 6) {
                        let step = exercise.step ?? 2.5
                        stepButton("−\(shown(step))", String(localized: "\(shown(step)) kg less on set")) { model.draft?.nudge(set.id, by: -step, bar: bar) }
                        if exercise.isBarbell {
                            ForEach([25, 20, 15, 10, 5, 2.5], id: \.self) { plate in
                                Button { model.draft?.nudge(set.id, by: 2 * plate, bar: bar) } label: {
                                    Text(shown(plate)).font(.footnote.weight(.semibold)).minimumScaleFactor(0.7).lineLimit(1)
                                        .foregroundStyle(plate == 15 || plate == 5 ? Color.rubber : .white)
                                        .frame(maxWidth: .infinity, minHeight: 38)
                                        .background(Color.plate(plate), in: .circle)
                                }
                                .accessibilityLabel("Add a pair of \(shown(plate)) kg plates")
                            }
                        }
                        stepButton("+\(shown(step))", String(localized: "\(shown(step)) kg more on set")) { model.draft?.nudge(set.id, by: step, bar: bar) }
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

    private func caption(_ exercise: Exercise, _ weight: Double?) -> String {
        guard exercise.isBarbell else {
            return ["dumbbell": String(localized: "Weight per hand"), "kettlebell": String(localized: "Weight per bell"),
                    "bodyweight": String(localized: "Bodyweight: add kg only if you load it")][exercise.equipment] ?? ""
        }
        return weight == nil ? String(localized: "Tap a plate, or type a weight") : plateLine(weight, bar: bar)
    }

    private func saveBar(_ draft: LiftDraft) -> some View {
        VStack(spacing: 8) {
            RestBar().background(Color(.tertiarySystemFill), in: .capsule)
            if let problem = model.problem {
                Problem(problem).font(.callout)
            }
            Button {
                focus = nil
                model.saveLift()
            } label: {
                Text(saveTitle(draft)).fontWeight(.semibold).frame(maxWidth: .infinity, minHeight: 28)
            }
            .mainAction()
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .background(.bar)
    }

    private func saveTitle(_ draft: LiftDraft) -> String {
        if isSaved { return String(localized: "Save changes") }
        let count = draft.countToSave
        return count == 0 ? String(localized: "Save lift") : String(localized: "Save \(counted(count, .set))")
    }
}
