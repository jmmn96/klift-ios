import KliftKit
import SwiftUI

/// How you are today, and what that means for today's run. Fixed rules decide; you accept. What you fill in is not kept. The first page has only what
/// changes most mornings, and the answer; the rest is one tap away (klift-ios #83).
struct CheckInView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let workout: PlannedWorkout
    let log: Log
    @State private var me = CheckIn()
    @State private var words = ""
    @State private var isReading = false
    @State private var note: String?
    @State private var sleepIsFromHealth = false
    /// What you accepted. The screen stays, says so and can take it back.
    @State private var accepted: RunChange?
    @FocusState private var isTyping: Bool

    var body: some View {
        NavigationStack {
            Group { if let accepted { done(accepted) } else { questions } }
                .disabled(model.isBusy)
                .navigationTitle("How are you today?")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { if accepted == nil { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } } }
        }
        .task { await fill() }
    }

    private var questions: some View {
        let advice = log.advice(for: workout, me, now: .now)
        return Form {
            if let problem = model.problem { Problem(problem) }
            Section("Sore legs") {
                Picker("Sore legs", selection: $me.soreness) { ForEach(Soreness.allCases) { Text($0.name).tag($0) } }.pickerStyle(.segmented)
                HStack(spacing: 8) {
                    sign(String(localized: "Very tired"), $me.isTired)
                    sign(String(localized: "Pain"), $me.hasPain)
                    sign(String(localized: "Ill"), $me.isIll)
                }
                NavigationLink { more } label: { InfoRow(title: String(localized: "Sleep, gym and time"), detail: summary) }
            }
            .listRowSeparator(.hidden)
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text(name(advice.change)).font(.title2.weight(.semibold))
                    ForEach(advice.why, id: \.self) { Text($0).foregroundStyle(Color.quiet) }
                }
                .accessibilityElement(children: .combine)
                Button { Task { await accept(advice.change) } } label: { Text(advice.change == .keep ? "Keep it" : "Change it").fontWeight(.semibold).frame(maxWidth: .infinity) }
                    .mainAction()
                Menu {
                    ForEach(advice.others, id: \.self) { other in Button(name(other), systemImage: symbol(other)) { Task { await accept(other) } } }
                } label: {
                    Text("Something else").frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect)
                }
            } header: {
                Text("Today: \(workout.body.name)")
            } footer: {
                Note { Text("Only today's run changes. This isn't medical advice.") }
            }
            .listRowSeparator(.hidden)
        }
    }

    /// Something that is so, or not: filled is yes.
    private func sign(_ name: String, _ isOn: Binding<Bool>) -> some View {
        Button { isOn.wrappedValue.toggle() } label: {
            Text(name).font(.subheadline.weight(.medium)).lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity, minHeight: 44)
                .foregroundStyle(isOn.wrappedValue ? AnyShapeStyle(Color.onAccent) : AnyShapeStyle(.primary))
                .background { if isOn.wrappedValue { Capsule().fill(Color.accentColor) } else { Capsule().fill(.fill.tertiary) } }
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn.wrappedValue ? .isSelected : [])
    }

    /// "Slept 7 h 30 min · Gym: heavy · 45 min to run"
    private var summary: String {
        [me.sleep.map { String(localized: "Slept \(hours($0))") }, String(localized: "Gym for your legs: \(me.legs.name.lowercased())"), me.minutes.map { String(localized: "\(duration($0)) for a run") }].compactMap(\.self).joined(separator: " · ")
    }

    private var more: some View {
        Form {
            nightAndGym
            Section {
                Picker("Time for a run", selection: $me.minutes) {
                    Text("Enough").tag(Int?.none)
                    ForEach(times, id: \.self) { Text(duration($0)).tag(Int?.some($0)) }
                }
            }
            if FeelingReader.isAvailable {
                Section {
                    TextField("Calves very sore, slept badly…", text: $words, axis: .vertical).lineLimit(2...5).focused($isTyping)
                    Button { Task { await read() } } label: {
                        HStack { Label("Fill in the answers", systemImage: "text.badge.checkmark"); if isReading { Spacer(); ProgressView() } }
                    }
                    .disabled(isReading || words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    if let note { Text(note).foregroundStyle(Color.quiet) }
                } header: {
                    Text("Or say it in your own words")
                } footer: {
                    Note { Text("Apple's model on this iPhone reads your words and fills in the answers. Check them: it can be wrong. Your words are not sent or kept.") }
                }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Sleep, gym and time")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func done(_ change: RunChange) -> some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: symbol(change)).font(.system(size: 44, weight: .semibold)).accessibilityHidden(true)
            Text(result(change).title).font(.title.weight(.bold)).accessibilityAddTraits(.isHeader)
            Text(result(change).detail).foregroundStyle(Color.quiet)
            if let problem = model.problem { Problem(problem) }
            Spacer()
            Button { dismiss() } label: { Text("Done").font(.title3.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 40) }.mainAction()
            Button { Task { await undo() } } label: { Text("Undo").frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect) }
        }
        .multilineTextAlignment(.center)
        .padding()
    }

    private func result(_ change: RunChange) -> (title: String, detail: String) {
        let run = workout.body.name
        return switch change {
        case .keep: (String(localized: "Run as planned"), run)
        case .easier(let metres), .shorter(let metres): (String(localized: "Today: \(workout.body.after(change).runKind?.name.lowercased() ?? String(localized: "run")) of \(kilometres(metres))"), String(localized: "Instead of \(run)"))
        case .move(let day): (String(localized: "Moved to \(nearDay(day))"), String(localized: "\(run) is on that day now. You see it under Coming up, and in Calendar."))
        case .rest: (String(localized: "Rest today"), String(localized: "\(run) is skipped."))
        }
    }

    private var times: [Int] { Set([15, 20, 30, 45, 60, 75, 90]).union([me.minutes].compactMap(\.self)).sorted() }
    private var nights: [Double] { Set(stride(from: 3.0, through: 10, by: 0.5)).union([me.sleep].compactMap(\.self)).sorted() }
    private func hours(_ hours: Double) -> String { duration(Int((hours * 60).rounded())) }

    private var nightAndGym: some View {
        Section {
            Picker("Slept", selection: $me.sleep) {
                Text("Not filled in").tag(Double?.none)
                ForEach(nights, id: \.self) { Text(hours($0)).tag(Double?.some($0)) }
            }
            Picker("Gym for your legs", selection: $me.legs) { ForEach(LegLoad.allCases) { Text($0.name).tag($0) } }
        } footer: {
            Note {
                VStack(alignment: .leading, spacing: 4) {
                    if sleepIsFromHealth {
                        if let usual = me.usualSleep { Text("Your sleep comes from Apple Health. Usual for you: \(hours(usual)).") }
                        else { Text("Your sleep comes from Apple Health.") }
                    }
                    Text("The gym comes from your log of yesterday and today. You can change both.")
                }
            }
        }
    }

    private func name(_ change: RunChange) -> String {
        switch change {
        case .keep: String(localized: "Run as planned")
        case .easier(let metres): String(localized: "Easy run of \(kilometres(metres)) instead")
        case .shorter(let metres): String(localized: "Shorter: \(kilometres(metres))")
        case .move(let day): String(localized: "Move it to \(nearDay(day))")
        case .rest: String(localized: "Rest today")
        }
    }

    private func symbol(_ change: RunChange) -> String {
        switch change {
        case .keep: "figure.run"
        case .easier: "tortoise"
        case .shorter: "minus.circle"
        case .move: "calendar"
        case .rest: "bed.double"
        }
    }

    private func fill() async {
        model.problem = nil
        me.legs = log.legLoad(now: .now)
        guard model.readsSleep, let nights = try? await Health.sleep(now: .now), let last = nights.last else { return }
        (me.sleep, me.usualSleep, sleepIsFromHealth) = ((last * 10).rounded() / 10, nights.usual, true)
    }

    private func read() async {
        (isReading, note, isTyping) = (true, nil, false)
        defer { isReading = false }
        let text = words.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            guard let feeling = try await FeelingReader.read(String(text.prefix(500))) else { return }
            let before = me
            me.add(feeling, from: text)
            let found = [me.hasPain && !before.hasPain ? String(localized: "pain") : nil, me.isIll && !before.isIll ? String(localized: "ill") : nil,
                         me.soreness != before.soreness ? (me.soreness == .very ? String(localized: "very sore legs") : String(localized: "a bit sore")) : nil,
                         me.isTired && !before.isTired ? String(localized: "very tired") : nil, me.minutes != before.minutes ? me.minutes.map { String(localized: "\(duration($0)) for a run") } : nil].compactMap(\.self)
            note = found.isEmpty ? String(localized: "Nothing new found in your words. Tap your answers yourself.") : String(localized: "Filled in: \(listed(found)). Is that right? You can change it.")
        } catch {
            note = String(localized: "The model could not read this. Tap your answers yourself.")
        }
    }

    private func accept(_ change: RunChange) async {
        if change == .keep {
            model.checkedIn.add(workout)
            return dismiss()
        }
        guard await model.save(workout.body.after(change), id: workout.id) else { return }
        model.checkedIn.add(workout)
        accepted = change
    }

    private func undo() async {
        guard await model.save(workout.body, id: workout.id) else { return }
        model.checkedIn.remove(workout)
        accepted = nil
    }
}

/// Opens the check-in for today's run.
struct CheckInButton: View {
    let onOpen: () -> Void

    var body: some View {
        Button("How are you today?", systemImage: "heart.text.square", action: onOpen).accessibilityHint("Checks if today's run fits how you are")
    }
}
