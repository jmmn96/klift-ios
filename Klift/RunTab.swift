import Charts
import KliftKit
import SwiftUI

/// What the Run tab shows, kept while the app is open.
struct RunSpot: Equatable {
    enum Part: String, CaseIterable, Identifiable {
        case runs = "Runs", races = "Races"
        var id: String { rawValue }
    }
    var part = Part.runs
    /// Of the race calendar: 0 is this month, and the day that was tapped.
    var month = 0
    var day: String?
}

/// Everything about running in one place, for who logs, plans or gets runs from Klift (klift ADR 0053): your runs, and races in a city you choose.
struct RunTab: View {
    @Environment(AppModel.self) private var model
    @State private var planning: PlannedBody?

    var body: some View {
        @Bindable var model = model
        ScrollViewReader { scroll in
            List {
                Section {
                    Picker("Show", selection: $model.run.part) { ForEach(RunSpot.Part.allCases) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented)
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
                if let problem = model.problem { Problem(problem) }
                if let log = model.log {
                    switch model.run.part {
                    case .runs: RunRows(log: log) { planning = PlannedBody(on: calendarDay(.now), .run) }
                    case .races: RaceRows(log: log)
                    }
                }
            }
            // The races of a tapped day are under the month. Halfway the screen, so that a small one shows some of both
            .task(id: model.run) {
                guard model.run.part == .races, model.run.day != nil else { return }
                try? await Task.sleep(for: .seconds(0.1)) // the list has to have the row first
                withAnimation { scroll.scrollTo(RaceRows.dayRow, anchor: .center) }
            }
        }
        .task(id: model.predictionBasis) { await model.loadPredictions() }
        .task(id: model.run.part) { if model.run.part == .races { await model.loadRaces() } } // not on a row: a list only wakes the ones on screen
        .listSectionSpacing(20)
        .contentMargins(.top, 4, for: .scrollContent)
        .navigationTitle("Run")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Menu("Add", systemImage: "plus") {
                    Button("Log a run", systemImage: "figure.run") { model.runDraft = RunDraft(today: calendarDay(.now)) }
                    Button("Log a race", systemImage: "flag.checkered") { model.runDraft = RunDraft(today: calendarDay(.now), kind: .race) }
                    Button("Plan a run", systemImage: "calendar.badge.plus") { planning = PlannedBody(on: calendarDay(.now), .run) }
                    Button("Plan a race", systemImage: "flag") {
                        var race = PlannedBody(on: calendarDay(.now), .run)
                        race.runKind = .race
                        planning = race
                    }
                }
            }
        }
        .sheet(item: $planning) { plan in PlanEditor(plan, title: "Add to schedule", kindIsFixed: true) { await model.save($0) } }
    }
}

extension PlannedBody: @retroactive Identifiable { public var id: String { "\(plannedOn) \(runKind?.rawValue ?? kind.rawValue)" } }

// MARK: Runs

/// This week, its days to move runs in, what is next, what you did and what it adds up to.
private struct RunRows: View {
    @Environment(AppModel.self) private var model
    let log: Log
    let onPlan: () -> Void

    var body: some View {
        let stats = RunStats(log, now: model.now), ahead = log.upcoming(now: model.now).filter { $0.body.kind == .run }, runs = log.latestRuns
        Section { WeekBoard(stats: stats) }.listRowBackground(Color.rubber)
        RunQuestion()
        Section { RunWeekView(log: log) }
        Section("Coming up") {
            ForEach(ahead.prefix(3)) { PlannedRow(workout: $0, log: log, day: dayText($0.body.plannedOn)) }
            if ahead.isEmpty { Text("Nothing planned").foregroundStyle(Color.quiet) }
            if ahead.count > 3 { NavigationLink("All \(ahead.count) planned runs", value: Route.plannedRuns) }
            if log.plansRuns { NavigationLink(value: Route.runPlan) { Label(log.hasRunPlan(now: .now) ? "Plan runs again" : "See the runs Klift proposes", systemImage: "figure.run") } }
            Button("Plan a run", systemImage: "calendar.badge.plus", action: onPlan)
        }
        PredictionRows()
        Section("Latest runs") {
            ForEach(runs.prefix(3)) { RunRow(run: $0, title: $0.name, day: dayText($0.performedOn)) }
            if runs.isEmpty { Text("No runs yet").foregroundStyle(Color.quiet) }
            if runs.count > 3 { NavigationLink("All \(runs.count) runs", value: Route.allRuns) }
            Button("Log a run", systemImage: "plus") { model.runDraft = RunDraft(today: calendarDay(.now)) }
        }
        Section { WeeksChart(weeks: stats.weeks) } header: { Text("Km a week") }
        if stats.runs > 0 { StatsRows(stats: stats) }
    }
}

/// The km of this week, large, with what is still planned and the week before.
private struct WeekBoard: View {
    @ScaledMetric(relativeTo: .largeTitle) private var bigSize = 72.0
    let stats: RunStats

    var body: some View {
        let week = stats.thisWeek
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(km(week.doneM)).font(.system(size: bigSize, weight: .semibold).width(.condensed)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
                Text("km this week").font(.title3).foregroundStyle(Color.quiet)
            }
            .accessibilityElement(children: .combine)
            Text([week.toDoM > 0 ? "\(km(week.toDoM)) km still planned" : nil, "\(km(stats.lastWeekM)) km last week"].compactMap(\.self).joined(separator: " · ")).font(.subheadline).foregroundStyle(Color.quiet)
        }
        .foregroundStyle(.white)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .environment(\.colorScheme, .dark)
    }
}

