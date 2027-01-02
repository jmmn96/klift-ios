import KliftKit
import SwiftUI

/// What the Run tab shows, kept while the app is open.
struct RunSpot: Equatable {
    enum Part: String, CaseIterable, Identifiable {
        case runs = "Runs", races = "Races"
        var id: String { rawValue }
        var name: String { self == .runs ? String(localized: "Runs") : String(localized: "Races") }
    }
    var part = Part.runs
    /// Of the race calendar: 0 is this month, and the day that was tapped.
    var month = 0
    var day: String?
}

/// Everything about running in one place, for who logs, plans or gets runs from Klift (klift ADR 0053): your runs, and races in a city you choose.
/// It looks like Today (klift ADR 0067): on the dark top the week, or the way to your race, and on the light sheet under it the rest (#152).
struct RunTab: View {
    @Environment(AppModel.self) private var model
    @State private var planning: PlannedBody?
    @State private var isShort = false
    @State private var topHeight: CGFloat = 0
    @State private var isPastTop = false
    /// iOS ignores the colour of the bar for the clock and the battery when it is set before the page shows.
    @State private var isShown = false

    var body: some View {
        @Bindable var model = model
        ScrollViewReader { scroll in
            ScrollView {
                if let log = model.log {
                    VStack(spacing: 0) {
                        top(log).onGeometryChange(for: CGFloat.self) { $0.size.height } action: { topHeight = $0 }
                        sheet(log)
                    }
                }
            }
            .id(model.run.part) // the other part starts at its top
            .onChange(of: model.run.part) { isPastTop = false }
            .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top > max(80, topHeight - 56) } action: { _, isPast in withAnimation(.snappy(duration: 0.2)) { isPastTop = isPast } }
            // The races of a tapped day are under the month. Halfway the screen, so that a small one shows some of both
            .task(id: model.run) {
                guard model.run.part == .races, model.run.day != nil else { return }
                try? await Task.sleep(for: .seconds(0.1)) // the page has to have the row first
                withAnimation { scroll.scrollTo(RaceRows.dayRow, anchor: .center) }
            }
        }
        // Dark above the page and light below it, for when it is pulled, or shorter than the screen
        .background { VStack(spacing: 0) { Color.rubber; Color.chalk }.ignoresSafeArea() }
        .onGeometryChange(for: Bool.self) { $0.size.height + $0.safeAreaInsets.top + $0.safeAreaInsets.bottom < 760 } action: { isShort = $0 } // an iPhone SE
        .task(id: model.predictionBasis) { await model.loadPredictions() }
        .task(id: model.run.part) { if model.run.part == .races { await model.loadRaces() } }
        .navigationTitle("Run")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Menu("Add", systemImage: "plus") {
                    Button("Log a run", systemImage: "figure.run") { model.runDraft = RunDraft(today: calendarDay(.now)) }
                    Button("Log a race", systemImage: "flag.checkered") { model.runDraft = RunDraft(today: calendarDay(.now), kind: .race) }
                    Button("Plan a run", systemImage: "calendar.badge.plus") { plan(on: calendarDay(.now)) }
                    Button("Plan a race", systemImage: "flag") { plan(on: calendarDay(.now), isRace: true) }
                }
            }
            ToolbarItem(placement: .principal) {
                Picker("Show", selection: $model.run.part) { ForEach(RunSpot.Part.allCases) { Text($0.name).tag($0) } }.pickerStyle(.segmented).frame(width: Language.current == .spanish ? 240 : 190) // "Competiciones" is long
            }
        }
        .toolbarBackground(Color.rubber, for: .navigationBar)
        .toolbarBackgroundVisibility(isPastTop ? .visible : .hidden, for: .navigationBar)
        .toolbarColorScheme(isShown ? .dark : nil, for: .navigationBar)
        .onAppear { isShown = true }
        .onDisappear { isShown = false }
        .sheet(item: $planning) { plan in PlanEditor(plan, title: "Add to schedule", kindIsFixed: true) { await model.save($0) } }
    }

    private func plan(on day: String, isRace: Bool = false) {
        var body = PlannedBody(on: day, .run)
        if isRace { body.runKind = .race }
        planning = body
    }

    private func top(_ log: Log) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if let problem = model.problem { Problem(problem).font(.subheadline) }
            switch model.run.part {
            case .runs: RunWeekView(log: log, isShort: isShort) { plan(on: $0) }
            case .races: RaceTop(log: log, isShort: isShort) { plan(on: calendarDay(.now), isRace: true) }
            }
        }
        .padding(.horizontal, 20).padding(.top, 4).padding(.bottom, isShort ? 18 : 24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(.white)
        .background(Color.rubber)
        .environment(\.colorScheme, .dark)
    }

    private func sheet(_ log: Log) -> some View {
        VStack(alignment: .leading, spacing: 30) {
            switch model.run.part {
            case .runs: RunRows(log: log)
            case .races: RaceRows(log: log)
            }
        }
        .padding(.horizontal, 20).padding(.top, 22).padding(.bottom, 30)
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(Color.primary)
        .background(Color.chalk)
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 28, topTrailingRadius: 28))
        .background(alignment: .top) { Color.rubber.frame(height: 40) } // behind the round corners
    }
}

