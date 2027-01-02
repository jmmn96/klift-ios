import KliftKit
import SwiftUI

/// Today (klift ADR 0037, 0067): on the dark platform what to do now, and on the light sheet under it the week, how your lifts move, the muscles and what
/// is coming up.
struct TodayView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var look
    @State private var isNaming = false
    @State private var isAddingPast = false
    @State private var name = ""
    @State private var isAskingHelp = false
    @State private var isPlanning = false
    @State private var checking: PlannedWorkout?
    @State private var isEnding = false
    @State private var isShort = false
    @State private var isShowingSettings = false
    @State private var isShowingTimer = false
    @State private var topHeight: CGFloat = 0
    @State private var isPastTop = false
    /// iOS ignores the colour of the bar for the clock and the battery when it is set before the page shows.
    @State private var isShown = false
    /// Planning a gym week came before the question about runs.
    @AppStorage("hasNotAskedAboutRuns") private var hasNotAsked = false

    var body: some View {
        ScrollView {
            if let log = model.log {
                let due = DueMuscles(log, now: model.now)
                VStack(spacing: 0) {
                    VStack(alignment: .leading, spacing: 0) {
                        TodayCard(log: log, due: due, isShort: isShort, onCheckIn: { checking = $0 }, onEnd: { isEnding = true }, onEmptySession: ask) { isAddingPast = true }
                        notices.padding(.horizontal, 20).padding(.top, 12)
                    }
                    .padding(.top, isShort ? 0 : 4)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { topHeight = $0 }
                    sheet(log, due)
                }
            }
        }
        .background(Color.rubber.ignoresSafeArea())
        .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top > max(80, topHeight - 56) } action: { _, isPast in withAnimation(.snappy(duration: 0.2)) { isPastTop = isPast } }
        .onGeometryChange(for: Bool.self) { $0.size.height + $0.safeAreaInsets.top + $0.safeAreaInsets.bottom < 760 } action: { isShort = $0 } // an iPhone SE
        .navigationTitle("Today")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { TodayBar(isPastTop: isPastTop, start: start, onTimer: { isShowingTimer = true }) { isShowingSettings = true } }
        .toolbarBackground(Color.rubber, for: .navigationBar)
        .toolbarBackgroundVisibility(isPastTop ? .visible : .hidden, for: .navigationBar)
        .toolbarColorScheme(isShown ? .dark : nil, for: .navigationBar)
        .onAppear { isShown = true }
        .onDisappear { isShown = false }
        .alert("Start session", isPresented: $isNaming) {
            TextField("Name (optional)", text: $name)
            Button("Cancel", role: .cancel) {}
            Button("Start") { Task { await model.startSession(title: name) } }
        }
        // On the page and not on a row or its card: see `changingPlan` in KliftApp.swift
        .sheet(item: $checking) { workout in if let log = model.log { CheckInView(workout: workout, log: log) } }
        .sheet(isPresented: $isShowingSettings) { SettingsView() }
        .sheet(isPresented: $isShowingTimer) { TimerView() }
        .sheet(isPresented: $isEnding) { SessionForm(session: model.openSession) }
        .sheet(isPresented: $isAddingPast) { SessionForm(session: nil) }
        .sheet(isPresented: $isAskingHelp) { HelpForm(model.log?.profile) { if $0.level == .runs { model.todayPath.append(.runPlan) } } }
        .sheet(isPresented: $isPlanning) { PlanEditor(PlannedBody(on: calendarDay(.now), model.log?.showsRuns == true ? .run : .gym), title: "Add to schedule") { await model.save($0) } }
    }

    /// The main button again, for when the top is scrolled away. Nil when there is nothing to start.
    private var start: TodayBar.Start? {
        guard let log = model.log else { return nil }
        switch log.firstCard(DueMuscles(log, now: model.now), now: model.now, wentOn: model.wentOn, touched: model.touched) {
        case .open(let session): return .init(name: session.name, detail: "", title: String(localized: "Continue")) { model.show(session.id) }
        case .suggestion(let suggestion):
            return .init(name: suggestion.name, detail: log.preview(log.plan(of: suggestion), now: model.now).main?.top ?? "", title: String(localized: "Start")) { await model.start(suggestion) }
        case .planned(let plan):
            if plan.body.kind == .run { return .init(name: plan.body.name, detail: "", title: String(localized: "Log")) { model.runDraft = RunDraft(doing: plan, today: calendarDay(.now), races: model.raceList) } }
            if plan.body.isStretching { return .init(name: plan.body.name, detail: "", title: String(localized: "Start")) { model.startStretching(log.stretchToStart(now: .now)) } }
            guard plan.body.kind == .gym, let routine = log.routines.first(where: { $0.id == plan.body.routineId }) else { return nil }
            return .init(name: plan.body.name, detail: log.preview(log.plan(of: routine), now: model.now).main?.top ?? "", title: String(localized: "Start")) { await model.start(routine) }
        default: return nil
        }
    }

    // MARK: Under the button

    /// Something went wrong, or what you see isn't the latest.
    @ViewBuilder private var notices: some View {
        VStack(alignment: .leading, spacing: 8) {
            if model.isCopy {
                if model.isRefreshing {
                    HStack(spacing: 10) { ProgressView().tint(.white); Text("Getting your latest log…") }
                } else {
                    Text("This is your last saved log. You can log sets; saving needs a connection.")
                    if let problem = model.problem { Problem(problem) }
                    Button("Try again", systemImage: "arrow.clockwise") { Task { await model.load() } }.buttonStyle(ChipButton())
                }
            } else if let problem = model.problem { Problem(problem) }
            UnsentNote()
        }
        .font(.subheadline).foregroundStyle(.white).environment(\.colorScheme, .dark)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: The sheet

    private func sheet(_ log: Log, _ due: DueMuscles) -> some View {
        VStack(alignment: .leading, spacing: 30) {
            VStack(alignment: .leading, spacing: 16) {
                RaceBanners(isSoonest: true).sheetCard()
                HomeWeek(log: log)
                MonthOffer(log: log)
                RaceBanners(isSoonest: false).sheetCard()
                if log.profile == nil || (hasNotAsked && log.profile?.level == .lifts), !model.isCopy { HelpCard { isAskingHelp = true }.sheetCard() }
                if !model.isCopy { HealthCard().sheetCard(); RunQuestion().sheetCard() }
            }
            alsoToday(log, due)
            HomeSession(log: log, due: due)
            if let trend = log.bestTrend(now: model.now) { HomeTrend(trend: trend) }
            HomeMuscles(log: log, due: due)
            if log.hasSchedule || log.gymWeek != nil { schedule(log) }
        }
        .padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 30)
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(Color.primary)
        .background(Color.chalk)
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 28, topTrailingRadius: 28))
        .padding(.top, 16)
        .safeAreaInset(edge: .bottom, spacing: 0) { HomeRecord(log: log) }
    }

    /// What is planned for today besides the first card. While a session is going on, the gym plan is what you are doing.
    @ViewBuilder private func alsoToday(_ log: Log, _ due: DueMuscles) -> some View {
        let plans = log.alsoToday(due, now: model.now, wentOn: model.wentOn)
        let offersLifting = log.offersLiftingToday(due, now: model.now, wentOn: model.wentOn)
        if !plans.isEmpty || offersLifting {
            HomeSection(String(localized: "Also today")) {
                ForEach(plans) { plan in
                    VStack(alignment: .leading, spacing: 4) {
                        PlannedRow(workout: plan, log: log, onCheckIn: { checking = plan })
                        if plan.body.kind == .run, !model.checkedIn.has(plan) { CheckInButton { checking = plan }.buttonStyle(.bordered).padding(.bottom, 8) }
                        if plan.body.isStretching { Button("Start") { model.startStretching(log.stretchToStart(now: .now)) }.buttonStyle(.bordered).disabled(model.isBusy).accessibilityLabel("Start stretching").padding(.bottom, 8) }
                    }
                    .homeRow()
                }
                if offersLifting {
                    Button("Add lifting today", systemImage: "dumbbell") { model.liftingDay = LiftingDay(calendarDay(model.now)) }
                        .buttonStyle(.plain).disabled(model.isBusy).homeRow()
                }
            }
        }
    }

    /// The next three days with something on them, and the race.
    private func schedule(_ log: Log) -> some View {
        let all = log.upcoming(now: model.now).filter { $0.body.plannedOn > calendarDay(model.now) }, race = log.nextRace(now: model.now)
        let next = Array(all.prefix(3)), last = race.flatMap { race in next.contains { $0.id == race.id } || race.body.plannedOn <= calendarDay(model.now) ? nil : race }
        return VStack(alignment: .leading, spacing: 10) {
            ComingUpHeader(log: log, onAdd: { isPlanning = true }) { model.todayPath.append($0) }.font(.homeTitle)
            VStack(alignment: .leading, spacing: 0) {
                Rectangle().fill(Color.primary).frame(height: 2)
                ForEach(next + [last].compactMap(\.self)) { ComingUpRow(workout: $0, log: log).homeRow() }
                PlanningRows(log: log, isEmpty: all.isEmpty).frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
            }
        }
        .buttonStyle(.plain)
    }

    private func ask() {
        name = ""
        isNaming = true
    }
}

