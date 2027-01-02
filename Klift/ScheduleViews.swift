import KliftKit
import SwiftUI

/// What is planned and still to do, with what you can do with it.
struct PlannedRow: View {
    @Environment(AppModel.self) private var model
    let workout: PlannedWorkout
    let log: Log
    /// The day in front, for lists of more than one day.
    var day: String?
    /// Only on Today, where the check-in is.
    var onCheckIn: (() -> Void)?

    var body: some View {
        let plan = workout.body, routine = plan.routineId.flatMap { id in log.routines.first { $0.id == id } }
        HStack {
            KindIcon(symbol: plan.symbol, isDone: false)
            InfoRow(title: day.map { "\($0): \(plan.name)" } ?? plan.name,
                    detail: [String(localized: "Planned"), plan.kind == .gym && plan.name != plan.kind.name && plan.title != plan.kind.apiTitle ? plan.kind.name : "", plan.runKind == .race && !plan.title.isEmpty ? plan.distanceM.map(distanceName) ?? "" : "", routine.map { $0.name == plan.name ? "" : $0.name } ?? "", routine.map(log.contents) ?? "", plan.pace ?? "", plan.stepText, plan.shownNotes].filter { !$0.isEmpty }.joined(separator: " · "))
            Menu {
                if plan.kind == .run { Button("Log this run", systemImage: "figure.run") { model.runDraft = RunDraft(doing: workout, today: calendarDay(.now), races: model.raceList) } }
                else if let routine, plan.plannedOn == calendarDay(.now) { Button("Start \(routine.name)", systemImage: "play") { Task { await model.start(routine) } } }
                else if plan.isStretching { if plan.plannedOn == calendarDay(.now) { Button("Start", systemImage: "play") { model.startStretching(log.stretchToStart(now: .now)) } } }
                else if plan.kind == .other { Button("Log it", systemImage: "square.and.pencil") { model.activityDraft = ActivityDraft(doing: workout, today: calendarDay(.now)) } }
                PlanOptions(workout: workout, onCheckIn: onCheckIn) { model.changingPlan = workout }
            } label: {
                Image(systemName: "ellipsis.circle").font(.title3).frame(minWidth: 44, minHeight: 44).contentShape(.rect)
            }
            .accessibilityLabel("Options for \(plan.name)")
            .disabled(model.isBusy)
        }
    }
}

extension Log {
    /// "Back squat, Bench press, 4 more"
    func contents(of routine: Routine) -> String {
        let names = routine.items.compactMap { item in item.exerciseId.flatMap(exercise)?.shownName ?? item.wodId.flatMap(wod)?.name }
        return (names.prefix(3) + (names.count > 3 ? [String(localized: "\(names.count - 3) more")] : [])).joined(separator: ", ")
    }
}

/// What you can do with a plan, besides doing it.
struct PlanOptions: View {
    @Environment(AppModel.self) private var model
    let workout: PlannedWorkout
    var onCheckIn: (() -> Void)?
    let onChange: () -> Void

    var body: some View {
        if let onCheckIn, model.checkedIn.has(workout) { Button("Check in again", systemImage: "heart.text.square", action: onCheckIn) }
        RouteMenuItem(workout: workout)
        if workout.body.kind != .run { Button(String(localized: "plan.done", defaultValue: "Done"), systemImage: "checkmark") { Task { await model.mark(workout, "done") } } }
        if let log = model.log, workout.body.status == "planned" {
            Menu("Move to another day", systemImage: "calendar") {
                ForEach(log.daysToMove(workout, now: model.now), id: \.self) { day in
                    let there = log.toDo(on: day).map(\.body.name).joined(separator: ", ")
                    Button { Task { await model.move(workout, to: day) } } label: {
                        Text(nearDay(day).prefix(1).uppercased() + nearDay(day).dropFirst())
                        if !there.isEmpty { Text(there) }
                    }
                }
                Button("Another day…", action: onChange)
            }
        }
        Button(workout.body.weeklyOn == nil ? "Skip" : "Skip this time", systemImage: "forward.end") { Task { await model.mark(workout, "skipped") } }
        Button(workout.body.weeklyOn == nil ? "Change" : "Change this time", systemImage: "pencil", action: onChange)
        // A day of the weekly plan has nothing to delete, only what you changed on this date
        if workout.body.weeklyOn == nil { Button("Delete", systemImage: "trash", role: .destructive) { Task { await model.deletePlanned(workout.id) } } }
        else if !workout.isWeekly { Button("Back to the usual week", systemImage: "arrow.uturn.backward") { Task { await model.deletePlanned(workout.id) } } }
    }
}

