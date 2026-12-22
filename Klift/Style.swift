import KliftKit
import SwiftUI

extension Color {
    static let rubber = Color(red: 0.082, green: 0.09, blue: 0.106) // the platform, #15171b
    static let kliftRed = Color(red: 0.843, green: 0.149, blue: 0.118) // #d7261e

    /// Competition colours, as on the web.
    static func plate(_ kg: Double) -> Color {
        switch kg {
        case 25, 2.5: .kliftRed
        case 20, 2: Color(red: 0.141, green: 0.325, blue: 0.788)
        case 15, 1.5: Color(red: 0.949, green: 0.761, blue: 0)
        case 10, 1: Color(red: 0.118, green: 0.604, blue: 0.29)
        case 1.25: Color(red: 0.784, green: 0.8, blue: 0.824)
        default: Color(white: 0.957)
        }
    }
}

extension View {
    /// The one main action of a screen: glass from iOS 26, filled before.
    @ViewBuilder func mainAction() -> some View {
        if #available(iOS 26, *) { buttonStyle(.glassProminent).controlSize(.large) } else { buttonStyle(.borderedProminent).controlSize(.large) }
    }
}

/// "Today", "Yesterday", "Sat 19 Dec", with the year when it is another one.
func dayText(_ day: String) -> String {
    guard let date = calendarDate(day) else { return day }
    if day == calendarDay(.now) { return "Today" }
    if day == calendarDay(.now, addingDays: -1) { return "Yesterday" }
    let style = Date.FormatStyle.dateTime.weekday(.abbreviated).day().month(.abbreviated)
    return date.formatted(day.prefix(4) == calendarDay(.now).prefix(4) ? style : style.year())
}

func shortDay(_ day: String) -> String { calendarDate(day)?.formatted(.dateTime.day().month(.abbreviated)) ?? day }

func duration(_ minutes: Int) -> String {
    minutes < 60 ? "\(minutes) min" : "\(minutes / 60) h" + (minutes % 60 > 0 ? " \(minutes % 60) min" : "")
}

func counted(_ count: Int, _ word: String) -> String { "\(count) \(word)\(count == 1 ? "" : "s")" }

extension TrainingSession {
    /// "Sat 19 Dec · 17:30–18:44 · 1 h 14 min"
    var when: String {
        func time(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }
        var parts = [dayText(performedOn)]
        if let startedAt, let endedAt, let minutes { parts += ["\(time(startedAt))–\(time(endedAt))", duration(minutes)] }
        else if let startedAt { parts.append("Started \(time(startedAt))") }
        return parts.joined(separator: " · ")
    }
}

/// A title with a line of detail under it, and a value on the right.
struct InfoRow: View {
    let title: String
    var detail = ""
    var value = ""

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if !detail.isEmpty { Text(detail).font(.subheadline).foregroundStyle(.secondary) }
            }
            Spacer(minLength: 0)
            if !value.isEmpty { Text(value).fontWeight(.medium).monospacedDigit() }
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

/// Three numbers side by side.
struct Figures: View {
    let items: [(String, String)]

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ForEach(items, id: \.0) { name, value in
                VStack(alignment: .leading, spacing: 4) {
                    Text(name).font(.footnote).foregroundStyle(.secondary)
                    Text(value).font(.title3.weight(.semibold)).monospacedDigit().minimumScaleFactor(0.7).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
            }
        }
    }
}
