import KliftKit
import SwiftUI

/// "Coming up" with what you can do about it in a menu, so the list has only plans (klift ADR 0061).
struct ComingUpHeader: View {
    @Environment(AppModel.self) private var model
    let log: Log
    let onAdd: () -> Void
    let onOpen: (Route) -> Void

    var body: some View {
        HStack {
            Text("Coming up")
            Spacer()
            if log.hasSchedule || log.showsRuns || !log.gymDays.isEmpty { // else it would only repeat the row under it
                Menu {
                    if let day = log.nextDayForLifting(now: model.now) { Button("Add lifting", systemImage: "dumbbell") { model.liftingDay = LiftingDay(day) } }
                    if log.hasSchedule { Button("Add to schedule", systemImage: "calendar.badge.plus", action: onAdd) }
                    if log.showsRuns { Button("Log a run", systemImage: "figure.run") { model.runDraft = RunDraft(today: calendarDay(.now)) } }
                    if log.gymWeek != nil { Button(log.gymDays.isEmpty ? "Plan gym week" : "Gym week", systemImage: "dumbbell") { onOpen(.gymWeek) } }
                    if log.plansRuns { Button(log.hasRunPlan(now: .now) ? "Plan runs again" : "See the runs Klift proposes", systemImage: "calendar") { onOpen(.runPlan) } }
                } label: {
                    Image(systemName: "plus").fontWeight(.semibold).frame(width: 44, height: 44).contentShape(.rect)
                }
                .menuStyle(.button).buttonStyle(.plain)
                .padding(.vertical, -10).padding(.trailing, -12)
                .accessibilityLabel("Plan or log")
            }
        }
    }
}

/// Only what asks for something: nothing is planned yet, or the four weeks are over. The rest is in the menu.
struct PlanningRows: View {
    @Environment(AppModel.self) private var model
    let log: Log
    let isEmpty: Bool

    var body: some View {
        if log.gymWeek != nil, log.wantsNewGymWeek(now: model.now) || (isEmpty && log.gymDays.isEmpty) {
            NavigationLink(value: Route.gymWeek) { Label(log.gymDays.isEmpty ? "Plan gym week" : "Four weeks done: new exercises?", systemImage: "dumbbell") }
        }
        if log.plansRuns, !log.hasRunPlan(now: .now) { NavigationLink("See the runs Klift proposes", value: Route.runPlan) }
        if isEmpty, log.hasSchedule { Text("Nothing planned").foregroundStyle(Color.quiet) }
    }
}

/// The days you lift, every week, each with a routine (klift ADR 0056). Klift can make the routines.
struct GymWeekView: View {
    @Environment(AppModel.self) private var model
    @State private var days: [GymDay] = []
    @State private var isMaking = false

    var body: some View {
        List {
            if let problem = model.problem { Problem(problem) }
            if let log = model.log {
                if log.wantsNewGymWeek(now: model.now) {
                    Section { Text("You did these routines for four weeks. Other exercises keep it interesting, and it is just as good to go on with these.") }
                }
                Section {
                    ForEach(1...7, id: \.self) { GymDayRow(weekday: $0, log: log, days: $days, today: calendarDay(model.now)) }
                } header: {
                    Text("Every week")
                } footer: {
                    Note { Text("In the Calendar you can change, move or skip one date. The other weeks stay as they are.") }
                }
                if !log.routineGroups.isEmpty {
                    Section {
                        Button("Suggest routines", systemImage: "list.bullet.rectangle") { isMaking = true }
                    } footer: {
                        Note { Text("One for each gym day. Nothing is saved before you have seen them.") }
                    }
                }
            }
        }
        .disabled(model.isBusy)
        .navigationTitle("Gym week")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            if days != model.log?.gymDays ?? [] {
                Button { Task { await model.saveGymWeek(GymWeekBody(days)) } } label: { Text("Save gym week").font(.title3.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 40) }
                    .mainAction().disabled(model.isBusy).padding(.horizontal).padding(.bottom, 8)
            }
        }
        .onChange(of: model.log?.gymDays, initial: true) { days = model.log?.gymDays ?? [] }
        .onAppear { model.problem = nil }
        .sheet(isPresented: $isMaking) { if let log = model.log { GymWeekMakerView(log, days: Set(days.map(\.weekday))) } }
    }
}

