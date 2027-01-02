import KliftKit
import SwiftUI

/// The day lifting is added to.
struct LiftingDay: Identifiable {
    let day: String
    var id: String { day }
    init(_ day: String) { self.day = day }
}

/// "Add lifting" (klift-ios #127): one tap on a row puts a gym day on the schedule, with that routine or without one. No red button: nothing here
/// is done now.
struct LiftingDayView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State var day: String
    @State private var isMakingRoutine = false
    /// What Klift made and you want to change first. The editor opens after the maker is gone: two at once don't show.
    @State private var made: RoutineDraft?
    /// The routine the maker or the editor saved. It goes on the day once that screen is gone.
    @State private var chosen: Routine?

    var body: some View {
        NavigationStack {
            Form {
                if let problem = model.problem { Problem(problem) }
                if let log = model.log { rows(log) }
            }
            .disabled(model.isBusy)
            .navigationTitle("Add lifting")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(model.isBusy) } }
        }
        .interactiveDismissDisabled(model.isBusy)
        .onAppear { model.problem = nil }
        .sheet(isPresented: $isMakingRoutine, onDismiss: {
            model.problem = nil
            if let made { model.writeForPlan(made) }
            made = nil
            addChosen()
        }) {
            if let log = model.log { RoutineMakerView(log, onUse: { chosen = $0 }) { made = $0 } }
        }
        .sheet(isPresented: Binding { model.routineDraft != nil && model.isRoutineForPlan } set: { if !$0 { model.routineDraft = nil } }, onDismiss: {
            model.problem = nil
            addChosen()
        }) {
            RoutineEditor { chosen = $0 }
        }
    }

    @ViewBuilder private func rows(_ log: Log) -> some View {
        let due = DueMuscles(log, now: model.now), suggested: Routine? = if case .routine(let routine) = due.suggestion?.source { routine } else { nil }
        let there = log.toDo(on: day), lifted = log.entries.contains { $0.performedOn == day }
        // A gym day of the weekly plan gives way to the one added here
        let replaced = there.filter { $0.isWeekly && $0.body.kind == .gym }, also = there.filter { !($0.isWeekly && $0.body.kind == .gym) }
        Section {
            DatePicker("Date", selection: Binding { calendarDate(day) ?? .now } set: { day = calendarDay($0) }, in: Calendar.current.startOfDay(for: .now)..., displayedComponents: .date)
            if lifted { Text("You lifted that day already").foregroundStyle(Color.quiet) }
            else if !replaced.isEmpty { Text("In place of \(replaced.map(\.body.name).joined(separator: ", ")) that day").foregroundStyle(Color.quiet) }
            if !also.isEmpty { Text("Also that day: \(also.map(\.body.name).joined(separator: ", "))").foregroundStyle(Color.quiet) }
        }
        Group {
            if let suggested { Section("Klift suggests") { routineRow(suggested, log) } }
            let others = log.routines.filter { $0.id != suggested?.id }
            if !others.isEmpty { Section("Your routines") { ForEach(others) { routineRow($0, log) } } }
            Section {
                if !log.routineGroups.isEmpty { row(String(localized: "Suggest a routine"), "list.bullet.rectangle") { isMakingRoutine = true } }
                row(String(localized: "Decide on the day"), "calendar") { Task { await add(nil) } }
            }
        }
        .disabled(lifted) // it would count as done at once
    }

    private func routineRow(_ routine: Routine, _ log: Log) -> some View {
        Button { Task { await add(routine) } } label: {
            HStack(spacing: 12) {
                KindIcon(symbol: "dumbbell", isDone: false)
                InfoRow(title: routine.name, detail: log.contents(of: routine))
            }
        }
        .foregroundStyle(Color.primary)
    }

    private func row(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                KindIcon(symbol: symbol, isDone: false)
                InfoRow(title: title)
            }
        }
        .foregroundStyle(Color.primary)
    }

    private func addChosen() {
        guard let routine = chosen else { return }
        chosen = nil
        Task { await add(routine) }
    }

    private func add(_ routine: Routine?) async {
        guard let log = model.log else { return }
        var plan = PlannedBody(on: day, .gym)
        plan.choose(routine, in: log)
        if await model.save(plan) { dismiss() }
    }
}