extension PlannedKind {
    var symbol: String { switch self { case .gym: "dumbbell"; case .wod: "stopwatch"; case .run: "figure.run"; case .other: "calendar" } }
}

extension PlannedBody {
    /// An activity that Klift knows has its own.
    var symbol: String { let other = ActivityKind(named: title); return kind == .other && other != .other ? other.symbol : kind.symbol }
}

/// Puts something on the schedule, or changes it. `onSave` says if it worked.
struct PlanEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var plan: PlannedBody
    @State private var distance: String
    @State private var problem: String?
    @State private var isMakingRoutine = false
    /// What Klift made and you want to change first. The editor opens after the maker is gone: two at once don't show.
    @State private var made: RoutineDraft?
    private let saved: PlannedBody
    private let title: LocalizedStringResource
    private let kindIsFixed: Bool
    private let onSave: (PlannedBody) async -> Bool

    init(_ plan: PlannedBody, title: LocalizedStringResource, kindIsFixed: Bool = false, onSave: @escaping (PlannedBody) async -> Bool) {
        _plan = State(initialValue: plan)
        _distance = State(initialValue: plan.distanceM.map { plain(Double($0) / 1000) } ?? "") // data: the field shows the comma
        (saved, self.title, self.kindIsFixed, self.onSave) = (plan, title, kindIsFixed, onSave)
    }

    var body: some View {
        NavigationStack {
            Form {
                if let problem = problem ?? model.problem { Problem(problem) }
                Section {
                    if !kindIsFixed, plan.weeklyOn == nil { Picker("What", selection: Binding { plan.kind } set: { if let log = model.log { plan.change(to: $0, saved: saved, in: log) } }) { ForEach(PlannedKind.allCases.filter { $0 != .run || model.log?.showsRuns == true }) { Text($0.name).tag($0) } }.pickerStyle(.segmented) }
                    DatePicker("Date", selection: Binding { calendarDate(plan.plannedOn) ?? .now } set: { plan.plannedOn = calendarDay($0) }, displayedComponents: .date)
                }
                if plan.kind == .run {
                    Section {
                        Picker("Kind", selection: Binding { plan.runKind ?? .easy } set: { plan.change(distance: plan.distanceM, $0) }) {
                            ForEach(RunKind.allCases) { Text($0 == .other ? String(localized: "Other") : $0.name).tag($0) }
                        }
                        LabeledContent("Distance in km") { TextField("8", text: $distance.number).keyboardType(.decimalPad).multilineTextAlignment(.trailing).monospacedDigit() }
                        if let pace = plan.pace { LabeledContent("Pace", value: pace) }
                        if !plan.steps.isEmpty { Text(plan.stepText).foregroundStyle(Color.quiet) }
                    } footer: {
                        Note {
                            if !plan.steps.isEmpty { Text("With another kind or distance, these steps go away.") }
                            else if plan.pace != nil { Text("With another kind, the pace goes away.") }
                        }
                    }
                } else if plan.kind == .gym, let log = model.log {
                    Section {
                        if !log.routines.isEmpty {
                            Picker("Routine", selection: Binding { plan.routineId } set: { id in plan.choose(log.routines.first { $0.id == id }, in: log) }) {
                                Text("None").tag(UUID?.none)
                                ForEach(log.routines) { Text($0.name).tag(UUID?.some($0.id)) }
                            }
                        }
                        if !log.routineGroups.isEmpty { Button("Suggest a routine", systemImage: "list.bullet.rectangle") { isMakingRoutine = true } }
                        Button("New routine", systemImage: "plus") { model.writeForPlan(RoutineDraft()) }
                    } footer: {
                        Note { if plan.weeklyOn != nil { Text("Only for this date. The other weeks stay as they are.") } }
                    }
                }
                if plan.kind == .other, plan.weeklyOn != nil, plan.isStretching {
                    Section {} footer: { Note { Text("Only for this date. The other weeks stay as they are.") } }
                } else if plan.kind == .other {
                    Picker("Activity", selection: Binding { ActivityKind(named: plan.title) } set: { plan.title = $0 == .other ? "" : $0.apiTitle }) { ForEach(ActivityKind.offered(model.log, chosen: ActivityKind(named: plan.title))) { Text($0.name).tag($0) } }
                    if ActivityKind(named: plan.title) == .other { TextField("Name, such as Climbing", text: $plan.title) }
                }
                Section("Optional") {
                    if plan.kind != .other { TextField("Name", text: $plan.title) }
                    TextField("Notes", text: $plan.notes, axis: .vertical)
                }
            }
            .disabled(model.isBusy)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { Task { await save() } }.disabled(model.isBusy) }
            }
        }
        .onAppear { model.problem = nil }
        .sheet(isPresented: $isMakingRoutine, onDismiss: {
            model.problem = nil
            if let made { model.writeForPlan(made) }
            made = nil
        }) {
            if let log = model.log { RoutineMakerView(log, onUse: choose) { made = $0 } }
        }
        .sheet(isPresented: Binding { model.routineDraft != nil && model.isRoutineForPlan } set: { if !$0 { model.routineDraft = nil } }, onDismiss: { model.problem = nil }) {
            RoutineEditor(onSaved: choose)
        }
    }

    private func choose(_ routine: Routine) { if let log = model.log { plan.choose(routine, in: log) } }

    private func save() async {
        problem = nil
        if plan.kind == .run {
            let text = distance.trimmingCharacters(in: .whitespaces), km = parseNumber(text)
            guard text.isEmpty || km.map({ (0.1...500).contains($0) }) == true else { problem = String(localized: "Check the distance"); return }
            plan.change(distance: km.map { Int(($0 * 1000).rounded()) }, plan.runKind ?? .easy)
        }
        if await onSave(plan) { dismiss() }
    }
}