func weekdayName(_ weekday: Int) -> String { (calendarDate(thisWeek(.now)[weekday - 1]) ?? .now).formatted(.dateTime.weekday(.wide)).firstUppercased } // Spanish days are lower case

private struct GymDayRow: View {
    private enum Choice: Hashable { case free, gym, routine(UUID) }

    let weekday: Int
    let log: Log
    @Binding var days: [GymDay]
    let today: String

    var body: some View {
        let day = days.first { $0.weekday == weekday }, routine = day.flatMap(log.routine), others = (log.profile?.training(on: weekday) ?? []).filter { $0 != tr("Lifting") }
        let value = day == nil ? String(localized: "No gym") : routine?.name ?? String(localized: "Gym, no routine")
        Menu {
            Picker(weekdayName(weekday), selection: choice) {
                Text("No gym").tag(Choice.free)
                Text("Gym, no routine").tag(Choice.gym)
                ForEach(log.routines.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }) { Text($0.name).tag(Choice.routine($0.id)) }
            }
            .pickerStyle(.inline)
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(weekdayName(weekday)).font(.headline)
                    if !others.isEmpty { Text(listed(others)).font(.subheadline).foregroundStyle(Color.quiet) }
                }
                Spacer(minLength: 0)
                Text(value).multilineTextAlignment(.trailing).foregroundStyle(day == nil ? AnyShapeStyle(Color.quiet) : AnyShapeStyle(.primary))
                Image(systemName: "chevron.up.chevron.down").font(.footnote).foregroundStyle(Color.quiet)
            }
            .contentShape(.rect)
        }
        .tint(.primary)
        .accessibilityLabel(weekdayName(weekday))
        .accessibilityValue(([value] + others).joined(separator: ", "))
    }

    private var choice: Binding<Choice> {
        Binding {
            guard let day = days.first(where: { $0.weekday == weekday }) else { return .free }
            return log.routine(of: day).map { .routine($0.id) } ?? .gym
        } set: { new in
            var left = days.filter { $0.weekday != weekday }
            switch new {
            case .free: break
            case .gym: left.append(GymDay(weekday: weekday, startsOn: today))
            case .routine(let id):
                if let same = log.gymDays.first(where: { $0.weekday == weekday && $0.routineId == id }) { left.append(same) } // back to how it was saved
                else { left.append(GymDay(weekday: weekday, routineId: id, startsOn: today)) }
            }
            days = left.sorted { $0.weekday < $1.weekday }
        }
    }
}

