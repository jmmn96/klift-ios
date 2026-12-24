import KliftKit
import SwiftUI

/// Monday to Sunday in one line: filled is trained, outlined is planned, the red ring is today (klift ADR 0037). A day opens in the Calendar, the
/// line under them opens the week.
struct WeekStrip: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var textSize
    let log: Log

    var body: some View {
        let week = TrainingWeek(log, now: .now), last = TrainingWeek(log, week: -1, now: .now)
        VStack(spacing: 2) {
            HStack(alignment: .top, spacing: 0) {
                ForEach(week.days) { day in
                    Button { model.show(day: day.day) } label: { DayDot(day: day).frame(maxWidth: .infinity).padding(.vertical, 4).contentShape(.rect) }
                        .accessibilityLabel(day.spoken)
                        .accessibilityHint("Opens the day in the Calendar")
                }
            }
            Button { model.todayPath.append(.week(0)) } label: {
                HStack {
                    let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout())
                    layout {
                        Text("\(counted(week.trainedDays, "day")) trained this week").fontWeight(.medium)
                        if !textSize.isAccessibilitySize { Spacer() }
                        Text("\(last.trainedDays) last week").foregroundStyle(Color.quiet)
                    }
                    if textSize.isAccessibilitySize { Spacer() }
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary).accessibilityHidden(true)
                }
                .font(.subheadline)
                .frame(minHeight: 44)
                .padding(.horizontal, 4)
                .contentShape(.rect)
            }
            .accessibilityLabel("\(counted(week.trainedDays, "day")) trained this week, \(last.trainedDays) last week")
        }
        .buttonStyle(.plain)
    }
}

extension TrainingWeek.Day {
    /// "Monday 21 December, today, done: Snatch + squat"
    var spoken: String {
        let name = (calendarDate(day) ?? .now).formatted(.dateTime.weekday(.wide).day().month(.wide))
        let done = sessions.map(\.name) + runs.map(\.kind.name) + activities.map(\.name), plans = day >= calendarDay(.now) ? planned.map(\.body.name) : []
        return [name, day == calendarDay(.now) ? "today" : nil, done.isEmpty ? nil : "done: " + done.joined(separator: ", "), plans.isEmpty ? nil : "planned: " + plans.joined(separator: ", ")]
            .compactMap(\.self).joined(separator: ", ")
    }
}

struct DayDot: View {
    @ScaledMetric(relativeTo: .callout) private var size = 38.0
    let day: TrainingWeek.Day
    /// The letter of the weekday above it. A month has them once, at the top.
    var showsWeekday = true

    var body: some View {
        let date = calendarDate(day.day) ?? .now, isToday = day.day == calendarDay(.now)
        let isPlanned = !day.isTrained && !day.planned.isEmpty && day.day >= calendarDay(.now)
        VStack(spacing: showsWeekday ? 5 : 3) {
            if showsWeekday { WeekdayLetter(date: date, isToday: isToday) }
            Text(date.formatted(.dateTime.day()))
                .font(.callout.weight(day.isTrained || isToday ? .semibold : .regular)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                .foregroundStyle(day.isTrained ? AnyShapeStyle(Color.onAccent) : isToday || isPlanned ? AnyShapeStyle(.primary) : AnyShapeStyle(Color.quiet))
                .frame(width: min(size, 44), height: min(size, 44)) // seven of them fit the narrowest iPhone
                .background { if day.isTrained { Circle().fill(Color.accentColor) } else if isToday { Circle().fill(Color.kliftRed.opacity(0.16)) } }
                .overlay { if isPlanned, !isToday { Circle().strokeBorder(.secondary, lineWidth: 1.5) } }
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
        return day.day < calendarDay(.now) ? [] : day.planned.map(\.body.symbol).uniqued()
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
