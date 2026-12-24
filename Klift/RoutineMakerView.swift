import KliftKit
import SwiftUI

extension RoutineMaker.Setup {
    var name: String {
        switch self { case .gym: "A gym"; case .dumbbells: "Dumbbells and a bench"; case .none: "No equipment" }
    }
}

/// "Make me a routine" (klift ADR 0047): a few taps, and the routine shows at once. The rules are in `RoutineMaker`. Nothing is saved here:
/// it opens in the routine editor.
struct RoutineMakerView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("makerSetup") private var setup = RoutineMaker.Setup.gym
    @AppStorage("makerMinutes") private var minutes = 45
    @AppStorage("makerNoBarbell") private var noBarbell = false
    @AppStorage("makerOneSided") private var oneSided = false
    @State private var groups: Set<String> = []
    @State private var isNew: Bool
    private let log: Log
    private let onMade: (RoutineDraft) -> Void

    init(_ log: Log, onMade: @escaping (RoutineDraft) -> Void) {
        (self.log, self.onMade) = (log, onMade)
        _isNew = State(initialValue: RoutineMaker.looksNew(log))
    }

    private var made: RoutineMaker {
        RoutineMaker(.init(groups, minutes: minutes, setup: setup, isNew: isNew, noBarbell: setup == .gym && noBarbell, oneSided: oneSided), log: log, now: .now)
    }

    var body: some View {
        let made = made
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
                    Toggle("I'm new to lifting", isOn: $isNew)
                } footer: {
                    Note { if isNew { Text("Simpler exercises, and 2 sets of each.") } }
                }
                if !groups.isEmpty { result(made) }
            }
            .safeAreaInset(edge: .bottom) {
                if !made.items.isEmpty {
                    Button { onMade(RoutineDraft(made)); dismiss() } label: {
                        VStack(spacing: 2) {
                            Text("Use this routine").font(.title3.weight(.semibold))
                            Text("\(counted(made.items.count, "exercise")) · about \(duration(made.minutes))").font(.subheadline) // it can be below the screen
                        }
                        .frame(maxWidth: .infinity, minHeight: 40)
                    }
                        .mainAction().padding(.horizontal).padding(.bottom, 8)
                }
            }
            .navigationTitle("Make me a routine")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }

    @ViewBuilder private func result(_ made: RoutineMaker) -> some View {
        if !made.tooFew.isEmpty {
            Section { Label("There are too few exercises for \(names(made.tooFew)) with \(setup.name.lowercased()).", systemImage: "info.circle") }
        }
        if !made.items.isEmpty {
            Section {
                ForEach(made.items) { item in
                    HStack(spacing: 12) {
                        LiftPicture(exercise: item.exercise)
                        InfoRow(title: item.exercise.name, detail: item.text)
                    }
                    .accessibilityElement(children: .combine)
                }
            } header: {
                LabeledContent("Your routine", value: "About \(duration(made.minutes))")
            } footer: {
                Note {
                    VStack(alignment: .leading, spacing: 8) {
                        if !made.notOneSided.isEmpty { Text("There are too few exercises for one side at a time for \(names(made.notOneSided)), so these are the usual ones.") }
                        ForEach(made.trainedLately, id: \.muscle) { muscle, sets in
                            Text("\(muscle.name) had \(plain(sets)) sets in the last 7 days, so this has fewer. Above about 20 a week, more sets add little.")
                        }
                        Text("Take a weight you could lift 2 or 3 more times. For growth, train a muscle about twice a week. You can change everything on the next screen.")
                        Text("This is for healthy adults. With an injury, an illness or a pregnancy, or under 18, ask a professional first.")
                    }
                }
            }
        }
    }

    private func names(_ groups: [RoutineGroup]) -> String { groups.map { $0.name.lowercased() }.formatted(.list(type: .and).locale(Locale(identifier: "en_GB"))) }

    private func chip(_ group: RoutineGroup) -> some View {
        let isOn = groups.contains(group.key)
        return Button { if isOn { groups.remove(group.key) } else { groups.insert(group.key) } } label: {
            Text(group.name).fontWeight(.semibold).foregroundStyle(isOn ? Color.onAccent : Color.primary)
                .frame(maxWidth: .infinity, minHeight: 44).background(isOn ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.fill.tertiary), in: .rect(cornerRadius: 10))
        }
        .buttonStyle(.borderless)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
