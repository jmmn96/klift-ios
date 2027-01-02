import KliftKit
import SwiftUI

/// What you did and what you plan, in one place (klift ADR 0037): a month, what is coming up, and the weeks. A search looks through the whole log.
struct CalendarView: View {
    @Environment(AppModel.self) private var model
    @State private var filter = ""
    @State private var isPlanning = false
    @State private var isAddingPast = false

    private var month: Int { model.calendar.month }
    private var picked: String? { model.calendar.day }
    private var isSearching: Bool { !filter.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        ScrollViewReader { scroll in
            Page {
                if let log = model.log {
                    if isSearching { FoundTraining(log: log, filter: filter) } else { calendar(log) }
                }
            } top: {
                if let log = model.log, !isSearching { MonthGrid(month: TrainingMonth(log, month: month, now: .now), spot: Bindable(model).calendar, range: log.months(now: .now), yours: model.me.colour) }
            }
            // On a small screen the day you tap is under the tab bar: bring it in view. Where it is in view already, nothing moves
            .task(id: model.calendar) {
                guard let picked, let log = model.log, let row = firstRow(of: picked, log) else { return }
                filter = ""
                try? await Task.sleep(for: .seconds(0.1)) // the list has to have the row first, also when this screen has just opened
                withAnimation { scroll.scrollTo(row) }
            }
        }
        .searchable(text: $filter, prompt: "Find a lift, WOD, run or session")
        .autocorrectionDisabled()
        .navigationTitle("Calendar")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Menu("Add", systemImage: "plus") {
                    Button("Log a run", systemImage: "figure.run") { model.runDraft = RunDraft(today: calendarDay(.now)) }
                    Button("Log an activity", systemImage: "figure.mixed.cardio") { model.activityDraft = ActivityDraft(today: calendarDay(.now)) }
                    Button("Add a past session", systemImage: "calendar") { isAddingPast = true }
                    if model.log?.hasSchedule == true { Button("Add to schedule", systemImage: "calendar.badge.plus") { isPlanning = true } }
                }
            }
        }
        .sheet(isPresented: $isAddingPast) { SessionForm(session: nil) }
        .sheet(isPresented: $isPlanning) {
            PlanEditor(PlannedBody(on: max(picked ?? "", calendarDay(.now)), model.log?.showsRuns == true ? .run : .gym), title: "Add to schedule") { await model.save($0) }
        }
    }

    @ViewBuilder private func calendar(_ log: Log) -> some View {
        let shown = TrainingMonth(log, month: month, now: .now), days = shown.weeks.flatMap(\.days)
        if let picked, let day = days.first(where: { $0.day == picked }) {
            Section(titled: dayText(day.day)) {
                TrainingRows(day: day, log: log)
                // Not only in the menu of the row: this is what people open a gym day for
                ForEach(day.planned.filter { $0.body.kind == .gym }) { gym in
                    Button(gym.body.routineId == nil ? "Choose a routine for this day" : "Another routine for this day", systemImage: "list.bullet.rectangle") { model.changingPlan = gym }.disabled(model.isBusy)
                }
                let skipped = day.day >= calendarDay(.now) ? log.skipped(on: day.day) : []
                ForEach(skipped) { SkippedRow(workout: $0) }
                if !day.hasLog, day.planned.isEmpty, skipped.isEmpty { Text(day.day > calendarDay(.now) ? "Nothing planned" : "Nothing logged").foregroundStyle(Color.quiet).id(Self.nothing) }
                if log.canAddLifting(on: day.day, now: model.now) { Button("Add lifting", systemImage: "dumbbell") { model.liftingDay = LiftingDay(day.day) }.disabled(model.isBusy) }
                if log.hasSchedule, day.day >= calendarDay(.now) { Button("Add to schedule", systemImage: "calendar.badge.plus") { isPlanning = true } }
            }
        } else {
            if month <= 0, shown.trainedDays > 0 { Section { NavigationLink("Look back on \(monthName(shown.month))", value: Route.month(month)) } }
            if month == 0, log.hasSchedule || log.gymWeek != nil { comingUp(log) }
            weeks(shown, log)
        }
    }

    private func monthName(_ month: String) -> String { calendarDate(month + "-01")?.formatted(.dateTime.month(.wide)) ?? "" }

    /// The row of a day without anything.
    private static let nothing = UUID()

    private func firstRow(of picked: String, _ log: Log) -> UUID? {
        guard let day = TrainingMonth(log, month: month, now: .now).weeks.flatMap(\.days).first(where: { $0.day == picked }) else { return nil }
        return day.sessions.first?.id ?? day.runs.first?.id ?? day.activities.first?.id ?? day.planned.first?.id ?? Self.nothing
    }

    private func comingUp(_ log: Log) -> some View {
        Section {
            // The whole week ahead, and at least three
            let all = log.upcoming(now: .now), last = calendarDay(.now, addingDays: 7), plans = all.prefix(max(3, all.count { $0.body.plannedOn < last }))
            ForEach(plans) { PlannedRow(workout: $0, log: log, day: dayText($0.body.plannedOn)) }
            PlanningRows(log: log, isEmpty: plans.isEmpty)
        } header: {
            Heading { ComingUpHeader(log: log, onAdd: { isPlanning = true }) { model.calendarPath.append($0) } }
        }
    }

    /// The weeks with training, the newest first.
    @ViewBuilder private func weeks(_ month: TrainingMonth, _ log: Log) -> some View {
        let trained = zip(month.numbers, month.weeks).filter { $0.1.days.contains(where: \.hasLog) }.reversed()
        ForEach(Array(trained), id: \.0) { number, week in
            Section {
                ForEach(week.days.filter(\.hasLog).reversed()) { TrainingRows(day: $0, log: log, showsPlans: false, showsDay: true) }
            } header: {
                Heading { Button { model.calendarPath.append(.week(number)) } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(number == 0 ? "This week" : number == -1 ? "Last week" : "\(shortDay(week.days[0].day)) – \(shortDay(week.days[6].day))")
                        Image(systemName: "chevron.right").imageScale(.small).foregroundStyle(Color.quiet)
                        Spacer()
                        Text(totals(week)).font(.subheadline.weight(.regular)).foregroundStyle(Color.quiet)
                    }
                    .frame(minHeight: 44).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Details of the week of \(shortDay(week.days[0].day)): \(totals(week))") }
            }
        }
        if trained.isEmpty { Section { Text(log.sessions.isEmpty && log.runs.isEmpty && log.activities.isEmpty ? "Nothing logged yet. Start a session on Today." : "No training in this month").foregroundStyle(Color.quiet) } }
    }

    private func totals(_ week: TrainingWeek) -> String {
        [week.trainedDays == 0 && week.stretches > 0 ? String(localized: "Stretching") : counted(week.trainedDays, .day), week.sets > 0 ? counted(week.sets, .set) : nil, week.runM > 0 ? kilometres(week.runM) : nil].compactMap(\.self).joined(separator: ", ")
    }
}