/// The day and the way to the timer and yourself. Scrolled down, it says what there is to do, with its button.
private struct TodayBar: ToolbarContent {
    struct Start { let name, detail, title: String; let action: () async -> Void }

    @Environment(AppModel.self) private var model
    let isPastTop: Bool
    let start: Start?
    let onTimer: () -> Void
    let onSettings: () -> Void

    var body: some ToolbarContent {
        let isStart = isPastTop && start != nil
        if #available(iOS 26, *) { ToolbarItem(placement: .topBarLeading) { title }.sharedBackgroundVisibility(.hidden) } else { ToolbarItem(placement: .topBarLeading) { title } }
        ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1).accessibilityHidden(true) } // the title is for the way back only
        if isStart, let start {
            ToolbarItem(placement: .topBarTrailing) {
                Button { Task { await start.action() } } label: { Text(start.title).fontWeight(.semibold).foregroundStyle(.white).padding(.horizontal, 6) }.mainAction().controlSize(.regular).buttonBorderShape(.capsule).disabled(model.isBusy)
                    .accessibilityLabel("\(start.title) \(start.name)")
            }
        } else {
            ToolbarItem(placement: .topBarTrailing) { Button("Timer", systemImage: "timer", action: onTimer) }
            let you = Button(action: onSettings) { YourPlate(me: model.me) }.accessibilityLabel("Settings")
            if #available(iOS 26, *) { ToolbarItem(placement: .topBarTrailing) { you }.sharedBackgroundVisibility(.hidden) } else { ToolbarItem(placement: .topBarTrailing) { you } }
        }
    }

    private var title: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            if isPastTop, let start {
                Text(start.name).font(.system(.title2, weight: .semibold).width(.condensed)).foregroundStyle(.white)
                if !start.detail.isEmpty { Text(start.detail).font(.subheadline).foregroundStyle(Color.quietOnDark) }
            } else {
                Text(model.now.formatted(.dateTime.weekday(.wide).day().month(.wide)).firstUppercased).font(.subheadline.weight(.medium)).foregroundStyle(Color.quietOnDark)
            }
        }
        .lineLimit(1).fixedSize()
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }
}

extension Array where Element: Hashable {
    func uniqued() -> [Element] {
        var seen = Set<Element>()
        return filter { seen.insert($0).inserted }
    }
}