extension PlannedBody: @retroactive Identifiable { public var id: String { "\(plannedOn) \(runKind?.rawValue ?? kind.rawValue)" } }

// MARK: Runs

/// What is next, what your runs point to, what you did and what it adds up to.
private struct RunRows: View {
    @Environment(AppModel.self) private var model
    let log: Log

    var body: some View {
        let stats = RunStats(log, now: model.now), ahead = log.upcoming(now: model.now).filter { $0.body.kind == .run }, runs = log.latestRuns
        // Today's run is on the dark top already
        let next = Array(ahead.filter { $0.body.plannedOn > calendarDay(model.now) }.prefix(3)), longest = next.compactMap(\.body.distanceM).max() ?? 0
        RunQuestion().sheetCard()
        HomeSection(String(localized: "Coming up")) {
            ForEach(next) { NextRunRow(workout: $0, longest: longest).homeRow() }
            if next.isEmpty { Text("Nothing planned").foregroundStyle(Color.quiet).homeRow() }
            if ahead.count > 3 { SheetLink(String(localized: "All \(ahead.count) planned runs"), to: .plannedRuns) }
            if log.plansRuns { SheetLink(log.hasRunPlan(now: .now) ? String(localized: "Plan runs again") : String(localized: "See the runs Klift proposes"), to: .runPlan) }
        }
        PredictionRows()
        HomeSection(String(localized: "Latest runs")) {
            ForEach(runs.prefix(3)) { LatestRunRow(run: $0).homeRow() }
            if runs.isEmpty { Text("No runs yet").foregroundStyle(Color.quiet).homeRow() }
            if runs.count > 3 { SheetLink(String(localized: "All \(runs.count) runs"), to: .allRuns) }
        }
        HomeSection(String(localized: "Km a week"), detail: stats.averageWeekM.map { String(localized: "\(oneDecimal($0)) km on average") } ?? "") { WeeksChart(weeks: stats.weeks, yours: model.me.colour).padding(.top, 14) }
        if stats.runs > 0 { StatsRows(stats: stats) }
    }
}

/// A row of the sheet that opens a screen.
struct SheetLink: View {
    let title: String
    let route: Route
    init(_ title: String, to route: Route) { (self.title, self.route) = (title, route) }

