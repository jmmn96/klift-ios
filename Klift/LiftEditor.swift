import KliftKit
import SwiftUI

/// Logs a new lift or changes one. The rules are in `LiftDraft`.
struct LiftEditor: View {
    private struct Spot: Hashable { let set: UUID; let field: DraftSet.Field }

    @Environment(AppModel.self) private var model
    @FocusState private var focus: Spot?
    @State private var isPicking = false
    @State private var isDiscarding = false
    @State private var isDeleting = false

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
                        if isPicking { isPicking = false } else if model.draft?.isDirty == true { isDiscarding = true } else { model.draft = nil }
                    }
                    .disabled(model.isBusy)
                    .confirmationDialog("Throw away this lift?", isPresented: $isDiscarding, titleVisibility: .visible) {
                        Button("Throw away", role: .destructive) { model.draft = nil }
                        Button("Keep editing", role: .cancel) {}
                    }
                }
            }
        }
        .interactiveDismissDisabled(model.isBusy || model.draft?.isDirty == true)
        .onAppear { model.problem = nil }
    }

    private func form(_ draft: LiftDraft, _ exercise: Exercise) -> some View {
        List {
            Section {
                Button { isPicking = true } label: {
                    LabeledContent { Text("Change") } label: { Text(exercise.name).font(.headline).foregroundStyle(Color.primary) }
                }
            }
            Section {
                ForEach(Array(draft.sets.enumerated()), id: \.element.id) { index, set in
                    row(index + 1, set, oneSided: exercise.unilateral)
                        .swipeActions { Button("Remove", role: .destructive) { model.draft?.remove(set.id) } }
                }
                Button("Add set", systemImage: "plus") { model.draft?.addSet() }
            } footer: {
                if draft.sets.contains(where: { $0.isSuggested && !$0.isDone }) {
                    Text("Faded sets are from last time. Only the sets you tick or type in are saved.")
                }
            }
            Section("Note") {
                TextField("Optional", text: Binding { model.draft?.notes ?? "" } set: { model.draft?.notes = $0 }, axis: .vertical)
            }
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
                    Button("−\(plain(step))") { model.draft?.nudge(focus.set, by: -step) }.accessibilityLabel("\(plain(step)) kg less")
                    Button("+\(plain(step))") { model.draft?.nudge(focus.set, by: step) }.accessibilityLabel("\(plain(step)) kg more")
                }
                Spacer()
                Button("Done") { focus = nil }
            }
        }
    }

    private func saveBar(_ draft: LiftDraft) -> some View {
        VStack(spacing: 8) {
            if let problem = model.problem {
                Text(problem).font(.callout).foregroundStyle(.red).multilineTextAlignment(.center)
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
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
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
            Button { model.draft?.toggleDone(set.id) } label: {
                Image(systemName: set.isDone ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(set.isDone ? Color.green : Color.secondary)
                    .frame(width: 36, height: 44)
            }
            .accessibilityLabel("Set \(number) done")
            .accessibilityAddTraits(set.isDone ? .isSelected : [])
            Group {
                field("kg", set, .weight, "Set \(number) weight in kg")
                Text("×").foregroundStyle(.secondary)
                field("reps", set, .reps, "Set \(number) reps")
                field("RPE", set, .rpe, "Set \(number) RPE")
            }
            .opacity(set.isSuggested && !set.isDone ? 0.45 : 1)
            if oneSided {
                Button(set.side?.rawValue ?? "L/R") { model.draft?.nextSide(set.id) }
                    .foregroundStyle(set.side == nil ? Color.secondary : Color.primary)
                    .frame(width: 34, height: 44)
                    .accessibilityLabel("Set \(number) side")
                    .accessibilityValue(set.side == .left ? "left" : set.side == .right ? "right" : "both")
            }
            Button { model.draft?.toggleWarmup(set.id) } label: {
                Text("W").fontWeight(.semibold)
                    .foregroundStyle(set.isWarmup ? Color.white : Color.secondary)
                    .frame(width: 30, height: 30)
                    .background(set.isWarmup ? Color.orange : Color(.tertiarySystemFill), in: .circle)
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
