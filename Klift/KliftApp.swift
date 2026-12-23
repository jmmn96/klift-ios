import KliftKit
import SwiftUI
import UserNotifications

@main
struct KliftApp: App {
    @State private var model = AppModel()
    @Environment(\.scenePhase) private var phase

    init() { UNUserNotificationCenter.current().delegate = AlertDelegate.shared }

    var body: some Scene {
        WindowGroup {
            Gate().environment(model).modifier(RestTaps())
        }
        .onChange(of: phase, initial: true) {
            if phase == .active {
                model.readSignIn()
                Task { await model.readHealth() }
            }
            RestClock.shared.setOnScreen(phase == .active)
        }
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

enum AppTab: Hashable { case train, exercises, history, records, body }

/// The screens that open on top of a tab.
enum Route: Hashable { case session(UUID), exercise(Int), records(Int), muscle(Muscle), week, runPlan }

/// The tabs of the web app (klift ADR 0028). The system draws the bar in Liquid Glass from iOS 26.
struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Group {
            if model.log == nil {
                LoadingView()
            } else {
                TabView(selection: $model.tab) {
                    Tab("Train", systemImage: "figure.strengthtraining.traditional", value: AppTab.train) {
                        NavigationStack(path: $model.trainPath) { TrainView().routes() }.modifier(RestInset())
                    }
                    Tab("Exercises", systemImage: "dumbbell", value: AppTab.exercises) { NavigationStack { ExercisesView().routes() }.modifier(RestInset()) }
                    Tab("History", systemImage: "calendar", value: AppTab.history) { NavigationStack { HistoryView().routes() }.modifier(RestInset()) }
                    Tab("Records", systemImage: "trophy", value: AppTab.records) { NavigationStack { RecordsView().routes() }.modifier(RestInset()) }
                    Tab("Body", systemImage: "figure.arms.open", value: AppTab.body) { NavigationStack { BodyView().routes() }.modifier(RestInset()) }
                }
                .modifier(ShrinkingTabBar())
                .modifier(RestAccessory())
            }
        }
        .modifier(ReadableGrey())
        .fullScreenCover(isPresented: Binding { model.draft != nil } set: { if !$0 { model.draft = nil } }) { LiftEditor() }
        .sheet(isPresented: Binding { model.wodDraft != nil } set: { if !$0 { model.wodDraft = nil } }) { WodEditor() }
        .sheet(isPresented: Binding { model.routineDraft != nil } set: { if !$0 { model.routineDraft = nil } }) { RoutineEditor() }
        .sheet(isPresented: Binding { model.runDraft != nil } set: { if !$0 { model.runDraft = nil } }) { RunEditor() }
        .fullScreenCover(item: Bindable(model).summary) { SummaryView(summary: $0) }
        .modifier(Celebrations())
        .task(id: model.log == nil || model.isCopy) { if let log = model.log, !model.isCopy { Drawings.shared.update(log.exercises, from: model.web) } }
        .task { if model.log == nil { await model.load() } }
    }
}

/// The system's grey for secondary text is about 3.4:1 on white, and Apple's minimum for text is 4.5:1. This one is 5.9:1 there, and 5.2:1 on
/// the grey behind the cards. In dark mode it is about the system's own.
struct ReadableGrey: ViewModifier {
    func body(content: Content) -> some View {
        content.foregroundStyle(Color.primary, Color(light: 0x646469, dark: 0xa3a3ab), Color(.tertiaryLabel))
            .symbolRenderingMode(.monochrome) // or symbols take the three styles for their layers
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
                        .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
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
    @State private var isShowingSettings = false
    @State private var isShowingTimer = false

    func body(content: Content) -> some View {
        content
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button("Timer", systemImage: "timer") { isShowingTimer = true }
                    Button("Settings", systemImage: "gearshape") { isShowingSettings = true }
                }
            }
            .sheet(isPresented: $isShowingSettings) { SettingsView() }
            .sheet(isPresented: $isShowingTimer) { TimerView() }
            .refreshable { await model.load() }
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .session(let id): SessionView(id: id)
                case .exercise(let id): ExerciseView(id: id)
                case .records(let id): LiftRecordsView(id: id)
                case .muscle(let muscle): MuscleView(muscle: muscle)
                case .week: WeekView()
                case .runPlan: RunPlanView()
                }
            }
    }
}

extension View {
    /// What every tab's first screen has: settings, pull to refresh and the screens it can open.
    func routes() -> some View { modifier(Routes()) }
}