/// One month: filled is done, outlined is planned, the red ring is today. Tap a day to see it.
private struct MonthGrid: View {
    let month: TrainingMonth
    @Binding var spot: CalendarSpot
    let range: ClosedRange<Int>
    let yours: YourColour

    var body: some View {
        VStack(spacing: 4) {
            HStack {
                Text(title).font(.homeTitle).accessibilityAddTraits(.isHeader)
                Spacer()
                HStack(spacing: 4) {
                    step("Earlier month", "chevron.left", -1)
                    step("Later month", "chevron.right", 1)
                }
            }
            HStack(spacing: 0) {
                let isNow = month.month == calendarDay(.now).prefix(7), today = Calendar.current.component(.weekday, from: .now)
                ForEach(month.weeks[0].days) { day in
                    let date = calendarDate(day.day) ?? .now
                    WeekdayLetter(date: date, isToday: isNow && Calendar.current.component(.weekday, from: date) == today).frame(maxWidth: .infinity)
                }
            }
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .accessibilityHidden(true)
            ForEach(month.weeks, id: \.days[0].day) { week in
                HStack(spacing: 0) { ForEach(week.days) { cell($0).frame(maxWidth: .infinity) } }
            }
            // One under the other with large text, or the words break in the middle
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) { keys }
                VStack(alignment: .leading, spacing: 6) { keys }
            }
            .padding(.top, 6)
            .accessibilityHidden(true)
        }
    }

    private var title: String {
        let date = calendarDate(month.month + "-01") ?? .now, isThisYear = month.month.prefix(4) == calendarDay(.now).prefix(4)
        return date.formatted(isThisYear ? .dateTime.month(.wide) : .dateTime.month(.wide).year())
    }

    private func step(_ label: LocalizedStringKey, _ symbol: String, _ by: Int) -> some View {
        Button(label, systemImage: symbol) { spot = CalendarSpot(month: spot.month + by) }
            .labelStyle(.iconOnly).font(.body.weight(.semibold)).buttonStyle(.borderless).frame(minWidth: 44, minHeight: 44)
            .disabled(!range.contains(spot.month + by))
    }

    private func cell(_ day: TrainingWeek.Day) -> some View {
        Button { spot.day = spot.day == day.day ? nil : day.day } label: {
            DayDot(day: day, yours: yours, showsWeekday: false)
                .opacity(month.contains(day) ? 1 : 0.35)
                .padding(.vertical, 2).padding(.horizontal, 3)
                .background { if spot.day == day.day { RoundedRectangle(cornerRadius: 12).fill(Color(.tertiarySystemFill)) } }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(day.spoken)
        .accessibilityAddTraits(spot.day == day.day ? .isSelected : [])
    }

    @ViewBuilder private var keys: some View {
        key(String(localized: "calendar.done", defaultValue: "Done")) { Circle().fill(yours.color) }
        key(String(localized: "Planned")) { Circle().strokeBorder(Color.quiet, lineWidth: 1.5) }
        key(String(localized: "Today")) { Circle().fill(Color.kliftRed.opacity(0.16)).strokeBorder(Color.kliftRed, lineWidth: 2.5) }
    }

    private func key(_ text: String, @ViewBuilder _ mark: () -> some View) -> some View {
        HStack(spacing: 6) { mark().frame(width: 14, height: 14); Text(text).font(.footnote).foregroundStyle(Color.quiet) }
    }
}

