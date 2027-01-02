import KliftKit
import SwiftUI
import UserNotifications

@main
struct KliftApp: App {
    @State private var model: AppModel
    @Environment(\.scenePhase) private var phase

    /// The model is made here, not with the first screen: a button on the lock screen starts the app without one, and needs it at once.
    init() {
        _model = State(initialValue: AppModel())
        UNUserNotificationCenter.current().delegate = AlertDelegate.shared
    }

    var body: some Scene {
        WindowGroup {
            Gate().environment(model).modifier(RestTaps())
        }
        .onChange(of: phase, initial: true) {
            if phase == .active { model.cameToFront() }
            if phase != .active { model.leftScreen() }
            RestClock.shared.setOnScreen(phase == .active)
            if phase == .background, !model.raceReminders.isEmpty { RaceAlerts.askForCheck() }
        }
        .backgroundTask(.appRefresh(RaceAlerts.check)) { await model.checkRacesInBackground() }
    }
}

/// The app, the sign-in screen, or nothing while the tokens can't be read yet.
private struct Gate: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        switch model.isSignedIn {
        case .some(true): RootView()
        case .some(false): SignInView()
        case .none: Color(.systemBackground)
        }
    }
}

/// Taps you feel in the last three seconds of a rest, and at the end.
private struct RestTaps: ViewModifier {
    func body(content: Content) -> some View {
        content.sensoryFeedback(trigger: RestClock.shared.lastSeconds) { (_: Int?, second: Int?) -> SensoryFeedback? in
            guard let second else { return nil }
            return second == 0 ? .success : .impact
        }
    }
}

enum AppTab: Hashable { case today, calendar, run, progress, library }

struct CalendarSpot: Equatable {
    var month = 0
    var day: String?
}

/// The screens that open on top of a tab.
enum Route: Hashable { case stretching, counting, month(Int), session(UUID), exercise(Int), records(Int), bestByReps(Int), percentages(Int), allRecords, muscle(Muscle), muscles, weight, week(Int), gymWeek, runPlan, allRuns, predictions, plannedRuns, allRaces, raceLists, raceSeries(String), listedRace(series: String, race: String) }

/// Four tabs: what to do, when, how it goes, and what there is (klift ADR 0037), and one for running for who runs with Klift (klift ADR 0053). The system draws the bar in Liquid Glass from iOS 26.
struct RootView: View {
    @Environment(AppModel.self) private var model

    /// What Klift made, or a session that becomes a routine. The editor opens after that screen is gone: two at once don't show.
    @State private var made: RoutineDraft?

    private func openMade() { if let made { (model.routineDraft, self.made) = (made, nil) } }

