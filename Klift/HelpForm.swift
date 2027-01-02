import KliftKit
import SwiftUI

extension HelpLevel {
    var name: String {
        switch self {
        case .lifts: String(localized: "Weights only")
        case .journal: String(localized: "Weights and runs")
        case .runs, .coach: String(localized: "Klift plans your runs")
        }
    }
    var detail: String {
        switch self {
        case .lifts: String(localized: "A journal for lifting and WODs, as now.")
        case .journal: String(localized: "Log runs too, and plan your own week.")
        case .runs, .coach: String(localized: "Runs that fit around the rest of your training. You see every plan before it is saved.")
        }
    }
}

/// The first questions: how much help you want, and what to plan around. Only a run plan needs more than the first one.
struct HelpForm: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var profile: TrainingProfile
    @State private var weekly: String
    @State private var longest: String
    @State private var raceDay: Date?
    @State private var goalHours: String
    @State private var goalMinutes: String
    @State private var paceMinutes: String
    @State private var paceSeconds: String
    /// The goal is typed as a pace. The server only knows the time.
    @State private var isPace: Bool
    @State private var problem: String?
    private let onSaved: (TrainingProfile) -> Void

    init(_ known: TrainingProfile?, onSaved: @escaping (TrainingProfile) -> Void = { _ in }) {
        var profile = known ?? TrainingProfile(level: .journal)
        if profile.level == .coach { profile.level = .runs }
        if profile.runsPerWeek == 0 { profile.runsPerWeek = 3 }
        _profile = State(initialValue: profile)
        _weekly = State(initialValue: profile.weeklyRunM.map { plain(Double($0) / 1000) } ?? "") // data
        _longest = State(initialValue: profile.longestRunM.map { plain(Double($0) / 1000) } ?? "") // data
        _raceDay = State(initialValue: profile.goalOn.flatMap(calendarDate))
        _goalHours = State(initialValue: profile.goalTimeS.map { String($0 / 3600) } ?? "")
        _goalMinutes = State(initialValue: profile.goalTimeS.map { String(format: "%02d", $0 / 60 % 60) } ?? "")
        let pace = profile.goalTimeS.flatMap(profile.goal.pace)
        _paceMinutes = State(initialValue: pace.map { String($0 / 60) } ?? "")
        _paceSeconds = State(initialValue: pace.map { String(format: "%02d", $0 % 60) } ?? "")
        _isPace = State(initialValue: profile.goalTimeS.map { $0 % 60 != 0 } ?? false) // a time is typed in whole minutes
        self.onSaved = onSaved
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("How much help do you want?") {
                    ForEach(HelpLevel.offered) { level in
                        Button { profile.level = level } label: {
                            HStack {
                                InfoRow(title: level.name, detail: level.detail)
                                Image(systemName: profile.level == level ? "checkmark.circle.fill" : "circle")
                                    .font(.title3).foregroundStyle(profile.level == level ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary))
                            }
                        }
                        .tint(.primary)
                        .accessibilityAddTraits(profile.level == level ? .isSelected : [])
                    }
                }
                if profile.level == .runs { questions }
            }
            .disabled(model.isBusy)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Training")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { Task { await save() } }.disabled(model.isBusy) }
            }
        }
        .onAppear { model.problem = nil }
        // an alert, because the form is longer than the screen: a line at its top would not be seen
        .alert("Not saved", isPresented: Binding { problem != nil } set: { if !$0 { problem = nil } }) { Button("OK") {} } message: { Text(problem ?? "") }
    }

    @ViewBuilder private var questions: some View {
        Section {
            ForEach(1...7, id: \.self) { DayRow(day: $0, profile: $profile) }
            if profile.does(.other) {
                TextField("What is \u{201C}Something else\u{201D}?", text: Binding { profile.otherDays?.first { $0.kind == .other }?.title ?? "" } set: { profile.setTitle($0) })
            }
            ForEach(ActivityKind.allCases.filter { $0.asksAboutLegs && profile.does($0) }) { kind in
                Toggle(kind == .other ? String(localized: "Tired legs after it?") : String(localized: "Tired legs after \(kind.name.lowercased())?"), isOn: Binding { profile.otherDays?.first { $0.kind == kind }?.tiredLegs == true } set: { profile.setTiredLegs($0, after: kind) })
            }
        } header: {
            Text("What do you do on which day?")
        } footer: {
            Note {
                Text("Runs go on your free days first. Long and hard runs stay away from WODs and functional fitness.")
            }
        }
        Section {
            Stepper("\(counted(profile.runsPerWeek, .run)) a week", value: $profile.runsPerWeek, in: 1...6)
            number(String(localized: "Km a week now"), "20", $weekly.number)
            number(String(localized: "Longest run now, km"), "8", $longest.number)
        } header: {
            Text("Running")
        } footer: {
            Note {
                Text("The plan starts from this. After three weeks of logging it uses your real runs.")
            }
        }
        Section {
            Picker("Goal", selection: $profile.goal) { ForEach(RunGoal.allCases) { Text($0.name).tag($0) } }
            if profile.goal.isRace {
                Toggle("There is a race date", isOn: Binding { raceDay != nil } set: { raceDay = $0 ? Calendar.current.date(byAdding: .weekOfYear, value: 12, to: .now) : nil })
                if let day = raceDay { DatePicker("Race", selection: Binding { day } set: { raceDay = $0 }, displayedComponents: .date) }
                Picker("Set a goal", selection: $isPace) {
                    Text("Goal time").tag(false)
                    Text("Goal pace").tag(true)
                }
                .pickerStyle(.segmented)
                .onChange(of: isPace) { convert() }
                if isPace {
                    pair(String(localized: "Pace per km"), ("min", String(localized: "Pace minutes"), $paceMinutes), (String(localized: "sec"), String(localized: "Pace seconds"), $paceSeconds))
                } else {
                    pair(String(localized: "Time"), ("h", String(localized: "Goal hours"), $goalHours), ("min", String(localized: "Goal minutes"), $goalMinutes))
                }
                if case .some(.some(let time)) = goalTime, let pace = profile.goal.pace(forTime: time) {
                    Text(isPace ? "That is a time of \(clock(time))." : "That is \(clock(pace)) per km.").foregroundStyle(Color.quiet)
                }
            }
        } header: {
            Text("Goal")
        } footer: {
            Note {
                if profile.goal.isRace { Text("A goal time sets your paces. Without one they come from your runs.") }
            }
        }
    }

    private func number(_ label: String, _ hint: String, _ text: Binding<String>) -> some View {
        LabeledContent(label) { TextField(hint, text: text).keyboardType(.decimalPad).multilineTextAlignment(.trailing).monospacedDigit() }
    }

    private func pair(_ name: String, _ first: (hint: String, label: String, text: Binding<String>), _ second: (hint: String, label: String, text: Binding<String>)) -> some View {
        LabeledContent(name) {
            HStack(spacing: 4) {
                TextField(first.hint, text: first.text).frame(width: 44).accessibilityLabel(first.label)
                Text(":").foregroundStyle(Color.quiet)
                TextField(second.hint, text: second.text).frame(width: 44).accessibilityLabel(second.label)
            }
            .keyboardType(.numberPad).multilineTextAlignment(.center).monospacedDigit()
        }
    }

    /// The goal in seconds. `.some(nil)` is no goal, nil is one that can't be right.
    private var goalTime: Int?? { goal(asPace: isPace) }

    private func goal(asPace isPace: Bool) -> Int?? {
        guard profile.goal.isRace else { return .some(nil) }
        let (big, small) = isPace ? (paceMinutes, paceSeconds) : (goalHours, goalMinutes)
        if (big + small).trimmingCharacters(in: .whitespaces).isEmpty { return .some(nil) }
        guard let a = big.isEmpty ? 0 : Int(big), let b = small.isEmpty ? 0 : Int(small), a >= 0, (0...59).contains(b) || (!isPace && a == 0) else { return nil }
        let time = isPace ? profile.goal.time(atPace: a * 60 + b) ?? 0 : (a * 60 + b) * 60
        return (600...43_200).contains(time) && (120...1200).contains(profile.goal.pace(forTime: time) ?? 0) ? .some(time) : nil
    }

    /// Switching keeps the goal: the other fields get the same one.
    private func convert() {
        guard case .some(.some(let time)) = goal(asPace: !isPace), let pace = profile.goal.pace(forTime: time) else { return }
        if isPace { (paceMinutes, paceSeconds) = (String(pace / 60), String(format: "%02d", pace % 60)) }
        else { (goalHours, goalMinutes) = (String((time + 30) / 3600), String(format: "%02d", (time + 30) / 60 % 60)) }
    }

    private func save() async {
        var answers = profile
        problem = nil
        if answers.level == .runs {
            if answers.otherDays?.contains(where: { $0.kind == .other && $0.title.trimmingCharacters(in: .whitespaces).isEmpty }) == true { problem = String(localized: "Say what \u{201C}Something else\u{201D} is, or take it off."); return }
            func metres(_ text: String, _ most: Double) -> Int?? {
                if text.trimmingCharacters(in: .whitespaces).isEmpty { return .some(nil) }
                return parseNumber(text).flatMap { (0...most).contains($0) ? .some(Int(($0 * 1000).rounded())) : nil }
            }
            guard let a = metres(weekly, 300), let b = metres(longest, 100) else { problem = String(localized: "Check the distances. A week goes up to 300 km and one run up to 100 km."); return }
            (answers.weeklyRunM, answers.longestRunM) = (a, b)
            answers.goalOn = answers.goal.isRace ? raceDay.map(calendarDay) : nil
            guard let time = goalTime else { problem = isPace ? String(localized: "Check the goal pace: minutes and seconds per km, such as 5 and 12.") : String(localized: "Check the goal time: hours and minutes, such as 1 and 50."); return }
            answers.goalTimeS = time
        }
        if await model.save(answers) {
            dismiss()
            onSaved(answers)
        } else {
            problem = model.problem
        }
    }
}