/// The sessions, runs and plans of one day, a line each.
struct TrainingRows: View {
    @Environment(\.dynamicTypeSize) private var textSize
    let day: TrainingWeek.Day
    let log: Log
    var showsPlans = true
    var showsDay = false

    var body: some View {
        let name = showsDay ? (calendarDate(day.day) ?? .now).formatted(.dateTime.weekday(.abbreviated).day()) : ""
        ForEach(day.sessions) { session in
            let line = log.headline(of: session.id)
            NavigationLink(value: Route.session(session.id)) {
                HStack(spacing: 12) {
                    KindIcon(symbol: log.entries(in: session.id).isEmpty && !log.results(in: session.id).isEmpty ? "stopwatch" : "dumbbell.fill", isDone: true)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(session.name).font(.headline)
                            Spacer(minLength: 8)
                            Text(name).font(.subheadline).foregroundStyle(Color.quiet)
                        }
                        Text(line.isEmpty ? String(localized: "Nothing logged in this session") : line).font(.subheadline).foregroundStyle(Color.quiet).lineLimit(textSize.isAccessibilitySize ? nil : 2)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        ForEach(day.runs) { RunRow(run: $0, title: $0.name, day: name) }
        ForEach(day.activities) { ActivityRow(activity: $0, day: name) }
        if showsPlans { ForEach(day.planned) { PlannedRow(workout: $0, log: log, day: showsDay ? name : nil) } }
    }
}

/// A gym day of the weekly plan that you skip on this date.
private struct SkippedRow: View {
    @Environment(AppModel.self) private var model
    let workout: PlannedWorkout

    var body: some View {
        HStack {
            Text("Skipped: \(workout.body.name)").foregroundStyle(Color.quiet)
            Spacer()
            Button("Bring back") { Task { await model.mark(workout, "planned") } }.buttonStyle(.bordered).disabled(model.isBusy).accessibilityLabel("Bring back \(workout.body.name)")
        }
    }
}

/// Everything in the log that fits a search, the newest day first, with the sets.
private struct FoundTraining: View {
    let log: Log
    let filter: String

    var body: some View {
        let sessions = log.history(filter), runs = log.runs(matching: filter), others = log.activities(matching: filter)
        let days = Set(sessions.map(\.session.performedOn) + runs.map(\.performedOn) + others.map(\.performedOn)).sorted(by: >)
        ForEach(days, id: \.self) { day in
            ForEach(sessions.filter { $0.session.performedOn == day }, id: \.session.id) { item in
                NavigationLink(value: Route.session(item.session.id)) {
                    VStack(alignment: .leading, spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.session.name).font(.headline)
                            Text(item.session.when).font(.subheadline).foregroundStyle(Color.quiet)
                        }
                        ForEach(item.entries) { EntryRow(entry: $0) }
                        ForEach(item.results) { ResultRow(result: $0) }
                    }
                }
            }
            ForEach(runs.filter { $0.performedOn == day }) { RunRow(run: $0) }
            ForEach(others.filter { $0.performedOn == day }) { ActivityRow(activity: $0, day: dayText(day)) }
        }
        if days.isEmpty { ContentUnavailableView.search(text: filter).listRowBackground(Color.clear) }
    }
}