    var body: some View {
        @Bindable var model = model
        Group {
            if model.log == nil {
                LoadingView()
            } else if model.isFirstDay {
                FirstDayView()
            } else {
                TabView(selection: $model.tab) {
                    Tab("Today", systemImage: "figure.strengthtraining.traditional", value: AppTab.today) {
                        NavigationStack(path: $model.todayPath) { TodayView().routes() }.modifier(RestInset())
                    }
                    Tab("Calendar", systemImage: "calendar", value: AppTab.calendar) { NavigationStack(path: $model.calendarPath) { CalendarView().routes() }.modifier(RestInset()) }
                    if model.log?.showsRuns == true {
                        // its own key: "Run" is also the noun, which is another word in Spanish
                        Tab(String(localized: "tab.run", defaultValue: "Run"), systemImage: "figure.run", value: AppTab.run) { NavigationStack(path: $model.runPath) { RunTab().routes() }.modifier(RestInset()) }
                    }
                    Tab("Progress", systemImage: "chart.line.uptrend.xyaxis", value: AppTab.progress) { NavigationStack { ProgressTab().routes() }.modifier(RestInset()) }
                    Tab("Library", systemImage: "books.vertical", value: AppTab.library) { NavigationStack { LibraryView().routes() }.modifier(RestInset()) }
                }
                .onChange(of: model.log?.showsRuns) { if model.tab == .run, model.log?.showsRuns != true { model.tab = .today } } // "Weights only" takes the tab away
                .modifier(ShrinkingTabBar())
                .modifier(RestAccessory())
            }
        }
        .foregroundStyle(Color.primary) // headings of lists too; a note under a list goes in `Note`
        .fullScreenCover(isPresented: Binding { model.draft != nil } set: { if !$0 { model.draft = nil } }, onDismiss: model.presentRefused) { LiftEditor() }
        .sheet(isPresented: Binding { model.wodDraft != nil } set: { if !$0 { model.wodDraft = nil } }) { WodEditor() }
        // Here and not on its row: iOS 26 makes a screen on a row again when a menu on it opens, which closes the menu and loses what you typed
        .sheet(item: $model.changingPlan) { plan in PlanEditor(plan.body, title: "Change plan") { await model.save($0, id: plan.id) } }
        .sheet(item: $model.routing, onDismiss: { model.problem = nil }) { RouteView(workout: $0) }
        .alert("Route", isPresented: Binding { model.routeNote != nil } set: { if !$0 { model.routeNote = nil } }) {} message: { Text(model.routeNote ?? "") }
        .sheet(item: $model.liftingDay, onDismiss: { model.problem = nil }) { LiftingDayView(day: $0.day) }
        .sheet(isPresented: $model.isMakingRoutine, onDismiss: openMade) {
            if let log = model.log { RoutineMakerView(log) { made = $0 } }
        }
        .sheet(isPresented: Binding { model.routineDraft != nil && !model.isRoutineForPlan } set: { if !$0 { model.routineDraft = nil } }) { RoutineEditor() }
        .sheet(isPresented: Binding { model.runDraft != nil } set: { if !$0 { model.runDraft = nil } }) { RunEditor() }
        .sheet(item: $model.ratingRun, onDismiss: { model.problem = nil }) { RunRatingView(run: $0) }
        .sheet(isPresented: Binding { model.activityDraft != nil } set: { if !$0 { model.activityDraft = nil } }) { ActivityEditor() }
        // The list of a session, then its player. Only the model closes it: Close, saved or thrown away. Measuring comes once it is gone
        .fullScreenCover(isPresented: Binding { model.stretchClock != nil || model.stretchToSee != nil } set: { _ in }, onDismiss: model.measureNext) { StretchCover() }
        .sheet(item: $model.measuring, onDismiss: { model.problem = nil }) { StretchMeasureView($0) }
        .fullScreenCover(item: Bindable(model).summary, onDismiss: openMade) { summary in
            SummaryView(summary: summary) { made = model.log.map { RoutineDraft(from: summary.session, in: $0) } }
        }
        .modifier(Celebrations())
        .task(id: model.log == nil || model.isCopy) { if let log = model.log, !model.isCopy { Drawings.shared.update(log.exercises, from: model.web) } }
        .task { if model.log == nil { await model.load() } }
        .onOpenURL { model.open(widget: $0) }
        .onChange(of: model.log == nil ? nil : RaceAlerts.shared.opened, initial: true) { _, id in if let id { model.openRace(id) } }
    }
}

private struct ShrinkingTabBar: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26, *) { content.tabBarMinimizeBehavior(.onScrollDown) } else { content }
    }
}

private struct LoadingView: View {
    @Environment(AppModel.self) private var model
    @State private var isSlow = false

    var body: some View {
        if let problem = model.problem {
            ContentUnavailableView {
                Label("Couldn't load your log", systemImage: "exclamationmark.triangle")
            } description: {
                Text(problem)
            } actions: {
                Button("Try again") { Task { await model.load() } }
                Button("Sign out") { Task { await model.signOut() } }
            }
        } else {
            VStack(spacing: 12) {
                ProgressView()
                if isSlow {
                    Text("Waking the database. The first load after a break takes up to 20 seconds.")
                        .font(.callout).foregroundStyle(Color.quiet).multilineTextAlignment(.center)
                }
            }
            .padding(32)
            .task {
                try? await Task.sleep(for: .seconds(2.5))
                isSlow = !Task.isCancelled
            }
        }
    }
}

private struct Routes: ViewModifier {
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        content
            .refreshable { await model.load() }
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .stretching: StretchPage()
                case .counting: CountingView()
                case .month(let number): MonthView(number: number)
                case .session(let id): SessionView(id: id)
                case .exercise(let id): ExerciseView(id: id)
                case .records(let id): LiftRecordsView(id: id)
                case .bestByReps(let id): BestByRepsView(id: id)
                case .percentages(let id): PercentagesView(id: id)
                case .allRecords: RecordsView()
                case .muscle(let muscle): MuscleView(muscle: muscle)
                case .muscles: MuscleMapView()
                case .weight: WeightView()
                case .week(let number): WeekView(number: number)
                case .gymWeek: GymWeekView()
                case .runPlan: RunPlanView()
                case .allRuns: AllRunsView()
                case .predictions: PredictionsView()
                case .plannedRuns: PlannedRunsView()
                case .allRaces: AllRacesView()
                case .raceLists: RaceListsView()
                case .raceSeries(let id): RaceSeriesView(id: id)
                case .listedRace(let series, let race): ListedRaceView(seriesId: series, key: race)
                }
            }
    }
}

extension View {
    /// What every tab's first screen has: pull to refresh and the screens it can open.
    func routes() -> some View { modifier(Routes()) }
}
