import KliftKit
import SwiftUI

/// Today: this week, what to do now, then the muscles used in the last 7 days and the schedule (klift ADR 0037).
struct TodayView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var isNaming = false
    @State private var isAddingPast = false
    @State private var name = ""
    @State private var isAskingHelp = false
    @State private var isPlanning = false
    @State private var checking: PlannedWorkout?
    @State private var isEnding = false
    @State private var isShort = false
    /// Planning a gym week came before the question about runs.
    @AppStorage("hasNotAskedAboutRuns") private var hasNotAsked = false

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
                Section { WeekStrip(log: log) }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 0, leading: 12, bottom: 0, trailing: 12))
                RaceBanners(isSoonest: true)
                Section { TodayCard(log: log, due: due, isShort: isShort, onCheckIn: { checking = $0 }, onEnd: { isEnding = true }, onEmptySession: ask) { isAddingPast = true } }
                    .listRowBackground(Color.rubber)
                // After the card: above it, Start was under the tab bar for everyone who hasn't answered yet
                RaceBanners(isSoonest: false)
                if log.profile == nil || (hasNotAsked && log.profile?.level == .lifts), !model.isCopy { HelpCard { isAskingHelp = true } }
                alsoToday(log)
                Section { body(due, log) } header: {
                    Button { model.todayPath.append(.muscles) } label: {
                        HStack(spacing: 4) {
                            Text("Muscles used")
                            Image(systemName: "chevron.right").imageScale(.small).foregroundStyle(Color.quiet).accessibilityHidden(true)
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Shows every muscle and what worked it")
                }
                .listRowSeparator(.hidden)
                if log.hasSchedule || log.gymWeek != nil { schedule(log) }
                if let record = log.latestRecord {
                    Section("Latest record") {
                        NavigationLink(value: Route.records(record.entry.exercise.id)) {
                            HStack {
                                InfoRow(title: record.entry.exercise.name, detail: dayText(record.entry.performedOn))
                                PlateStack(exercise: record.entry.exercise, weight: record.set.weightKg)
                                board(record.entry.exercise.text(record.set.weightKg, record.set.reps))
                            }
                        }
                    }
                }
            }
        }
        .listSectionSpacing(isShort ? 10 : 20)
        .contentMargins(.top, 4, for: .scrollContent)
        .onGeometryChange(for: Bool.self) { $0.size.height + $0.safeAreaInsets.top + $0.safeAreaInsets.bottom < 760 } action: { isShort = $0 } // an iPhone SE
        .navigationTitle(Date.now.formatted(.dateTime.weekday(.wide)))
        .modifier(Subtitle(text: Date.now.formatted(.dateTime.day().month(.wide))))
        .alert("Start session", isPresented: $isNaming) {
            TextField("Name (optional)", text: $name)
            Button("Cancel", role: .cancel) {}
            Button("Start") { Task { await model.startSession(title: name) } }
        }
        // On the page and not on a row or its card: see `changingPlan` in KliftApp.swift
        .sheet(item: $checking) { workout in if let log = model.log { CheckInView(workout: workout, log: log) } }
        .sheet(isPresented: $isEnding) { SessionForm(session: model.openSession) }
        .sheet(isPresented: $isAddingPast) { SessionForm(session: nil) }
        .sheet(isPresented: $isAskingHelp) { HelpForm(model.log?.profile) { if $0.level == .runs { model.todayPath.append(.runPlan) } } }
        .sheet(isPresented: $isPlanning) { PlanEditor(PlannedBody(on: calendarDay(.now), model.log?.showsRuns == true ? .run : .gym), title: "Add to schedule") { await model.save($0) } }
    }

    /// What is planned for today besides the first card. While a session is going on, the gym plan is what you are doing.
    @ViewBuilder private func alsoToday(_ log: Log) -> some View {
        let toDo = log.toDoToday(now: model.now), open = model.openSession
        let plans = open.map { model.forgotten($0) == nil ? toDo.filter { $0.body.kind == .run } : toDo } ?? Array(toDo.dropFirst())
        if !plans.isEmpty {
            Section("Also today") {
                ForEach(plans) { plan in
                    PlannedRow(workout: plan, log: log)
                    if plan.body.kind == .run { CheckInButton { checking = plan } }
                }
            }
        }
    }

    private func schedule(_ log: Log) -> some View {
        Section("Coming up") {
            let next = log.nextPlanned(now: .now)
            if let next { ForEach(next.workouts) { PlannedRow(workout: $0, log: log, day: dayText(next.day)) } }
            if let gym = log.nextGym(now: .now), gym.body.plannedOn != next?.day { PlannedRow(workout: gym, log: log, day: dayText(gym.body.plannedOn)) }
            GymWeekLink(log: log)
            if log.plansRuns { NavigationLink(value: Route.runPlan) { Label(log.hasRunPlan(now: .now) ? "Plan my runs again" : "See the runs Klift proposes", systemImage: "figure.run") } }
            if log.showsRuns { Button("Log a run", systemImage: "plus") { model.runDraft = RunDraft(today: calendarDay(.now)) } }
            if log.hasSchedule { Button("Add to schedule", systemImage: "calendar.badge.plus") { isPlanning = true } }
        }
    }

    /// The last 7 days on the body, next to the four muscles worked most. A tap shows them all, and what worked them.
    @ViewBuilder private func body(_ due: DueMuscles, _ log: Log) -> some View {
        if log.settings.bodyType == nil {
            Text("Which body should the map show? It is saved to your account.").foregroundStyle(Color.quiet)
            HStack {
                Button("Male") { Task { await model.setBodyType("male") } }
                Button("Female") { Task { await model.setBodyType("female") } }
            }
            .buttonStyle(.bordered)
        }
        NavigationLink(value: Route.muscles) {
            let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 16)) : AnyLayout(HStackLayout(spacing: 20))
            layout {
                if let type = log.settings.bodyType {
                    HStack(spacing: 10) { ForEach([true, false], id: \.self) { BodyMap(isMale: type == "male", isFront: $0, work: due.week) { _ in } } }
                        .frame(height: 190).allowsHitTesting(false).accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 12) {
                    let worked = due.week.ranked.prefix(4)
                    if worked.isEmpty { Text(log.entries.isEmpty && log.results.isEmpty && log.runs.isEmpty ? "Log a lift to see it on your body" : "Nothing in the last 7 days").font(.headline) }
                    else { Text("Last 7 days").font(.subheadline).foregroundStyle(Color.quiet) }
                    ForEach(worked) { muscle in
                        let sets = ((due.week.sets[muscle] ?? 0) * 10).rounded() / 10
                        VStack(alignment: .leading, spacing: 2) {
                            Text(muscle.name).font(.headline)
                            Text("\(plain(sets)) \(sets == 1 ? "set" : "sets")").font(.subheadline).monospacedDigit().foregroundStyle(Color.quiet)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .contentShape(.rect)
            .accessibilityElement(children: .combine)
        }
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