/// One day of the week, with everything someone does on it. The menu stays open, because a day can have more than one.
private struct DayRow: View {
    let day: Int
    @Binding var profile: TrainingProfile

    var body: some View {
        let name = (calendarDate(thisWeek(.now)[day - 1]) ?? .now).formatted(.dateTime.weekday(.wide)), chosen = profile.training(on: day)
        Menu {
            Toggle("Lifting", isOn: isOn(\.gymDays))
            Toggle("WOD", isOn: isOn(\.wodDays))
            ForEach(ActivityKind.allCases.filter { $0 != .stretching }) { kind in Toggle(kind.name, isOn: Binding { profile.does(kind, on: day) } set: { _ in profile.toggle(kind, on: day) }) }
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(name.firstUppercased)
                Spacer(minLength: 0)
                Text(chosen.isEmpty ? String(localized: "Free") : listed(chosen)).multilineTextAlignment(.trailing).foregroundStyle(chosen.isEmpty ? AnyShapeStyle(Color.quiet) : AnyShapeStyle(.primary))
                Image(systemName: "chevron.up.chevron.down").font(.footnote).foregroundStyle(Color.quiet)
            }
            .contentShape(.rect)
        }
        .menuActionDismissBehavior(.disabled)
        .tint(.primary)
        .accessibilityLabel(name.firstUppercased)
        .accessibilityValue(chosen.isEmpty ? String(localized: "Free") : listed(chosen))
    }

    private func isOn(_ days: WritableKeyPath<TrainingProfile, [Int]>) -> Binding<Bool> {
        Binding { profile[keyPath: days].contains(day) } set: { on in profile[keyPath: days] = on ? (profile[keyPath: days] + [day]).sorted() : profile[keyPath: days].filter { $0 != day } }
    }
}