    var body: some View {
        NavigationLink(value: route) {
            HStack {
                Text(title).fontWeight(.semibold)
                Spacer(minLength: 8)
                Image(systemName: "chevron.right").imageScale(.small).fontWeight(.semibold).foregroundStyle(Color.quiet).accessibilityHidden(true)
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

/// A planned run: its day, what it is, and how it is built. The longest of the list is the widest.
private struct NextRunRow: View {
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.colorScheme) private var look
    let workout: PlannedWorkout
    let longest: Int

    var body: some View {
        let plan = workout.body, date = calendarDate(plan.plannedOn) ?? .now, isLarge = textSize.isAccessibilitySize
        let title = plan.title.isEmpty ? (plan.runKind ?? .other).name : plan.source == "self" ? plan.title : ServerText.planTitle(plan.title) // without the distance: that is next to it
        let parts: [String] = [isLarge ? plan.distanceM.map(kilometres) ?? "" : "", plan.pace ?? "", plan.stepText, plan.shownNotes]
        let details = parts.filter { !$0.isEmpty }.joined(separator: " · ")
        let width: CGFloat = max(12, 72 * CGFloat(plan.distanceM ?? 0) / CGFloat(max(1, longest)))
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 0) {
                Text(date.formatted(.dateTime.day())).font(.board(.title)).monospacedDigit()
                Text(date.formatted(.dateTime.weekday(.abbreviated))).font(.footnote).foregroundStyle(Color.quiet)
            }
            .frame(minWidth: 40, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).fontWeight(.semibold)
                if !details.isEmpty { Text(details).font(.subheadline).foregroundStyle(Color.quiet).lineLimit(isLarge ? nil : 2) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let metres = plan.distanceM, !isLarge {
                VStack(alignment: .trailing, spacing: 4) {
                    board(kilometres(metres)).lineLimit(1)
                    RunParts(parts: plan.runParts, height: 20, gap: 1, isOnDark: look == .dark).frame(width: width)
                }
                .frame(width: 76, alignment: .trailing)
            }
            RunPlanMenu(workout: workout).padding(.leading, -8).padding(.trailing, -10)
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(dayText(plan.plannedOn)): \(plan.name)")
    }
}

/// What you can do with a planned run.
struct RunPlanMenu: View {
    @Environment(AppModel.self) private var model
    let workout: PlannedWorkout

    var body: some View {
        Menu {
            Button("Log this run", systemImage: "figure.run") { model.runDraft = RunDraft(doing: workout, today: calendarDay(.now), races: model.raceList) }
            PlanOptions(workout: workout) { model.changingPlan = workout }
        } label: {
            Image(systemName: "ellipsis").fontWeight(.semibold).foregroundStyle(Color.quiet).frame(width: 44, height: 44).contentShape(.rect)
        }
        .menuStyle(.button).buttonStyle(.plain)
        .accessibilityLabel("Options for \(workout.body.name)")
        .disabled(model.isBusy)
    }
}

/// A run you did: how far first. A tap opens it.
private struct LatestRunRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var textSize
    let run: Run

    var body: some View {
        let isLarge = textSize.isAccessibilitySize
        let layout = isLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 12))
        Button { model.runDraft = RunDraft(editing: run) } label: {
            layout {
                board("\(oneDecimal(run.distanceM)) km", .title).lineLimit(1).minimumScaleFactor(0.7).frame(width: isLarge ? nil : 82, alignment: .leading)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(run.name).fontWeight(.semibold)
                        Spacer(minLength: 8)
                        Text(dayText(run.performedOn)).font(.subheadline).foregroundStyle(Color.quiet)
                    }
                    Text(([run.name == run.kind.name ? "" : run.kind.name, clock(run.durationS), run.pace] + (run.avgHr.map { [String(localized: "\($0) bpm")] } ?? []) + [run.notes]).filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.subheadline).foregroundStyle(Color.quiet)
                }
                .multilineTextAlignment(.leading)
            }
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
            .accessibilityElement(children: .combine)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens the run to change it")
    }
}

/// Filled is run, outlined is planned. The number is the height of the bar: both together.
private struct WeeksChart: View {
    let weeks: [RunStats.Week]
    let yours: YourColour

