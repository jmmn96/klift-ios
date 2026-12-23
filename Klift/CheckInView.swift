import KliftKit
import SwiftUI

/// How you are today, and what that means for today's run. Fixed rules decide; you accept. What you fill in is not kept.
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
    @FocusState private var isTyping: Bool

    var body: some View {
        let advice = log.advice(for: workout, me, now: .now)
        NavigationStack {
            Form {
                if let problem = model.problem { Problem(problem) }
                if FeelingReader.isAvailable {
                    Section {
                        TextField("Calves very sore, slept badly…", text: $words, axis: .vertical).lineLimit(2...5).focused($isTyping)
                        Button { Task { await read() } } label: {
                            HStack { Label("Fill in from my words", systemImage: "text.badge.checkmark"); if isReading { Spacer(); ProgressView() } }
                        }
                        .disabled(isReading || words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        if let note { Text(note).foregroundStyle(Color.quiet) }
                    } header: {
                        Text("How do you feel?")
                    } footer: {
                        Note {
                            Text("Apple's model on this iPhone reads your words and fills in the answers below. Check them: it can be wrong. Your words are not sent or kept.")
                        }
                    }
                }
                Section {
                    Picker("Sore legs", selection: $me.soreness) { ForEach(Soreness.allCases) { Text($0.name).tag($0) } }
                    Toggle("Very tired", isOn: $me.isTired)
                    Toggle("Pain", isOn: $me.hasPain)
                    Toggle("Ill", isOn: $me.isIll)
                    Picker("Time for a run", selection: $me.minutes) {
                        Text("Enough").tag(Int?.none)
                        ForEach(times, id: \.self) { Text(duration($0)).tag(Int?.some($0)) }
                    }
                }
                nightAndGym
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(name(advice.change)).font(.title2.weight(.semibold))
                        ForEach(advice.why, id: \.self) { Text($0).foregroundStyle(Color.quiet) }
                    }
                    .padding(.vertical, 4)
                    .accessibilityElement(children: .combine)
                    Button { Task { await accept(advice.change) } } label: { Text(advice.change == .keep ? "Keep it" : "Change it").fontWeight(.semibold).frame(maxWidth: .infinity) }
                        .mainAction()
                    ForEach(advice.others, id: \.self) { other in Button(name(other), systemImage: symbol(other)) { Task { await accept(other) } } }
                } header: {
                    Text("Today: \(workout.body.name)")
                } footer: {
                    Note {
                        Text("Fixed rules, not AI, and no medical advice. Only today's run changes.")
                    }
                }
            }
            .disabled(model.isBusy)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("How are you today?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
        .task { await fill() }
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
                    Text("The gym comes from your log of yesterday and today, against your own leg days. You can change both.")
                }
            }
        }
    }

    private func name(_ change: RunChange) -> String {
        switch change {
        case .keep: "Run as planned"
        case .easier(let metres): "Easy run of \(kilometres(metres)) instead"
        case .shorter(let metres): "Shorter: \(kilometres(metres))"
        case .move(let day): "Move it to \(calendarDate(day)?.formatted(.dateTime.weekday(.wide)) ?? day)"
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
            note = found.isEmpty ? "Nothing new found in your words. Tap your answers below." : "Filled in: \(found.formatted(.list(type: .and))). Is that right? Change it below."
        } catch {
            note = "The model could not read this. Tap your answers below."
        }
    }

    private func accept(_ change: RunChange) async {
        if change == .keep { return dismiss() }
        if await model.save(workout.body.after(change), id: workout.id) { dismiss() }
    }
}

/// Opens the check-in for today's run.
struct CheckInButton: View {
    let workout: PlannedWorkout
    let log: Log
    @State private var isOpen = false

    var body: some View {
        Button("How are you today?", systemImage: "heart.text.square") { isOpen = true }
            .accessibilityHint("Checks if today's run fits how you are")
            .sheet(isPresented: $isOpen) { CheckInView(workout: workout, log: log) }
    }
}