/// Filled is run, pale is planned. The number is the height of the bar: both together.
private struct WeeksChart: View {
    let weeks: [RunStats.Week]

    var body: some View {
        let hasPlans = weeks.contains { $0.toDoM > 0 }
        VStack(alignment: .leading, spacing: 10) {
            Chart(weeks) { week in
                let isNow = week.number == 0
                BarMark(x: .value("Week", week.monday), y: .value("km", Double(week.doneM) / 1000), width: .ratio(0.7))
                    .foregroundStyle(Color.accentColor).cornerRadius(4)
                    .accessibilityHidden(true)
                BarMark(x: .value("Week", week.monday), y: .value("km", Double(week.toDoM) / 1000), width: .ratio(0.7))
                    .foregroundStyle(Color.quiet.opacity(0.35)).cornerRadius(4)
                    .annotation(position: .top) {
                        let shown = week.doneM + week.toDoM
                        if shown > 0 { Text(plain((Double(shown) / 1000).rounded())).font(.footnote.weight(isNow ? .bold : .regular)).monospacedDigit().foregroundStyle(isNow ? AnyShapeStyle(.primary) : AnyShapeStyle(Color.quiet)) }
                    }
                    .accessibilityLabel(isNow ? "This week" : "Week of \(shortDay(week.monday))")
                    .accessibilityValue([week.doneM > 0 || week.number <= 0 ? "\(km(week.doneM)) km" : nil, week.toDoM > 0 ? "\(km(week.toDoM)) km planned" : nil].compactMap(\.self).joined(separator: ", "))
            }
            .chartYAxis(.hidden)
            .chartXAxis {
                // The Monday of every second week, this one among them: twelve dates don't fit. Asked in here: iOS 27 makes a mark for every week, whatever `values` says
                AxisMarks(values: weeks.map(\.monday)) { mark in
                    if let monday = mark.as(String.self), let number = weeks.first(where: { $0.monday == monday })?.number, number % 2 == 0 {
                        let isNow = number == 0
                        AxisValueLabel(anchor: .top, collisionResolution: .disabled) {
                            Text(calendarDate(monday)?.formatted(.dateTime.day(.twoDigits).month(.twoDigits)) ?? monday).font(.caption.weight(isNow ? .bold : .regular)).monospacedDigit()
                                .foregroundStyle(isNow ? AnyShapeStyle(.primary) : AnyShapeStyle(Color.quiet)).fixedSize()
                        }
                    }
                }
            }
            .frame(height: 150)
            .dynamicTypeSize(...DynamicTypeSize.xxLarge) // twelve numbers next to each other
            if hasPlans {
                HStack(spacing: 16) {
                    key("Run", Color.accentColor)
                    key("Planned", Color.quiet.opacity(0.35))
                }
                .accessibilityHidden(true)
            }
        }
        .padding(.top, 8)
    }

    private func key(_ text: String, _ color: Color) -> some View {
        HStack(spacing: 6) { RoundedRectangle(cornerRadius: 3).fill(color).frame(width: 14, height: 14); Text(text).font(.footnote).foregroundStyle(Color.quiet) }
    }
}

private struct StatsRows: View {
    let stats: RunStats

    var body: some View {
        Section {
            Figures(items: [("Distance", "\(plain((Double(stats.metres) / 1000).rounded())) km"), ("Runs", "\(stats.runs)"), ("Time", stats.seconds < 3600 ? "\(stats.seconds / 60) min" : "\(stats.seconds / 3600) h")])
            if let average = stats.averageWeekM { row("A week on average", "The last four whole weeks", "\(km(average)) km") }
            if let pace = stats.paceS { row("Average pace", "The last 28 days", "\(clock(pace)) /km") }
            if let longest = stats.longest { row("Longest run", "\(longest.name), \(dayText(longest.performedOn))", kilometres(longest.distanceM)) }
        } header: {
            Text("Last 12 months")
        }
    }

    private func row(_ title: String, _ detail: String, _ value: String) -> some View { InfoRow(title: title, detail: detail, value: value) }
}

private func km(_ metres: Int) -> String { oneDecimal(metres) }

/// Every run in the log, by month.
struct AllRunsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        List {
            ForEach(model.log?.runsByMonth ?? [], id: \.month) { month in
                Section {
                    ForEach(month.runs) { RunRow(run: $0, title: $0.name, day: dayText($0.performedOn)) }
                } header: {
                    LabeledContent((calendarDate(month.month + "-01") ?? .now).formatted(.dateTime.month(.wide).year()), value: "\(km(month.runs.reduce(0) { $0 + $1.distanceM })) km")
                }
            }
            Section {} footer: { Note { Text("The last 13 months. Older races are under Races.") } }
        }
        .navigationTitle("All runs")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Every run in the plan, by week.
struct PlannedRunsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        List {
            if let problem = model.problem { Problem(problem) }
            if let log = model.log {
                let weeks = log.plannedRunWeeks(now: model.now)
                ForEach(weeks, id: \.monday) { week in
                    Section {
                        ForEach(week.runs) { PlannedRow(workout: $0, log: log, day: dayText($0.body.plannedOn)) }
                    } header: {
                        LabeledContent("Week of \(shortDay(week.monday))", value: "\(km(week.runs.reduce(0) { $0 + ($1.body.distanceM ?? 0) })) km")
                    }
                }
                if weeks.isEmpty { ContentUnavailableView("Nothing planned", systemImage: "calendar") }
            }
        }
        .navigationTitle("Planned runs")
        .navigationBarTitleDisplayMode(.inline)
    }
}