/// A routine for every gym day, made by the rules of `GymWeekPlan`. It shows at once, and is saved when you accept it.
private struct GymWeekMakerView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    // the same answers as "Make me a routine"
    @AppStorage("makerSetup") private var setup = RoutineMaker.Setup.gym
    @AppStorage("makerMinutes") private var minutes = 45
    @AppStorage("makerNoBarbell") private var noBarbell = false
    @AppStorage("makerOneSided") private var oneSided = false
    @State private var isNew: Bool
    @State private var days: Set<Int>
    @State private var week: GymWeekPlan?
    private let log: Log

    init(_ log: Log, days: Set<Int>) {
        self.log = log
        _days = State(initialValue: days)
        _isNew = State(initialValue: RoutineMaker.looksNew(log))
    }

    private struct Answers: Equatable { let wish: RoutineMaker.Wish; let days: Set<Int> }
    private var answers: Answers { Answers(wish: .init(minutes: minutes, setup: setup, isNew: isNew, noBarbell: setup == .gym && noBarbell, oneSided: oneSided), days: days) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 6) { ForEach(1...7, id: \.self) { chip($0) } }.padding(.vertical, 4)
                } header: {
                    Text("On which days do you lift?")
                } footer: {
                    Note { Text(split) }
                }
                Section {
                    Picker("Time", selection: $minutes) { ForEach(RoutineMaker.times, id: \.self) { Text("\($0) min").tag($0) } }.pickerStyle(.segmented)
                    Picker("You have", selection: $setup) { ForEach(RoutineMaker.Setup.allCases) { Text($0.name).tag($0) } }
                    if setup == .gym { Toggle("Dumbbells instead of a barbell", isOn: $noBarbell) }
                    Toggle("One arm or leg at a time", isOn: $oneSided)
                    Toggle("New to lifting", isOn: $isNew)
                }
                ForEach(week?.days ?? []) { section($0) }
                if week?.days.isEmpty == false {
                    Section {} footer: {
                        Note {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Take a weight you could lift 2 or 3 more times. Keep the same routines for four weeks.")
                                if log.gymDays.contains(where: { log.routine(of: $0) != nil }) { Text("These take the place of the routines on your gym days. The old ones stay in the Library.") }
                                Text("This is for healthy adults. With an injury, an illness or a pregnancy, or under 18, ask a professional first.")
                            }
                        }
                    }
                }
            }
            .disabled(model.isBusy)
            .safeAreaInset(edge: .bottom) { if let week, week.days.contains(where: { $0.made != nil }) { accept(week) } }
            .onChange(of: answers, initial: true) { week = GymWeekPlan(days, answers.wish, log: log, now: model.now) }
            .navigationTitle("Suggest routines")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(model.isBusy) } }
        }
        .interactiveDismissDisabled(model.isBusy)
        .onAppear { model.problem = nil }
    }

    private var split: String {
        switch days.count {
        case 0: String(localized: "Choose your days, and the routines show below.")
        case 1: String(localized: "Your whole body in one session.")
        case 2, 3: String(localized: "Your whole body every time, with other exercises on each day.")
        case 4: String(localized: "Upper and lower body in turn, so each gets two days.")
        case 5: String(localized: "Upper and lower body, then chest and shoulders, back and arms, and legs.")
        case 6: String(localized: "Chest and shoulders, back and arms, and legs, each on two days.")
        default: String(localized: "Six days with a routine. The seventh has none: rest is part of training.")
        }
    }

    private func chip(_ weekday: Int) -> some View {
        let isOn = days.contains(weekday), date = calendarDate(thisWeek(.now)[weekday - 1]) ?? .now
        return Button { if isOn { days.remove(weekday) } else { days.insert(weekday) } } label: {
            Text(date.formatted(.dateTime.weekday(.narrow))).fontWeight(.semibold).foregroundStyle(isOn ? Color.onAccent : Color.primary)
                .frame(maxWidth: .infinity, minHeight: 44).background(isOn ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.fill.tertiary), in: .rect(cornerRadius: 10))
        }
        .buttonStyle(.borderless)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge) // seven in a row
        .accessibilityLabel(weekdayName(weekday))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func section(_ day: GymWeekPlan.Day) -> some View {
        Section {
            if let made = day.made {
                ForEach(made.routine.items) { item in
                    HStack(spacing: 12) {
                        LiftPicture(exercise: item.exercise)
                        InfoRow(title: item.exercise.shownName, detail: item.text)
                    }
                    .accessibilityElement(children: .combine)
                }
                if day.choices.count > 1 {
                    Button { week?.change(day.weekday) } label: {
                        HStack {
                            Label("Other exercises", systemImage: "shuffle")
                            Spacer()
                            Text("\(day.index + 1) of \(day.choices.count)").monospacedDigit().foregroundStyle(Color.quiet)
                        }
                    }
                    .accessibilityLabel("Other exercises for \(weekdayName(day.weekday))")
                }
            } else {
                Text(day.kind == nil ? "No routine. A day to rest, or to do what you like." : "There are too few exercises for this day with what you have.").foregroundStyle(Color.quiet)
            }
        } header: {
            LabeledContent(day.name.isEmpty ? weekdayName(day.weekday) : "\(weekdayName(day.weekday)): \(day.name)", value: day.made.map { String(localized: "About \(duration($0.routine.minutes))") } ?? "")
        }
    }

    private func accept(_ week: GymWeekPlan) -> some View {
        VStack(spacing: 8) {
            if let problem = model.problem { Problem(problem).padding(12).background(.background, in: .rect(cornerRadius: 12)) }
            Button { Task { if await model.accept(week) { dismiss() } } } label: {
                VStack(spacing: 2) {
                    Text("Save gym week").font(.title3.weight(.semibold))
                    Text(counted(week.days.count { $0.made != nil }, .routine)).font(.subheadline)
                }
                .frame(maxWidth: .infinity, minHeight: 40)
            }
            .mainAction()
            .disabled(model.isBusy)
        }
        .padding(.horizontal).padding(.bottom, 8)
    }
}
