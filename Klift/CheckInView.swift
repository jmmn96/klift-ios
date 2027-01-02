import KliftKit
import SwiftUI

/// How you are today, and what that means for today's run and the ones after it. Fixed rules decide; you accept. What you fill in is not kept. The first page has only what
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
    /// The runs after today change with it, unless you say no (klift ADR 0077).
    @State private var changesNext = true
    /// The runs that changed with what you accepted.
    @State private var next: [NextRun] = []
    /// The plan as it was before the first try to change it, and the runs that were sent. Undo goes back to this, also when only a part got through.
    @State private var start: Log?
    @State private var sent: [PlannedWorkout] = []
    @FocusState private var isTyping: Bool
    /// The routes that the change took off the runs, for Undo.
    @State private var lostRoutes: [UUID: RunRoute] = [:]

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
        let advice = log.advice(for: workout, me, now: .now), next = following(advice.change)
        return Form {
            if let problem = model.problem { Problem(problem) }
            Section("Sore legs") {
                Picker("Sore legs", selection: $me.soreness) { ForEach(Soreness.allCases) { Text($0.name).tag($0) } }.pickerStyle(.segmented)
                HStack(spacing: 8) {
                    sign("Very tired", $me.isTired)
                    sign("Pain", $me.hasPain)
                    sign("Ill", $me.isIll)
                }
                NavigationLink { more } label: { InfoRow(title: "Sleep, gym and time", detail: summary) }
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
                Note { Text(next.isEmpty || !changesNext ? "Only today's run changes. This isn't medical advice." : "This isn't medical advice.") }
            }
            .listRowSeparator(.hidden)
            if !next.isEmpty {
                Section("After today") {
                    Toggle("Change the next runs too", isOn: $changesNext)
                    if changesNext { ForEach(next) { InfoRow(title: $0.before.body.name, detail: result($0)) } }
                }
            }
        }
    }

    private func following(_ change: RunChange) -> [NextRun] { (start ?? log).nextRuns(after: change, of: workout, me, now: .now) }

    /// "Tomorrow: 16 km instead"
    private func result(_ run: NextRun) -> String {
        let day = nearDay(run.before.body.plannedOn), from = day.prefix(1).uppercased() + day.dropFirst()
        return switch run.change {
        case .move(let to): "\(from): moved to \(nearDay(to))"
        case .easier(let metres): "\(from): easy run of \(kilometres(metres)) instead"
        case .shorter(let metres): "\(from): \(kilometres(metres)) instead"
        case .keep, .rest: from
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
        [me.sleep.map { "Slept \(hours($0))" }, "Gym for your legs: \(me.legs.name.lowercased())", me.minutes.map { "\(duration($0)) for a run" }].compactMap(\.self).joined(separator: " · ")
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
            ScrollView { // a plan up to a race can have many
                VStack(spacing: 16) {
                    Image(systemName: symbol(change)).font(.system(size: 44, weight: .semibold)).accessibilityHidden(true)
                    Text(result(change).title).font(.title.weight(.bold)).accessibilityAddTraits(.isHeader)
                    Text(result(change).detail).foregroundStyle(Color.quiet)
                    if let problem = model.problem { Problem(problem) }
                    if !next.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("After today").font(.headline).accessibilityAddTraits(.isHeader)
                            ForEach(next) { InfoRow(title: $0.before.body.name, detail: result($0)) }
                        }
                        .padding(.top, 8)
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .defaultScrollAnchor(.center, for: .alignment)
            .scrollBounceBehavior(.basedOnSize)
            Button { dismiss() } label: { Text("Done").font(.title3.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 40) }.mainAction()
            Button { Task { await undo() } } label: { Text("Undo").frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect) }
        }
        .multilineTextAlignment(.center)
        .padding()
    }

    private func result(_ change: RunChange) -> (title: String, detail: String) {
        let run = workout.body.name
        return switch change {
        case .keep: ("Run as planned", run)
        case .easier(let metres), .shorter(let metres): ("Today: \(workout.body.after(change).runKind?.name.lowercased() ?? "run") of \(kilometres(metres))", "Instead of \(run)")
        case .move(let day): ("Moved to \(nearDay(day))", "\(run) is on that day now. You see it under Coming up, and in Calendar.")
        case .rest: ("Rest today", "\(run) is skipped.")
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
                        let usual = me.usualSleep.map { " Usual for you: \(hours($0))." } ?? ""
                        Text("Your sleep comes from Apple Health." + usual)
                    }
                    Text("The gym comes from your log of yesterday and today. You can change both.")
                }
            }
        }
    }

    private func name(_ change: RunChange) -> String {
        switch change {
        case .keep: "Run as planned"
        case .easier(let metres): "Easy run of \(kilometres(metres)) instead"
        case .shorter(let metres): "Shorter: \(kilometres(metres))"
        case .move(let day): "Move it to \(nearDay(day))"
        case .rest: "Rest today"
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
            let found = [me.hasPain && !before.hasPain ? "pain" : nil, me.isIll && !before.isIll ? "ill" : nil,
                         me.soreness != before.soreness ? (me.soreness == .very ? "very sore legs" : "a bit sore") : nil,
                         me.isTired && !before.isTired ? "very tired" : nil, me.minutes != before.minutes ? me.minutes.map { "\(duration($0)) for a run" } : nil].compactMap(\.self)
            note = found.isEmpty ? "Nothing new found in your words. Tap your answers yourself." : "Filled in: \(found.formatted(.list(type: .and))). Is that right? You can change it."
        } catch {
            note = "The model could not read this. Tap your answers yourself."
        }
    }

    private func accept(_ change: RunChange) async {
        if change == .keep {
            if start != nil { guard await putBack() else { return } } // a part of an earlier try can be there
            model.checkedIn.add(workout)
            return dismiss()
        }
        let next = changesNext ? following(change) : []
        start = start ?? log
        // what an earlier try changed, and this one doesn't, goes back to how it was
        let after = Dictionary(uniqueKeysWithValues: next.map { ($0.id, $0.after) }), known = Set(sent.map(\.id))
        sent += next.map(\.before).filter { !known.contains($0.id) }
        var plans = [(id: workout.id, body: workout.body.after(change))]
        for run in sent { plans.append((id: run.id, body: after[run.id] ?? asItWas(run))) }
        for (i, run) in zip(plans.indices, [workout] + sent) {
            // asked before anything is saved. A second try keeps what the first one got: the server may have dropped it by then
            if lostRoutes[run.id] == nil { lostRoutes[run.id] = await model.routeLost(run, changedTo: plans[i].body) }
            // and it can leave this run as far and of the same kind, moved or skipped: then it has its route again
            if plans[i].body.distanceM == run.body.distanceM, plans[i].body.runKind == run.body.runKind { plans[i].body.route = lostRoutes[run.id] }
        }
        guard await model.save(plans) else { return }
        model.checkedIn.add(workout)
        (accepted, self.next) = (change, next)
    }

    private func undo() async {
        guard await putBack() else { return }
        model.checkedIn.remove(workout)
        (accepted, next) = (nil, [])
    }

    /// Today's run and the others, as they were.
    private func putBack() async -> Bool {
        guard await model.save(([workout] + sent).map { (id: $0.id, body: asItWas($0)) }) else { return false }
        (sent, start, lostRoutes) = ([], nil, [:])
        return true
    }

    /// The run before the check-in, with the route it lost.
    private func asItWas(_ run: PlannedWorkout) -> PlannedBody {
        var body = run.body
        body.route = lostRoutes[run.id]
        return body
    }
}

/// Opens the check-in for today's run.
struct CheckInButton: View {
    let onOpen: () -> Void

    var body: some View {
        Button("How are you today?", systemImage: "heart.text.square", action: onOpen).accessibilityHint("Checks if today's run fits how you are")
    }
}