/// Klift's proposal. Nothing is saved until you accept it.
struct RunPlanView: View {
    private struct Item: Identifiable { let id = UUID(); var body: PlannedBody }

    @Environment(AppModel.self) private var model
    @State private var items: [Item]?
    @State private var goal: GoalCheck?
    /// The race in the proposal that is in your plan already: it isn't added again.
    @State private var own: [PlannedBody] = []
    @State private var start = calendarDay(.now)
    @State private var editing: Item?
    @State private var isChangingGoal = false

    var body: some View {
        List {
            if let problem = model.problem { Problem(problem) }
            if let items, let log = model.log {
                if let gap = log.raceGap(in: items.map(\.body) + own, now: .now) {
                    Section {
                        VStack(alignment: .leading, spacing: 10) {
                            Label("This race is far for this plan", systemImage: "exclamationmark.triangle.fill").font(.headline)
                            Text("Your longest run before it is \(kilometres(gap.longest)). The race is \(kilometres(gap.race)). A later date or a shorter goal gives you more time to build up. You can still use this plan.")
                            Button("Change goal or date") { isChangingGoal = true }.buttonStyle(.bordered)
                        }
                        .padding(.vertical, 4)
                    }
                }
                if let goal { paces(goal, log) }
                if let goal, let weekly = goal.weeklyM {
                    Section("How this plan is made") {
                        LabeledContent("Starts from", value: String(localized: "\(kilometres(weekly)) a week"))
                        if let longest = goal.longestM { LabeledContent("Longest run", value: kilometres(longest)) }
                        Text(goal.fromLog == true ? "From your two biggest weeks of the last four."
                            : "From your own answers, until your log goes back three weeks.")
                            .font(.subheadline).foregroundStyle(Color.quiet)
                        Text("Weeks grow by 10% at most, and every fourth week is lighter.")
                            .font(.subheadline).foregroundStyle(Color.quiet)
                    }
                }
                if items.isEmpty { ContentUnavailableView("No runs to plan", systemImage: "figure.run", description: Text("There is no room for a run before your race. Change your goal or the number of runs.")) }
                ForEach(weeks(items), id: \.monday) { week in
                    Section {
                        ForEach(week.items) { item in
                            Button { editing = item } label: {
                                InfoRow(title: item.body.name, detail: [dayText(item.body.plannedOn), item.body.pace ?? "", item.body.stepText].filter { !$0.isEmpty }.joined(separator: " · "))
                            }
                            .tint(.primary)
                            .swipeActions { Button("Remove") { self.items?.removeAll { $0.id == item.id } }.tint(.red) }
                        }
                    } header: {
                        LabeledContent("Week of \(shortDay(week.monday))", value: kilometres(week.items.reduce(0) { $0 + ($1.body.distanceM ?? 0) }))
                    }
                }
                Section { Button("Change answers", systemImage: "pencil") { isChangingGoal = true } } footer: {
                    Note {
                        Text(log.hasRunPlan(now: .now) ? "This takes the place of the runs Klift planned from today on. What you planned yourself stays." : "Tap a run to change it, or swipe to remove it. Nothing is saved until you accept.")
                    }
                }
            } else if model.problem == nil {
                HStack(spacing: 12) { ProgressView(); Text("Fitting runs around your week…").foregroundStyle(Color.quiet) }
            } else {
                Button("Try again", systemImage: "arrow.clockwise") { Task { await load() } }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if let items, !items.isEmpty {
                Button { Task { await accept(items) } } label: { Text("Accept \(counted(items.count, .run))").font(.title3.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 40) }
                    .mainAction().disabled(model.isBusy).padding(.horizontal).padding(.vertical, 8)
                    .background(Color(.systemGroupedBackground)) // solid: with rows showing around it, a tap next to it accepted the plan
            }
        }
        .navigationTitle("Run plan")
        .navigationBarTitleDisplayMode(.inline)
        .task { if items == nil { await load() } }
        .sheet(item: $editing) { item in
            PlanEditor(item.body, title: "Change run", kindIsFixed: true) { changed in
                if let i = items?.firstIndex(where: { $0.id == item.id }) { items?[i].body = changed }
                items?.sort { $0.body.plannedOn < $1.body.plannedOn }
                return true
            }
        }
        .sheet(isPresented: $isChangingGoal) { HelpForm(model.log?.profile) { _ in Task { await load() } } }
    }

    @ViewBuilder private func paces(_ goal: GoalCheck, _ log: Log) -> some View {
        if goal.tooFast, let time = goal.goalTimeS, let suggested = goal.suggestedS {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    Label("Your goal looks fast for now", systemImage: "exclamationmark.triangle.fill").font(.headline)
                    if let pace = log.profile?.goal.pace(forTime: time) {
                        Text("Your goal is \(raceTime(time)), \(clock(pace)) per km. Your runs of the last six weeks point to about \(raceTime(suggested)). With the faster goal, every run in this plan is faster too. You can still use it.")
                    } else {
                        Text("Your goal is \(raceTime(time)). Your runs of the last six weeks point to about \(raceTime(suggested)). With the faster goal, every run in this plan is faster too. You can still use it.")
                    }
                    HStack {
                        Button("Use \(raceTime(suggested))") { Task { await use(suggested, log) } }.filledAction()
                        Button("Change goal") { isChangingGoal = true }.buttonStyle(.bordered)
                    }
                    .disabled(model.isBusy)
                }
                .padding(.vertical, 4)
            }
        }
        if goal.basedOn != nil {
            Section {
                ForEach([(String(localized: "Easy"), goal.paces.easy), (String(localized: "Tempo"), goal.paces.tempo), (String(localized: "Intervals"), goal.paces.intervals), (String(localized: "Race"), goal.paces.race)], id: \.0) { name, range in
                    if let range { LabeledContent(name) { Text(range.text).monospacedDigit() } }
                }
            } header: {
                Text("Your paces")
            } footer: {
                Note {
                    if goal.basedOn == "goal" { Text("From your goal time.") }
                    else { Text("From your runs of the last six weeks, read as easy runs. If one was a race, set its kind to Race in the Calendar.") }
                }
            }
        } else {
            Section { Text("No paces yet. Klift needs a goal time, or three easy runs of 3 km or more in the last six weeks.").foregroundStyle(Color.quiet) }
        }
    }

    private func raceTime(_ seconds: Int) -> String { seconds >= 3600 ? String(format: "%d:%02d", seconds / 3600, seconds / 60 % 60) + " h" : "\(seconds / 60) min" }

    private func use(_ time: Int, _ log: Log) async {
        guard var profile = log.profile else { return }
        profile.goalTimeS = time
        if await model.save(profile) { await load() }
    }

    private func weeks(_ items: [Item]) -> [(monday: String, items: [Item])] {
        Dictionary(grouping: items) { monday(of: $0.body.plannedOn) }.map { ($0.key, $0.value) }.sorted { $0.monday < $1.monday }
    }

    private func load() async {
        items = nil
        start = calendarDay(.now)
        guard let answer = await model.proposal(from: start) else { return }
        let split = model.log?.split(answer.plan) ?? (plan: answer.plan, own: [])
        (goal, own, items) = (answer.goal, split.own, split.plan.map { Item(body: $0) })
    }

    private func accept(_ items: [Item]) async {
        if await model.accept(items.map(\.body), from: start) { model.leaveRunPlan() }
    }
}
