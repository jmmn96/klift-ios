import KliftKit
import SwiftUI

@main
struct KliftApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            Group {
                if model.isSignedIn { RootView() } else { SignInView() }
            }
            .environment(model)
        }
    }
}

enum AppTab: Hashable { case train, exercises, history, records, body }

/// The screens that open on top of a tab.
enum Route: Hashable { case session(UUID), exercise(Int), records(Int) }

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
                        NavigationStack(path: $model.trainPath) { TrainView().routes() }
                    }
                    Tab("Exercises", systemImage: "dumbbell", value: AppTab.exercises) { NavigationStack { ExercisesView().routes() } }
                    Tab("History", systemImage: "calendar", value: AppTab.history) { NavigationStack { HistoryView().routes() } }
                    Tab("Records", systemImage: "trophy", value: AppTab.records) { NavigationStack { RecordsView().routes() } }
                    Tab("Body", systemImage: "figure.arms.open", value: AppTab.body) { NavigationStack { BodyView().routes() } }
                }
                .modifier(ShrinkingTabBar())
            }
        }
        .sheet(isPresented: Binding { model.draft != nil } set: { if !$0 { model.draft = nil } }) { LiftEditor() }
        .task { if model.log == nil { await model.load() } }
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

    func body(content: Content) -> some View {
        content
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Settings", systemImage: "gearshape") { isShowingSettings = true }
                }
            }
            .sheet(isPresented: $isShowingSettings) { SettingsView() }
            .refreshable { await model.load() }
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .session(let id): SessionView(id: id)
                case .exercise(let id): ExerciseView(id: id)
                case .records(let id): LiftRecordsView(id: id)
                }
            }
    }
}

extension View {
    /// What every tab's first screen has: settings, pull to refresh and the screens it can open.
    func routes() -> some View { modifier(Routes()) }
}
