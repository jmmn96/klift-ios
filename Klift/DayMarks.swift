import KliftKit
import SwiftUI

extension TrainingWeek.Day {
    /// "Monday 21 December, today, done: Snatch + squat"
    var spoken: String {
        let name = (calendarDate(day) ?? .now).formatted(.dateTime.weekday(.wide).day().month(.wide))
        let done = sessions.map(\.name) + runs.map(\.name) + activities.map(\.name), plans = day >= calendarDay(.now) ? planned.map(\.body.name) : []
        return [name, day == calendarDay(.now) ? String(localized: "today") : nil, done.isEmpty ? nil : String(localized: "done: \(done.joined(separator: ", "))"), plans.isEmpty ? nil : String(localized: "planned: \(plans.joined(separator: ", "))")]
            .compactMap(\.self).joined(separator: ", ")
    }
}

/// A day of the month in the Calendar, on the dark top.
struct DayDot: View {
    @ScaledMetric(relativeTo: .callout) private var size = 38.0
    let day: TrainingWeek.Day
    let yours: YourColour
    /// The letter of the weekday above it. A month has them once, at the top.
    var showsWeekday = true

    var body: some View {
        let date = calendarDate(day.day) ?? .now, isToday = day.day == calendarDay(.now)
        let isPlanned = !day.isTrained && !day.planned.isEmpty && day.day >= calendarDay(.now)
        VStack(spacing: showsWeekday ? 5 : 3) {
            if showsWeekday { WeekdayLetter(date: date, isToday: isToday) }
            Text(date.formatted(.dateTime.day()))
                .font(.callout.weight(day.isTrained || isToday ? .semibold : .regular)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                .foregroundStyle(day.isTrained ? AnyShapeStyle(yours.ink) : isToday || isPlanned ? AnyShapeStyle(.primary) : AnyShapeStyle(Color.quiet))
                .frame(width: min(size, 44), height: min(size, 44)) // seven of them fit the narrowest iPhone
                .background { if day.isTrained { Circle().fill(yours.color) } else if isToday { Circle().fill(Color.kliftRed.opacity(0.16)) } }
                .overlay { if isPlanned, !isToday { Circle().strokeBorder(Color.quiet, lineWidth: 1.5) } }
                .overlay { if isToday { Circle().strokeBorder(Color.kliftRed, lineWidth: 3).padding(day.isTrained ? -5 : 0) } }
            HStack(spacing: 1) { ForEach(symbols, id: \.self) { Image(systemName: $0) } }
                .font(.system(size: 11)).foregroundStyle(Color.quiet).frame(height: 13)
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge) // seven in a row: larger circles would touch
    }

    /// What was done, or what is planned.
    private var symbols: [String] {
        if day.isTrained {
            let main = [day.sets > 0 || day.wods == 0 && !day.sessions.isEmpty ? "dumbbell.fill" : nil, day.wods > 0 ? "stopwatch.fill" : nil, day.runs.isEmpty ? nil : "figure.run"].compactMap(\.self)
            return Array((main + day.activities.map(\.kind.symbol)).uniqued().prefix(3)) // more don't fit under a day
        }
        // Only stretched: its symbol, without the filled circle
        let planned = day.day < calendarDay(.now) ? [] : day.planned.map(\.body.symbol)
        return Array((day.activities.map(\.kind.symbol) + planned).uniqued().prefix(3))
    }
}

/// Above a day, or above a column of the month. Today's is bold.
struct WeekdayLetter: View {
    let date: Date
    let isToday: Bool
    var body: some View { Text(date.formatted(.dateTime.weekday(.narrow))).font(.footnote.weight(isToday ? .bold : .regular)).foregroundStyle(isToday ? AnyShapeStyle(.primary) : AnyShapeStyle(Color.quiet)) }
}

/// What kind of training a row is: filled when it is done, outlined when it is planned.
struct KindIcon: View {
    let symbol: String
    let isDone: Bool

    var body: some View {
        Image(systemName: symbol).font(.system(size: 15, weight: .medium))
            .foregroundStyle(isDone ? Color.onAccent : .primary)
            .frame(width: 36, height: 36)
            .background { if isDone { Circle().fill(Color.accentColor) } }
            .overlay { if !isDone { Circle().strokeBorder(Color.quiet, lineWidth: 1.5) } }
            .accessibilityHidden(true)
    }
}