/// The card at the top of Today until the questions are answered, or closed on this iPhone. It never blocks a session.
struct HelpCard: View {
    @AppStorage("helpCardClosed") private var isClosed = false
    let onOpen: () -> Void

    var body: some View {
        if !isClosed {
            Section {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Do you run too?").font(.headline)
                    Text("Klift can log your runs, or plan them around the rest of your training.").foregroundStyle(Color.quiet)
                    HStack {
                        Button("Set up", action: onOpen).filledAction()
                        Button("Not now") { isClosed = true }.buttonStyle(.bordered)
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }
}

/// Asks once on this iPhone, for example after Klift was installed again: the answers about training come from the server, but not this one.
/// Who said yes to runs before there were other workouts is asked about those once more (klift ADR 0070).
struct HealthCard: View {
    @Environment(AppModel.self) private var model
    @State private var isAsking = false

    var body: some View {
        if Health.isAvailable {
            if !model.hasAnsweredHealth {
                card(String(localized: "Use Apple Health?"), model.log?.showsRuns == true ? String(localized: "Workouts and runs from your watch come in by themselves, and \"How are you today?\" knows how long you slept. Your sleep stays on this iPhone.")
                        : String(localized: "Workouts from your watch come in by themselves."),
                     turnOn: { await model.turnOnHealth() }, notNow: model.leaveHealthOff)
            } else if model.readsHealth, model.readsWorkouts == nil {
                card(String(localized: "Your other workouts too?"), String(localized: "Strength training, cycling, yoga and more from Apple Health."),
                     turnOn: { await model.setReadsWorkouts(true) }, notNow: { Task { await model.setReadsWorkouts(false) } })
            }
        }
    }

    private func card(_ title: String, _ text: String, turnOn: @escaping () async -> Void, notNow: @escaping () -> Void) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 12) {
                Text(title).font(.headline)
                Text(text).foregroundStyle(Color.quiet)
                if let note = model.healthNote { Text(note) }
                HStack {
                    Button("Turn on") {
                        isAsking = true
                        Task {
                            await turnOn()
                            isAsking = false
                        }
                    }
                    .filledAction()
                    Button("Not now", action: notNow).buttonStyle(.bordered)
                }
                .disabled(isAsking)
            }
            .padding(.vertical, 4)
        }
    }
}

