import KliftKit
import SwiftUI
import UserNotifications

/// The running timer, above the tab bar and in the lift editor.
struct RestBar: View {
    private var clock: RestClock { .shared }
    @State private var isOpen = false

    var body: some View {
        if let timer = clock.timer {
            HStack(spacing: 10) {
                Button { isOpen = true } label: {
                    HStack(spacing: 8) {
                        if timer.isOver {
                            Text(timer.doneText).fontWeight(.semibold)
                        } else {
                            RestTime(timer: timer).font(.title3.weight(.semibold)).lineLimit(1).fixedSize().frame(minWidth: 52, alignment: .leading) // large text broke it in two
                        }
                        Text(timer.isPaused ? String(localized: "Paused") : timer.label).font(.footnote).foregroundStyle(Color.quiet).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect)
                }
                .accessibilityLabel("Timer: \(timer.isOver ? timer.doneText : clockText(timer.left(at: .now))), \(timer.label)")
                if !timer.isOver {
                    Button("−15") { clock.add(-15) }.accessibilityLabel("15 seconds less")
                }
                Button("+15") { clock.add(15) }.accessibilityLabel("15 seconds more")
                Button(timer.isOver ? "Dismiss" : "Skip", systemImage: timer.isOver ? "xmark" : "forward.end.fill") { clock.stop() }.labelStyle(.iconOnly)
                    .accessibilityLabel(timer.isOver ? "Dismiss the timer" : "Skip the rest")
            }
            .font(.subheadline.weight(.semibold))
            .monospacedDigit()
            .buttonStyle(.plain)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .sheet(isPresented: $isOpen) { TimerView() }
        }
    }
}

/// Above the tab bar: the running timer with its controls, else the way back to an open session.
private struct BottomBar: View {
    var body: some View { if RestClock.shared.timer != nil { RestBar() } else { LiveBar() } }
}

/// Puts that bar in the tab bar's own glass where the system can hide it when there is none (iOS 26.1), else above the content.
struct RestAccessory: ViewModifier {
    @Environment(AppModel.self) private var model
    func body(content: Content) -> some View {
        if #available(iOS 26.1, *) {
            content.tabViewBottomAccessory(isEnabled: (RestClock.shared.timer != nil && !model.isOnSession) || model.isAwayFromSession) { BottomBar() }
        } else {
            content
        }
    }
}

struct RestInset: ViewModifier {
    @Environment(AppModel.self) private var model
    func body(content: Content) -> some View {
        let content = content.overlay(alignment: .bottom) { MovedNote().animation(.default, value: model.moved) }
        if #available(iOS 26.1, *) {
            content
        } else {
            content.safeAreaInset(edge: .bottom) { if (RestClock.shared.timer != nil && !model.isOnSession) || model.isAwayFromSession { BottomBar().background(.bar) } }
        }
    }
}

/// The time left, for the keyboard's bar.
struct RestCount: View {
    var body: some View {
        if let timer = RestClock.shared.timer {
            if timer.isOver { Text(timer.doneText).fontWeight(.semibold) } else { RestTime(timer: timer).frame(width: 52) }
        }
    }
}

/// A timer for anything, and the default rest.
struct TimerView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var minutes = 2
    @State private var seconds = 0
    private var clock: RestClock { .shared }

    var body: some View {
        NavigationStack {
            Form {
                if let timer = clock.timer {
                    Section(timer.label) {
                        Group {
                            if timer.isOver { Text(timer.doneText) } else { RestTime(timer: timer) }
                        }
                        .font(.system(size: 56, weight: .semibold)).frame(maxWidth: .infinity)
                        HStack {
                            if !timer.isOver { Button("−15") { clock.add(-15) }.accessibilityLabel("15 seconds less") }
                            Button("+15") { clock.add(15) }.accessibilityLabel("15 seconds more")
                            if !timer.isOver { Button(timer.isPaused ? "Resume" : "Pause") { clock.togglePause() } }
                            Button(timer.isOver ? "Dismiss" : "Skip") { clock.stop() }
                        }
                        .buttonStyle(.bordered)
                        .frame(maxWidth: .infinity)
                    }
                }
                if !clock.canAlert {
                    Section {
                        Text("Notifications are off, so Klift can't alert you when the iPhone is locked.")
                        if let url = URL(string: UIApplication.openNotificationSettingsURLString) { Link("Open notification settings", destination: url) }
                    }
                }
                Section("New timer") {
                    LazyVGrid(columns: Array(repeating: GridItem(), count: 3)) {
                        ForEach([30, 60, 90, 120, 180, 300], id: \.self) { time in
                            Button { start(time) } label: { Text(clockText(Double(time))).frame(maxWidth: .infinity) }.buttonStyle(.bordered)
                        }
                    }
                    HStack(spacing: 0) {
                        wheel(String(localized: "Minutes"), $minutes, 0..<100, "min")
                        wheel(String(localized: "Seconds"), $seconds, 0..<60, "s")
                    }
                    .frame(height: 120)
                    Button("Start", systemImage: "play.fill") { start(minutes * 60 + seconds) }.disabled(minutes * 60 + seconds == 0)
                }
                if let settings = model.log?.settings {
                    Section {
                        Picker("Default rest", selection: Binding { settings.restS } set: { rest in Task { await model.setDefaultRest(rest) } }) {
                            RestChoices(current: settings.restS)
                        }
                        .disabled(model.isBusy)
                        if let problem = model.problem { Problem(problem) }
                    } footer: {
                        Note {
                            Text("Starts when you tick a set, unless the exercise has its own rest. Warm-up sets rest 1:00.")
                        }
                    }
                }
            }
            .navigationTitle("Timer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.large])
    }

    private func wheel(_ name: String, _ value: Binding<Int>, _ range: Range<Int>, _ unit: String) -> some View {
        Picker(name, selection: value) { ForEach(range, id: \.self) { Text("\($0) \(unit)") } }.pickerStyle(.wheel)
    }

    private func start(_ time: Int) {
        clock.start(time, String(localized: "Timer"), doneText: String(localized: "Time's up"))
        dismiss()
    }
}

/// Off, the usual times, and the current one if it is something else.
struct RestChoices: View {
    let current: Int?

    var body: some View {
        Text("Off").tag(0)
        ForEach(Set(Settings.restSteps + [current ?? 0]).subtracting([0]).sorted(), id: \.self) { Text(clockText(Double($0))).tag($0) }
    }
}

/// Lets the alert sound while the app is open. The app shows the end of a rest itself, so no banner; a race gets one (klift ADR 0054).
final class AlertDelegate: NSObject, UNUserNotificationCenterDelegate {
    static let shared = AlertDelegate()

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        notification.request.identifier.hasPrefix(RaceAlerts.prefix) ? [.banner, .list, .sound] : [.sound]
    }

    /// A tap on a race opens it, once the log is there.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let id = response.notification.request.identifier
        guard id.hasPrefix(RaceAlerts.prefix), response.actionIdentifier == UNNotificationDefaultActionIdentifier else { return }
        await MainActor.run { RaceAlerts.shared.opened = String(id.dropFirst(RaceAlerts.prefix.count)) }
    }
}
