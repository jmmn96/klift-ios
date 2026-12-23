import KliftKit
import SwiftUI

/// Today: this week, what to do now, then the muscles that are due, the schedule and the routines (klift ADR 0037).
struct TrainView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var isNaming = false
    @State private var isAddingPast = false
    @State private var name = ""
    @State private var isAskingHelp = false
    @State private var isPlanning = false
    @State private var isShort = false

    var body: some View {
        List {
            if let log = model.log {
                let due = DueMuscles(log, now: model.now)
                if model.isCopy {
                    Section {
                        if model.isRefreshing {
                            HStack(spacing: 12) { ProgressView(); Text("Getting your latest log…").foregroundStyle(Color.quiet) }
                        } else {
                            Text("This is your last saved log. You can log sets; saving needs a connection.")
                            if let problem = model.problem { Problem(problem) }
                            Button("Try again", systemImage: "arrow.clockwise") { Task { await model.load() } }
                        }
                    }
                }
                UnsentNote()
                if let problem = model.problem, !model.isCopy { Problem(problem) }
                if log.profile == nil, !model.isCopy { HelpCard { isAskingHelp = true } }
                Section { Button { model.trainPath.append(.week(0)) } label: { WeekStrip(log: log) }.buttonStyle(.plain) }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 0, leading: 12, bottom: 0, trailing: 12))
                Section { TodayCard(log: log, due: due, isShort: isShort, onEmptySession: ask) { isAddingPast = true } }
                    .listRowBackground(Color.rubber)
                alsoToday(log)
                Section("Due") { body(due, log) }.listRowSeparator(.hidden)
                if log.showsRuns { schedule(log) }
                routines(log)
                if let record = log.latestRecord {
                    Section("Latest record") {
                        NavigationLink(value: Route.records(record.entry.exercise.id)) {
                            HStack {
                                InfoRow(title: record.entry.exercise.name, detail: dayText(record.entry.performedOn))
                                PlateStack(exercise: record.entry.exercise, weight: record.set.weightKg)
                                board("\(plain(record.set.weightKg)) kg × \(record.set.reps)")
                            }
                        }
                    }
                }
            }
        }
        .listSectionSpacing(20)
        .contentMargins(.top, 4, for: .scrollContent)
        .onGeometryChange(for: Bool.self) { $0.size.height + $0.safeAreaInsets.top + $0.safeAreaInsets.bottom < 760 } action: { isShort = $0 } // an iPhone SE
        .navigationTitle(Date.now.formatted(.dateTime.weekday(.wide)))
        .modifier(Subtitle(text: Date.now.formatted(.dateTime.day().month(.wide))))
        .alert("Start session", isPresented: $isNaming) {
            TextField("Name (optional)", text: $name)
            Button("Cancel", role: .cancel) {}
            Button("Start") { Task { await model.startSession(title: name) } }
        }
        .sheet(isPresented: $isAddingPast) { SessionForm(session: nil) }
        .sheet(isPresented: $isAskingHelp) { HelpForm(nil) { if $0.level == .runs { model.trainPath.append(.runPlan) } } }
        .sheet(isPresented: $isPlanning) { PlanEditor(PlannedBody(on: calendarDay(.now), .run), title: "Add to schedule") { await model.save($0) } }
    }

    /// What is planned for today besides the first card. While a session is going on, the gym plan is what you are doing.
    @ViewBuilder private func alsoToday(_ log: Log) -> some View {
        let toDo = log.toDoToday(now: model.now), open = model.openSession
        let plans = open.map { model.forgotten($0) == nil ? toDo.filter { $0.body.kind == .run } : toDo } ?? Array(toDo.dropFirst())
        if !plans.isEmpty {
            Section("Also today") {
                ForEach(plans) { plan in
                    PlannedRow(workout: plan, log: log)
                    if plan.body.kind == .run { CheckInButton(workout: plan, log: log) }
                }
            }
        }
    }

    private func schedule(_ log: Log) -> some View {
        Section("Coming up") {
            if let next = log.nextPlanned(now: .now) { ForEach(next.workouts) { PlannedRow(workout: $0, log: log, day: dayText(next.day)) } }
            if log.plansRuns { NavigationLink(value: Route.runPlan) { Label(log.hasRunPlan(now: .now) ? "Plan my runs again" : "See the runs Klift proposes", systemImage: "figure.run") } }
            Button("Log a run", systemImage: "plus") { model.runDraft = RunDraft(today: calendarDay(.now)) }
            Button("Add to schedule", systemImage: "calendar.badge.plus") { isPlanning = true }
        }
    }

    private func routines(_ log: Log) -> some View {
        Section("Routines") {
            ForEach(log.routines.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }) { routine in
                HStack {
                    Button { model.routineDraft = RoutineDraft(editing: routine) } label: { InfoRow(title: routine.name, detail: details(routine, log)) }
                        .tint(.primary)
                        .accessibilityHint("Opens the routine to change it")
                    Button("Start") { Task { await model.start(routine) } }.buttonStyle(.bordered).accessibilityLabel("Start routine \(routine.name)")
                }
                .buttonStyle(.borderless)
            }
            Button("New routine", systemImage: "plus") { model.routineDraft = RoutineDraft() }
        }
        .disabled(model.isBusy)
    }

    /// The last 7 days on the body, next to the muscles that had little work.
    @ViewBuilder private func body(_ due: DueMuscles, _ log: Log) -> some View {
        if log.settings.bodyType == nil {
            Text("Which body should the map show? It is saved to your account.").foregroundStyle(Color.quiet)
            HStack {
                Button("Male") { Task { await model.setBodyType("male") } }
                Button("Female") { Task { await model.setBodyType("female") } }
            }
            .buttonStyle(.bordered)
        }
        let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 16)) : AnyLayout(HStackLayout(spacing: 20))
        layout {
            if let type = log.settings.bodyType {
                HStack(spacing: 10) {
                    ForEach([true, false], id: \.self) { isFront in
                        BodyMap(isMale: type == "male", isFront: isFront, work: due.week) { model.trainPath.append(.muscle($0)) }
                    }
                }
                .frame(height: 190)
            }
            VStack(alignment: .leading, spacing: 4) {
                if due.muscles.isEmpty { Text(log.entries.isEmpty ? "Log a lift to see it on your body" : "Every muscle you train had work this week").font(.headline) }
                ForEach(due.muscles) { muscle in
                    Button { model.trainPath.append(.muscle(muscle)) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(muscle.name).font(.headline)
                            Text("\(plain(((due.week.sets[muscle] ?? 0) * 10).rounded() / 10)) of \(Int(due.week.target)) sets").font(.subheadline).monospacedDigit().foregroundStyle(Color.quiet)
                        }
                        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func details(_ routine: Routine, _ log: Log) -> String {
        let names = routine.items.compactMap { $0.exerciseId.flatMap(log.exercise)?.name ?? $0.wodId.flatMap(log.wod)?.name }.joined(separator: ", ")
        return names + (log.lastDone(routine).map { " · \(dayText($0.performedOn))" } ?? "")
    }

    private func ask() {
        name = ""
        isNaming = true
    }
}

/// A line under the large title, from iOS 26.
private struct Subtitle: ViewModifier {
    let text: String
    func body(content: Content) -> some View { if #available(iOS 26, *) { content.navigationSubtitle(text) } else { content } }
}

extension Array where Element: Hashable {
    func uniqued() -> [Element] {
        var seen = Set<Element>()
        return filter { seen.insert($0).inserted }
    }
}