struct HealthSection: View {
    @Environment(AppModel.self) private var model

    /// The runs and the check-in are for who has to do with running. The other workouts are for everyone.
    private var runs: Bool { model.log?.showsRuns == true }

    var body: some View {
        if Health.isAvailable {
            Section {
                if runs {
                    Toggle("Read runs from Apple Health", isOn: Binding { model.readsHealth } set: { on in Task { await model.setReadsHealth(on) } })
                        .disabled(model.isReadingHealth)
                }
                Toggle("Read other workouts from Apple Health", isOn: Binding { model.readsWorkouts == true } set: { on in Task { await model.setReadsWorkouts(on) } })
                    .disabled(model.isReadingHealth)
                if runs { Toggle("Use sleep in the check-in", isOn: Binding { model.readsSleep } set: { on in Task { await model.setReadsSleep(on) } }) }
                RouteSwitch()
                if let note = model.healthNote { Text(note).foregroundStyle(Color.quiet) }
            } footer: {
                Note {
                    Text([String(localized: "Garmin Connect and the Apple Watch can put your workouts there. Klift reads those of the last eight weeks, and new ones when you open the app: each only if its switch is on. Walks are left out."),
                          runs ? String(localized: "Your sleep is only read on this iPhone, when you open \"How are you today?\", and never sent or kept.") : "",
                          runs && model.log?.knowsRoutes == true ? String(localized: "Routes are kept in your account, and can show where you live.") : "",
                          String(localized: "Klift writes nothing to Apple Health.")].filter { !$0.isEmpty }.joined(separator: " "))
                }
            }
        }
    }
}
