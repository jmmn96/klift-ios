import KliftKit
import SwiftUI

/// Writes a routine: lifts with their sets, and WODs, in order (klift ADR 0024). The rules are in `RoutineDraft`.
struct RoutineEditor: View {
    private enum Adding: Hashable { case lift, wod }

    @Environment(AppModel.self) private var model
    var onSaved: (Routine) -> Void = { _ in }
    @State private var adding: Adding?
    @State private var isDiscarding = false
    @State private var isDeleting = false

    var body: some View {
        NavigationStack {
            if let draft = model.routineDraft, let log = model.log {
                List {
                    if let problem = model.problem { Problem(problem) }
                    Section { TextField("Name, such as Snatch day", text: Binding { model.routineDraft?.name ?? "" } set: { model.routineDraft?.name = $0 }) }
                    ForEach(draft.items) { item in
                        Section { lines(item) } header: { header(item, log, in: draft) }
                    }
                    Section {
                        Button("Add lift", systemImage: "plus") { adding = .lift }
                        Button("Add WOD", systemImage: "plus") { adding = .wod }
                    } footer: {
                        Note {
                            Text("Leave kg empty for the weight from last time. A lift without sets gets the sets from last time.")
                        }
                    }
                    if let id = draft.routineId {
                        Section {
                            Button("Delete routine", role: .destructive) { isDeleting = true }
                                .confirmationDialog("Delete this routine? Sessions you did with it stay.", isPresented: $isDeleting, titleVisibility: .visible) {
                                    Button("Delete routine", role: .destructive) { Task { await model.deleteRoutine(id) } }
                                }
                        }
                    }
                }
                .disabled(model.isBusy)
                .scrollDismissesKeyboard(.interactively)
                .navigationTitle(draft.routineId == nil ? "New routine" : "Edit routine")
                .navigationBarTitleDisplayMode(.inline)
                .navigationDestination(item: $adding) { kind in
                    switch kind {
                    case .lift:
                        ExercisePicker { exercise in
                            model.routineDraft?.add(exercise, lastTime: log.lastTime(exercise.id))
                            adding = nil
                        }
                    case .wod:
                        WodPicker(namedOnly: true) { wod in
                            if let wod { model.routineDraft?.add(wod) }
                            adding = nil
                        }
                    }
                }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { if draft.isDirty { isDiscarding = true } else { model.routineDraft = nil } }
                            .confirmationDialog("Throw away your changes?", isPresented: $isDiscarding, titleVisibility: .visible) {
                                Button("Throw away", role: .destructive) { model.routineDraft = nil }
                                Button("Keep editing", role: .cancel) {}
                            }
                    }
                    ToolbarItem(placement: .confirmationAction) { Button("Save") { Task { if let routine = await model.saveRoutine() { onSaved(routine) } } }.disabled(model.isBusy) }
                }
            }
        }
        .interactiveDismissDisabled(model.isBusy || model.routineDraft?.isDirty == true)
        .onAppear { model.problem = nil }
    }

    private func header(_ item: RoutineDraft.Item, _ log: Log, in draft: RoutineDraft) -> some View {
        let exercise = item.exerciseId.flatMap(log.exercise), name = exercise?.shownName ?? item.wodId.flatMap(log.wod)?.name ?? String(localized: "Unknown")
        let index = draft.items.firstIndex { $0.id == item.id } ?? 0
        return HStack {
            Text(name + (item.wodId != nil ? " · WOD" : exercise?.unilateral == true ? " · " + String(localized: "each side") : "")).font(.headline).foregroundStyle(Color.primary)
            Spacer()
            Menu("Change \(name)", systemImage: "ellipsis.circle") {
                Button("Move up", systemImage: "arrow.up") { model.routineDraft?.items.swapAt(index, index - 1) }.disabled(index == 0)
                Button("Move down", systemImage: "arrow.down") { model.routineDraft?.items.swapAt(index, index + 1) }.disabled(index == draft.items.count - 1)
                Button("Remove", systemImage: "trash", role: .destructive) { model.routineDraft?.items.removeAll { $0.id == item.id } }
            }
            .labelStyle(.iconOnly)
            .font(.title3)
        }
        .textCase(nil)
    }

    @ViewBuilder private func lines(_ item: RoutineDraft.Item) -> some View {
        if item.wodId == nil {
            ForEach(item.lines) { line in
                HStack(spacing: 8) {
                    field(String(localized: "Sets"), "3", item, line, \.sets)
                    Text("×").foregroundStyle(Color.quiet)
                    let timed = item.exerciseId.flatMap { model.log?.exercise($0) }?.timed == true
                    field(timed ? String(localized: "Seconds") : String(localized: "Reps"), timed ? "30" : "5", item, line, \.reps)
                    if timed { Text("s").foregroundStyle(Color.quiet) }
                    Text("at").foregroundStyle(Color.quiet)
                    field(String(localized: "Weight in kg"), String(localized: "last kg"), item, line, \.weight, isDecimal: true)
                    Button { change(item, line) { $0.isWarmup.toggle() } } label: {
                        Text("W").fontWeight(.semibold).foregroundStyle(line.isWarmup ? Color.onAccent : Color.quiet).frame(width: 30, height: 30)
                            .background(line.isWarmup ? Color.accentColor : Color(.tertiarySystemFill), in: .circle)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Warm-up")
                    .accessibilityAddTraits(line.isWarmup ? .isSelected : [])
                }
                .swipeActions {
                    Button("Remove", role: .destructive) {
                        if let i = model.routineDraft?.items.firstIndex(where: { $0.id == item.id }) { model.routineDraft?.items[i].lines.removeAll { $0.id == line.id } }
                    }
                }
            }
            Button("Add sets", systemImage: "plus") { model.routineDraft?.addLine(to: item.id) }
        } else {
            Text(firstLines(item.wodId.flatMap { model.log?.wod($0) }?.description ?? "")).foregroundStyle(Color.quiet)
        }
    }

    private func field(_ label: String, _ hint: String, _ item: RoutineDraft.Item, _ line: RoutineDraft.Line, _ key: WritableKeyPath<RoutineDraft.Line, String>, isDecimal: Bool = false) -> some View {
        let text = Binding { find(item, line)?[keyPath: key] ?? "" } set: { new in change(item, line) { $0[keyPath: key] = new } }
        return TextField(hint, text: isDecimal ? text.number : text)
            .keyboardType(isDecimal ? .decimalPad : .numberPad)
            .multilineTextAlignment(.center)
            .monospacedDigit()
            .frame(maxWidth: .infinity, minHeight: 36)
            .background(.fill.tertiary, in: .rect(cornerRadius: 8))
            .accessibilityLabel(label)
    }

    private func find(_ item: RoutineDraft.Item, _ line: RoutineDraft.Line) -> RoutineDraft.Line? {
        model.routineDraft?.items.first { $0.id == item.id }?.lines.first { $0.id == line.id }
    }

    private func change(_ item: RoutineDraft.Item, _ line: RoutineDraft.Line, _ edit: (inout RoutineDraft.Line) -> Void) {
        guard let i = model.routineDraft?.items.firstIndex(where: { $0.id == item.id }),
              let k = model.routineDraft?.items[i].lines.firstIndex(where: { $0.id == line.id }) else { return }
        edit(&model.routineDraft!.items[i].lines[k])
    }
}