    var body: some View {
        let most = max(1, weeks.map { $0.doneM + $0.toDoM }.max() ?? 1)
        VStack(spacing: 6) {
            HStack(alignment: .bottom, spacing: 5) {
                ForEach(weeks) { week in
                    let isNow = week.number == 0, shown = week.doneM + week.toDoM
                    VStack(spacing: 4) {
                        if shown > 0 { Text("\(Int((Double(shown) / 1000).rounded()))").font(.board(.footnote)).monospacedDigit().foregroundStyle(isNow ? Color.primary : .quiet).fixedSize() }
                        WeekColumn(week: week, height: 120 * Double(shown) / Double(most), fill: isNow ? yours.color : .primary, edge: isNow && yours.isLight ? .rubber : nil, outline: .quiet)
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(isNow ? "This week" : "Week of \(shortDay(week.monday))")
                    .accessibilityValue(spoken(week))
                }
            }
            .frame(minHeight: 142, alignment: .bottom)
            .overlay(alignment: .bottom) { Rectangle().fill(Color.quiet.opacity(0.5)).frame(height: 2).offset(y: 2) }
            // The Monday of every second week, this one among them: twelve dates don't fit
            HStack(spacing: 5) {
                ForEach(weeks) { week in
                    Color.clear.frame(height: 16).overlay {
                        if week.number % 2 == 0 {
                            Text(calendarDate(week.monday)?.formatted(.dateTime.day(.twoDigits).month(.twoDigits)) ?? week.monday).font(.caption2.weight(week.number == 0 ? .bold : .regular)).monospacedDigit()
                                .foregroundStyle(week.number == 0 ? Color.primary : .quiet).fixedSize()
                        }
                    }
                }
            }
            .accessibilityHidden(true)
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge) // twelve numbers next to each other
    }

    private func spoken(_ week: RunStats.Week) -> String {
        let done: String? = week.doneM > 0 || week.number <= 0 ? "\(oneDecimal(week.doneM)) km" : nil, toDo: String? = week.toDoM > 0 ? String(localized: "\(oneDecimal(week.toDoM)) km planned") : nil
        return [done, toDo].compactMap(\.self).joined(separator: ", ")
    }
}

/// The km of a week as a bar: what was run is filled, from the floor up, and an outline goes around it to what is planned.
struct WeekColumn: View {
    let week: RunStats.Week
    let height: Double
    let fill: Color
    /// A light colour needs one on a light ground.
    var edge: Color?
    let outline: Color

    var body: some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 4), all = week.doneM + week.toDoM
        let done: CGFloat = all > 0 ? max(2, height * Double(week.doneM) / Double(all)) : 0
        ZStack(alignment: .bottom) {
            if week.doneM > 0 {
                shape.fill(fill).overlay { if let edge { shape.strokeBorder(edge, lineWidth: 1.5) } }.frame(height: done)
            }
            if week.toDoM > 0 { shape.strokeBorder(outline, lineWidth: 2) }
        }
        .frame(maxWidth: 44)
        .frame(height: all > 0 ? max(3, height) : 0)
    }
}

private struct StatsRows: View {
    let stats: RunStats

    var body: some View {
        HomeSection(String(localized: "Last 12 months")) {
            Figures(items: [(String(localized: "Distance"), "\(Int((Double(stats.metres) / 1000).rounded())) km"), (String(localized: "Runs"), "\(stats.runs)"), (String(localized: "Time"), stats.seconds < 3600 ? "\(stats.seconds / 60) min" : "\(stats.seconds / 3600) h")]).padding(.vertical, 12).homeRow()
            if let pace = stats.paceS { InfoRow(title: String(localized: "Average pace"), detail: String(localized: "The last 28 days"), value: "\(clock(pace)) /km").padding(.vertical, 8).homeRow() }
            if let longest = stats.longest { InfoRow(title: String(localized: "Longest run"), detail: "\(longest.name), \(dayText(longest.performedOn))", value: kilometres(longest.distanceM)).padding(.vertical, 8).homeRow() }
        }
    }
}

/// Every run in the log, by month.
struct AllRunsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        List {
            ForEach(model.log?.runsByMonth ?? [], id: \.month) { month in
                Section {
                    ForEach(month.runs) { RunRow(run: $0, title: $0.name, day: dayText($0.performedOn)) }
                } header: {
                    LabeledContent((calendarDate(month.month + "-01") ?? .now).formatted(.dateTime.month(.wide).year()), value: "\(oneDecimal(month.runs.reduce(0) { $0 + $1.distanceM })) km")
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
                        LabeledContent("Week of \(shortDay(week.monday))", value: "\(oneDecimal(week.runs.reduce(0) { $0 + ($1.body.distanceM ?? 0) })) km")
                    }
                }
                if weeks.isEmpty { ContentUnavailableView("Nothing planned", systemImage: "calendar") }
            }
        }
        .navigationTitle("Planned runs")
        .navigationBarTitleDisplayMode(.inline)
    }
}
