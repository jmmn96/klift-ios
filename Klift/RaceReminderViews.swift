import BackgroundTasks
import KliftKit
import SwiftUI
import UserNotifications

/// The notifications a week before entries close (klift ADR 0054). They wait on this phone, so they come without a connection too.
@Observable
final class RaceAlerts {
    static let shared = RaceAlerts()
    /// Before the id of the race, so that the alert of the rest timer is left alone.
    nonisolated static let prefix = "race-entry "
    /// Also in Config/Info.plist.
    nonisolated static let check = "races"

    private(set) var canAlert = true
    /// The race of a notification that was tapped.
    var opened: String?
    @ObservationIgnored private var syncing: Task<Void, Never>?

    /// These and no others wait. One change after the other: a late answer to an older one must not bring its alert back.
    func sync(_ alerts: [RaceAlert], mayAsk: Bool = false) {
        syncing = Task { [before = syncing] in
            await before?.value
            await set(alerts, mayAsk: mayAsk)
        }
    }

    func settle() async { await syncing?.value }

    private func set(_ alerts: [RaceAlert], mayAsk: Bool) async {
        let center = UNUserNotificationCenter.current(), ids = Set(alerts.map { Self.prefix + $0.id })
        let waiting = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(Self.prefix) }
        center.removePendingNotificationRequests(withIdentifiers: waiting.filter { !ids.contains($0) })
        var status = await center.notificationSettings().authorizationStatus
        if status == .notDetermined, mayAsk {
            _ = try? await center.requestAuthorization(options: [.alert, .sound])
            status = await center.notificationSettings().authorizationStatus
        }
        canAlert = status != .denied
        for alert in alerts { // the same identifier: it replaces the one that waits
            let content = UNMutableNotificationContent()
            (content.title, content.body, content.sound) = (alert.title, alert.body, .default)
            try? await center.add(UNNotificationRequest(identifier: Self.prefix + alert.id, content: content, trigger: UNCalendarNotificationTrigger(dateMatching: alert.at, repeats: false)))
        }
    }

    /// At sign-out: also the ones that are on the lock screen already.
    func clear() {
        opened = nil
        sync([])
        syncing = Task { [before = syncing] in
            await before?.value
            let center = UNUserNotificationCenter.current()
            let shown = await center.deliveredNotifications().map(\.request.identifier).filter { $0.hasPrefix(Self.prefix) }
            center.removeDeliveredNotifications(withIdentifiers: shown)
        }
    }

    /// Asks iOS to wake the app some time later, to look if a race is full by now. iOS decides when, or never.
    static func askForCheck() {
        let request = BGAppRefreshTaskRequest(identifier: check)
        request.earliestBeginDate = .now.addingTimeInterval(12 * 3600)
        try? BGTaskScheduler.shared.submit(request)
    }
}

/// On Today: the races you follow whose entries close within a week. A tap opens the race. The soonest is above the card, or nobody sees it on an
/// iPhone SE; the others are below, or Start would be under the tab bar.
struct RaceBanners: View {
    @Environment(AppModel.self) private var model
    let isSoonest: Bool

    var body: some View {
        let all = model.raceReminders.due(now: model.now), due = Array(isSoonest ? all.prefix(1) : all.dropFirst())
        if !due.isEmpty { Section { ForEach(due) { RaceBanner(race: $0.race) } } }
    }
}

private struct RaceBanner: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var textSize
    let race: CityRace

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Button { model.show(race) } label: {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Image(systemName: "flag.checkered").accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(race.closing(now: model.now, isShort: true)).font(.headline)
                        Text("\(shortDay(race.heldOn)) · \(race.name)").font(.subheadline).foregroundStyle(Color.quiet)
                    }
                    .lineLimit(textSize.isAccessibilitySize ? nil : 1).minimumScaleFactor(0.8) // two lines, or Start goes under the tab bar on an iPhone SE
                    .multilineTextAlignment(.leading)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
                .accessibilityElement(children: .combine)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Shows the race")
            Button("Close", systemImage: "xmark") { withAnimation { model.forget(race) } }
                .labelStyle(.iconOnly).buttonStyle(.borderless).imageScale(.small)
                .frame(minWidth: 44, minHeight: 44)
                .padding(.vertical, -8).padding(.trailing, -12) // the tappable part is larger than the cross
                .accessibilityLabel("Close the reminder for \(race.name)")
        }
        .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
    }
}

/// With a race: turns its reminder on or off, and says when it comes.
struct RaceReminderButton: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    let race: CityRace

    var body: some View {
        if let reminder = model.raceReminders.first(where: { $0.id == race.id }) {
            VStack(alignment: .leading, spacing: 4) {
                Label(note(reminder), systemImage: "bell.fill").font(.subheadline.weight(.semibold))
                if !RaceAlerts.shared.canAlert { Text("Notifications are off for Klift, so only the banner on Today will tell you.").font(.subheadline).foregroundStyle(Color.quiet) }
            }
            if !RaceAlerts.shared.canAlert {
                Button("Turn on notifications", systemImage: "gear") { if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) } }
            }
            Button("Don't remind me", systemImage: "bell.slash") { model.forget(race) }
        } else if race.canRemind(now: model.now) {
            Button("Remind me before entries close", systemImage: "bell") { model.remind(of: race) }
        }
    }

    private func note(_ reminder: RaceReminder) -> String {
        guard race.canRemind(now: model.now), let first = reminder.firstDay else { return String(localized: "Klift reminds you if places come back") }
        return first > calendarDay(model.now) ? String(localized: "Klift reminds you on \(dayText(first))") : String(localized: "On Today until entries close")
    }
}

extension CityRace {
    /// "Entries close on Mon 25 Jan". Usually is the organiser's word too: a rule for all their races.
    /// Short: "Entries close Mon 25 Jan", for a day in the next week.
    func closing(now: Date, isShort: Bool = false) -> String {
        guard case .closes(let day, let usually) = entry(now: now) else { return String(localized: "Entries closed") }
        if day == calendarDay(now) { return usually ? String(localized: "Entries usually close today") : String(localized: "Last day to enter") }
        if day == calendarDay(now, addingDays: 1) { return usually ? String(localized: "Entries usually close tomorrow") : String(localized: "Entries close tomorrow") }
        if isShort {
            return usually ? String(localized: "Entries usually close \(weekday(day)) \(shortDay(day))") : String(localized: "Entries close \(weekday(day)) \(shortDay(day))")
        }
        return usually ? String(localized: "Entries usually close on \(dayText(day))") : String(localized: "Entries close on \(dayText(day))")
    }

    private func weekday(_ day: String) -> String { calendarDate(day)?.formatted(.dateTime.weekday(.abbreviated)) ?? "" }

    func entryText(now: Date) -> String {
        switch entry(now: now) {
        case .full: String(localized: "Full. Some races still have charity places or a waiting list")
        case .closed(let day): String(localized: "Entries closed on \(dayText(day))")
        case .closes: closing(now: now)
        case .later: String(localized: "Entries aren't open now")
        case .open: String(localized: "Entries are open. The organiser doesn't say until when")
        case .unknown: String(localized: "The organiser doesn't say when entries close")
        }
    }
}
