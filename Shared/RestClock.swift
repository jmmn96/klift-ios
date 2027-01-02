import ActivityKit
import KliftKit
import SwiftUI
import UserNotifications

/// What the Live Activity shows: the lift being logged, the rest, or both.
nonisolated struct GymAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        let lift: LiftStatus?
        let timer: RestTimer?
    }
}

/// What the lock screen can do to the lift being logged. The app fills it in.
protocol LiftActions: AnyObject {
    func doneNextSet()
    func nudgeNextSet(by kg: Double)
    func saveFromLockScreen() async
}

/// The one timer of the app. It keeps the saved timer, the alert at the end and the Live Activity in step.
/// The buttons on the lock screen use it too: iOS then runs the app in the background, also while locked.
@Observable
final class RestClock {
    static let shared = RestClock()
    private static let key = "restTimer", liftKey = "liftStatus", alert = "rest-over"

    private(set) var timer: RestTimer?
    @ObservationIgnored private(set) var lift: LiftStatus?
    @ObservationIgnored weak var actions: (any LiftActions)?
    /// 3, 2, 1 and 0 in the last seconds, for the taps you feel.
    private(set) var lastSeconds: Int?
    private(set) var canAlert = true
    @ObservationIgnored private var isOnScreen = false
    @ObservationIgnored private var ticking: Task<Void, Never>?
    @ObservationIgnored private var syncing: Task<Void, Never>?

    private init() { read() }

    // MARK: What you can do with it

    func start(_ seconds: Int, _ label: String, doneText: String = String(localized: "Rest over", table: "Shared")) {
        guard let new = RestTimer(seconds: seconds, label: label, doneText: doneText, now: .now) else { return }
        timer = new
        changed()
    }

    func add(_ seconds: Int) { timer?.add(seconds, at: .now); changed() }
    func togglePause() { timer?.togglePause(at: .now); changed() }
    func stop() { timer = nil; changed() }

    /// Shows this lift on the lock screen. Nil takes it away.
    func show(_ lift: LiftStatus?) {
        guard lift != self.lift else { return }
        self.lift = lift
        UserDefaults.standard.set(lift.flatMap { try? JSONEncoder().encode($0) }, forKey: Self.liftKey)
        syncing = Task { [before = syncing] in
            await before?.value
            await updateActivity()
        }
    }

    /// The scene came to the front or left it.
    func setOnScreen(_ on: Bool) {
        isOnScreen = on
        guard on else { ticking?.cancel(); return }
        read()
        changed()
    }

    /// Waits until the alert and the Live Activity match the timer.
    func settle() async { await syncing?.value }

    // MARK: -

    /// UserDefaults, because the buttons must work while the iPhone is locked. It says no more than the lock screen does.
    private func read() {
        timer = UserDefaults.standard.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(RestTimer.self, from: $0) }
        timer?.check(at: .now)
        if timer?.isStale(at: .now) == true { timer = nil }
        lift = UserDefaults.standard.data(forKey: Self.liftKey).flatMap { try? JSONDecoder().decode(LiftStatus.self, from: $0) }
    }

    private func changed() {
        UserDefaults.standard.set(timer.flatMap { try? JSONEncoder().encode($0) }, forKey: Self.key)
        tick()
        // One after the other: a late answer to an older change must not bring its alert back.
        syncing = Task { [before = syncing] in
            await before?.value
            await updateActivity()
            await updateAlert()
        }
    }

    /// While the app is on screen: counts the last seconds, and notices the end.
    private func tick() {
        ticking?.cancel()
        lastSeconds = nil
        guard isOnScreen, let end = timer?.end else { return }
        ticking = Task {
            for second in [3, 2, 1, 0] {
                let wait = end.timeIntervalSinceNow - Double(second)
                if wait < 0, second > 0 { continue }
                try? await Task.sleep(for: .seconds(max(0, wait)))
                if Task.isCancelled { return }
                if second > 0 { lastSeconds = second }
            }
            timer?.check(at: .now)
            changed()
            lastSeconds = 0
        }
    }

    private func updateActivity() async {
        // On screen, the app shows the end of a rest itself. Otherwise it stays on the lock screen until you look.
        let shown = timer.flatMap { $0.isOver && isOnScreen ? nil : $0 }
        guard lift != nil || shown != nil else { return await Self.endActivity() }
        await Self.showActivity(.init(lift: lift, timer: shown), canStart: isOnScreen)
    }

    nonisolated private static func endActivity() async {
        for activity in Activity<GymAttributes>.activities { await activity.end(nil, dismissalPolicy: .immediate) }
    }

    nonisolated private static func showActivity(_ state: GymAttributes.ContentState, canStart: Bool) async {
        // Stale at the end of the rest: the system then draws it once more without the app having to run. That can
        // take a minute or two, so 0:00 has to make sense as well.
        let content = ActivityContent(state: state, staleDate: state.timer?.end)
        for activity in Activity<GymAttributes>.activities where activity.activityState == .active || activity.activityState == .stale {
            await activity.update(content)
            return
        }
        // iOS lets an app start one only while it is on screen.
        if canStart, ActivityAuthorizationInfo().areActivitiesEnabled { _ = try? Activity.request(attributes: GymAttributes(), content: content) }
    }

    private func updateAlert() async {
        let center = UNUserNotificationCenter.current()
        if timer?.isOver == true {
            // Its alert goes off at this very moment: leave it alone. One that is still waiting is from before "−15" ended the rest.
            try? await Task.sleep(for: .seconds(1))
            if timer?.isOver == true { center.removePendingNotificationRequests(withIdentifiers: [Self.alert]) }
            return
        }
        center.removeDeliveredNotifications(withIdentifiers: [Self.alert])
        guard timer?.end != nil else { // skipped or paused
            center.removePendingNotificationRequests(withIdentifiers: [Self.alert])
            return
        }
        var status = await center.notificationSettings().authorizationStatus
        if status == .notDetermined, isOnScreen {
            _ = try? await center.requestAuthorization(options: [.alert, .sound])
            status = await center.notificationSettings().authorizationStatus
        }
        canAlert = status != .denied
        guard let timer, let end = timer.end, end.timeIntervalSinceNow > 0.1 else { return } // it may have changed while you were asked
        // The same identifier: it replaces an alert that is still waiting.
        let content = UNMutableNotificationContent()
        (content.title, content.body, content.sound) = (timer.doneText, timer.label, .default)
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: end.timeIntervalSinceNow, repeats: false)
        try? await center.add(UNNotificationRequest(identifier: Self.alert, content: content, trigger: trigger))
    }
}
