import KliftKit
import SwiftUI

extension RoutineMaker.Setup {
    var name: String {
        switch self { case .gym: String(localized: "A gym"); case .dumbbells: String(localized: "Dumbbells and a bench"); case .none: String(localized: "No equipment") }
    }
}

/// "Suggest a routine" (klift ADR 0047): a few taps, and the routine shows at once. The rules are in `RoutineMaker`. Nothing is saved here:
/// it opens in the routine editor, or "Start now" saves it and opens the session. For a plan (`onUse`) that button is "Use this routine": it only saves it.
struct RoutineMakerView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @AppStorage("makerSetup") private var setup = RoutineMaker.Setup.gym
    @AppStorage("makerMinutes") private var minutes = 45
    @AppStorage("makerNoBarbell") private var noBarbell = false
    @AppStorage("makerOneSided") private var oneSided = false
    @State private var groups: Set<String> = []
    @State private var isNew: Bool
    /// Different routines for these answers, and the one on the screen.
    @State private var choices: [RoutineMaker] = []
    @State private var index = 0
    /// What the main button got done, for when it has to try again: the draft that was sent, then the saved routine.
    @State private var sent: RoutineDraft?
    @State private var saved: Routine?
    private let log: Log
    private let onUse: ((Routine) -> Void)?
    private let onMade: (RoutineDraft) -> Void

    init(_ log: Log, onUse: ((Routine) -> Void)? = nil, onMade: @escaping (RoutineDraft) -> Void) {
        (self.log, self.onUse, self.onMade) = (log, onUse, onMade)
        _isNew = State(initialValue: RoutineMaker.looksNew(log))
    }

    private var wish: RoutineMaker.Wish { .init(groups, minutes: minutes, setup: setup, isNew: isNew, noBarbell: setup == .gym && noBarbell, oneSided: oneSided) }

    private var made: RoutineMaker? { choices.indices.contains(index) ? choices[index] : nil }

    private func show(_ new: Int) { (index, sent, saved, model.problem) = (new, nil, nil, nil) }

    private var mainTitle: String { onUse == nil ? String(localized: "Start now") : String(localized: "Use this routine") }

    private func use(_ made: RoutineMaker) async {
        if saved == nil { saved = await model.save(sent ?? RoutineDraft(made)) { sent = $0 } }
        guard let saved else { return }
        if let onUse { onUse(saved) } else { guard await model.start(saved) else { return } }
        dismiss()
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("What do you want to train?") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 8)], spacing: 8) { ForEach(log.routineGroups) { chip($0) } }
                        .padding(.vertical, 4)
                }
                Section {
                    Picker("Time", selection: $minutes) { ForEach(RoutineMaker.times, id: \.self) { Text("\($0) min").tag($0) } }.pickerStyle(.segmented)
                    Picker("You have", selection: $setup) { ForEach(RoutineMaker.Setup.allCases) { Text($0.name).tag($0) } }
                    if setup == .gym { Toggle("Dumbbells instead of a barbell", isOn: $noBarbell) }
                    Toggle("One arm or leg at a time", isOn: $oneSided)
                    Toggle("New to lifting", isOn: $isNew)
                } footer: {
                    Note { if isNew { Text("Simpler exercises, and 2 sets of each.") } }
                }
                if let made, !groups.isEmpty { result(made) }
            }
            .disabled(model.isBusy)
            .safeAreaInset(edge: .bottom) { if let made, !made.items.isEmpty { buttons(made) } }
            .onChange(of: wish, initial: true) {
                choices = RoutineMaker.choices(wish, log: log, now: .now)
                show(0)
            }
            .navigationTitle("Suggest a routine")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(model.isBusy) } }
        }
        .interactiveDismissDisabled(model.isBusy)
    }

    private func buttons(_ made: RoutineMaker) -> some View {
        VStack(spacing: 8) {
            if let problem = model.problem { Problem(problem).padding(12).background(.background, in: .rect(cornerRadius: 12)) }
            HStack(spacing: 8) {
                Button { Task { await use(made) } } label: {
                    VStack(spacing: 2) {
                        Text(mainTitle).font(.title3.weight(.semibold))
                        Text("\(counted(made.items.count, .exercise)) · about \(duration(made.minutes))").font(.subheadline) // they can be below the screen
                    }
                    .frame(maxWidth: .infinity, minHeight: 40)
                }
                .mainAction()
                Button { onMade(RoutineDraft(made)); dismiss() } label: { Text("Edit").font(.title3.weight(.semibold)).frame(minWidth: 56, minHeight: 40) }
                    .controlSize(.large).filledAction()
            }
            .fixedSize(horizontal: false, vertical: true)
            .disabled(model.isBusy)
        }
        .padding(.horizontal).padding(.bottom, 8)
    }

    @ViewBuilder private func result(_ made: RoutineMaker) -> some View {
        if made.isTooEarly {
            Section { Label("Heavy legs is for when you know these lifts. Start with Legs.", systemImage: "info.circle") }
        } else if !made.tooFew.isEmpty {
            Section { Label("There are too few exercises for \(names(made.tooFew)) with \(setup.name.lowercased()).", systemImage: "info.circle") }
        }
        if !made.items.isEmpty {
            Section {
                if choices.count > 1 {
                    Button { show((index + 1) % choices.count) } label: {
                        HStack {
                            Label("Other exercises", systemImage: "shuffle")
                            Spacer()
                            Text("\(index + 1) of \(choices.count)").monospacedDigit().foregroundStyle(Color.quiet)
                        }
                    }
                    .accessibilityHint("Shows another routine for the same muscles")
                }
                ForEach(made.items) { item in
                    HStack(spacing: 12) {
                        LiftPicture(exercise: item.exercise)
                        InfoRow(title: item.exercise.shownName, detail: item.text)
                    }
                    .accessibilityElement(children: .combine)
                }
            } header: {
                LabeledContent("Your routine", value: String(localized: "About \(duration(made.minutes))"))
            } footer: {
                Note {
                    VStack(alignment: .leading, spacing: 8) {
                        if !made.notOneSided.isEmpty { Text("There are too few exercises for one side at a time for \(names(made.notOneSided)), so these are the usual ones.") }
                        ForEach(made.trainedLately, id: \.muscle) { muscle, sets in
                            Text("\(muscle.name) had \(shown(sets)) sets in the last 7 days, so this has fewer.")
                        }
                        if isHeavy { Text("Warm up with lighter sets first. Take a weight you could lift 2 more times. Runners who did this 2 or 3 times a week used a little less energy at the same pace.") }
                        else { Text("Take a weight you could lift 2 or 3 more times. For growth, train a muscle about twice a week.") }
                        Text("\(mainTitle) also saves it under Routines, and next time you get another one first. Edit lets you change everything.")
                        Text("This is for healthy adults. With an injury, an illness or a pregnancy, or under 18, ask a professional first.")
                    }
                }
            }
        }
    }

    private var isHeavy: Bool { log.routineGroups.contains { $0.isHeavy && groups.contains($0.key) } }

    private func names(_ groups: [RoutineGroup]) -> String { listed(groups.map { $0.shownName.lowercased() }) }

    private func chip(_ group: RoutineGroup) -> some View {
        let isOn = groups.contains(group.key)
        return Button {
            if isOn { groups.remove(group.key); return }
            if group.isHeavy { groups.remove("legs") } else if group.key == "legs" { groups.subtract(log.routineGroups.filter(\.isHeavy).map(\.key)) } // the same lifts, with other reps
            groups.insert(group.key)
        } label: {
            Text(group.shownName).fontWeight(.semibold).foregroundStyle(isOn ? Color.onAccent : Color.primary)
                .frame(maxWidth: .infinity, minHeight: 44).background(isOn ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.fill.tertiary), in: .rect(cornerRadius: 10))
        }
        .buttonStyle(.borderless)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
