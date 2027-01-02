import AppIntents
import KliftKit
import SwiftUI
import WidgetKit

/// What the widgets show on a day. Nil: signed out, or the app wasn't opened for a week.
nonisolated struct GlanceEntry: TimelineEntry {
    let date: Date
    let glance: Glance?
    /// Only for `PlanWidget`.
    var show = PlanPart.week
    var today: String { calendarDay(date) }
}

/// Reads what the app left for it, and moves on at every midnight. The app asks for a new timeline when something changes (klift ADR 0067).
private nonisolated func snapshotEntry(isPreview: Bool, show: PlanPart = .week) -> GlanceEntry {
    GlanceEntry(date: .now, glance: (try? GlanceStore()?.load()) ?? (isPreview ? .example(.now) : nil), show: show)
}

private nonisolated func glanceTimeline(show: PlanPart = .week) -> Timeline<GlanceEntry> {
    do {
        let glance = try GlanceStore()?.load(), midnight = Calendar.current.startOfDay(for: .now)
        let days = glance == nil ? [] : (1...7).compactMap { Calendar.current.date(byAdding: .day, value: $0, to: midnight) }
        return Timeline(entries: ([.now] + days).map { GlanceEntry(date: $0, glance: glance, show: show) }, policy: .never)
    } catch {
        // Not unlocked since the iPhone started: it can't be read yet
        return Timeline(entries: [GlanceEntry(date: .now, glance: nil, show: show)], policy: .after(.now + 15 * 60))
    }
}

nonisolated struct GlanceProvider: TimelineProvider {
    func placeholder(in context: Context) -> GlanceEntry { GlanceEntry(date: .now, glance: .example(.now)) }
    func getSnapshot(in context: Context, completion: @escaping (GlanceEntry) -> Void) { completion(snapshotEntry(isPreview: context.isPreview)) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<GlanceEntry>) -> Void) { completion(glanceTimeline()) }
}

// MARK: The plan

/// What the plan widget shows: you choose it with Edit Widget.
nonisolated enum PlanPart { case week, tomorrow }

struct PlanChoice: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Your plan"
    /// A switch, not a list of two: on iOS 26.5 the widget never got the choice from an `AppEnum`, and went on showing the week.
    @Parameter(title: "Only tomorrow", default: false) var onlyTomorrow: Bool
    nonisolated var show: PlanPart { onlyTomorrow ? .tomorrow : .week }
}

nonisolated struct PlanProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> GlanceEntry { GlanceEntry(date: .now, glance: .example(.now)) }
    func snapshot(for choice: PlanChoice, in context: Context) async -> GlanceEntry { snapshotEntry(isPreview: context.isPreview, show: choice.show) }
    func timeline(for choice: PlanChoice, in context: Context) async -> Timeline<GlanceEntry> { glanceTimeline(show: choice.show) }
}

struct PlanWidget: Widget {
    var body: some WidgetConfiguration {
        // "today" is what it was called when it showed today: with the same kind, one that is on a Home Screen already changes in place
        AppIntentConfiguration(kind: "today", intent: PlanChoice.self, provider: PlanProvider()) { PlanGlance(entry: $0) }
            .configurationDisplayName("Your plan").description("The next seven days, or only tomorrow. Hold the widget to choose.")
            .supportedFamilies([.systemMedium, .accessoryRectangular])
    }
}

private struct PlanGlance: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var mode
    let entry: GlanceEntry

    var body: some View {
        Group { if family == .accessoryRectangular { lockScreen } else { wide } }
            .containerBackground(Color.rubber, for: .widget)
            .widgetURL(URL(string: entry.show == .week ? "klift-widget://week" : "klift-widget://tomorrow"))
    }

    private var isFlat: Bool { mode != .fullColor }
    private var quiet: Color { isFlat ? .white.opacity(0.7) : .quietOnDark }

    /// Nil, as the two below: signed out, or not opened for a week.
    private var ahead: [Glance.Day]? { entry.glance?.ahead(on: entry.today) }
    private var tomorrow: Glance.Day? { entry.glance?.tomorrow(after: entry.today) }
    private var openKlift: Glance.Day { Glance.Day(day: entry.today, title: String(localized: "Open Klift"), detail: String(localized: "to see what is next"), figure: .floor) }
    private var nothingAhead: Glance.Day { Glance.Day(day: entry.today, title: String(localized: "Nothing planned"), detail: String(localized: "for the next seven days")) }

    private func weekday(_ day: Glance.Day) -> String {
        day.day == entry.today ? String(localized: "Today") : calendarDate(day.day)?.formatted(.dateTime.weekday(.abbreviated)) ?? ""
    }

    @ViewBuilder private var wide: some View {
        Group {
            switch entry.show {
            case .week:
                if let ahead, !ahead.isEmpty { list(ahead) } else { big(ahead == nil ? openKlift : nothingAhead) }
            case .tomorrow:
                if let tomorrow, tomorrow.lines.count > 1 { overview(tomorrow) }
                else if let tomorrow { big(withAlso(tomorrow), over: String(localized: "Tomorrow")) } else { big(openKlift) }
            }
        }
        .foregroundStyle(.white)
        .dynamicTypeSize(.large) // the room is the same for every text size
        .accessibilityElement(children: .combine)
    }

    /// What else is planned that day goes after the detail.
    private func withAlso(_ day: Glance.Day) -> Glance.Day {
        var day = day
        day.detail = ([day.detail] + day.also).joined(separator: " + ").trimmingCharacters(in: .whitespaces) // "Deadlift, 3 sets + Easy run", or "+ Easy run"
        return day
    }

    /// A line for each day with something in it.
    private func list(_ days: [Glance.Day]) -> some View {
        GeometryReader { space in
            // Seven lines have to fit on the smallest iPhone too
            let size = days.count > 4 ? min(14, (space.size.height / 8.4).rounded()) : 17
            VStack(spacing: 0) {
                ForEach(days, id: \.day) { day in
                    let isToday = day.day == entry.today
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(weekday(day)).foregroundStyle(isToday ? .white : quiet).lineLimit(1).minimumScaleFactor(0.8).frame(width: size * 2.7, alignment: .leading)
                        Text(([day.title] + day.also).joined(separator: " + ")).lineLimit(1).minimumScaleFactor(0.75).widgetAccentable()
                        Spacer(minLength: 0)
                        if !day.number.isEmpty, day.also.isEmpty {
                            Text(verbatim: "\(day.number) \(day.unit)").monospacedDigit().foregroundStyle(isToday ? .white : quiet).lineLimit(1).fixedSize().layoutPriority(1)
                        }
                    }
                    .font(.system(size: size, weight: isToday ? .bold : .medium).width(.condensed))
                    .frame(maxHeight: .infinity)
                }
            }
        }
    }

    /// A saved routine: a line for each exercise. With more than five, four and how many more there are.
    private func overview(_ day: Glance.Day) -> some View {
        let shown = Array(day.lines.prefix(day.lines.count > 5 ? 4 : 5)), more = day.lines.count - shown.count
        let rows = shown.count + (more > 0 ? 1 : 0)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(([day.title] + day.also).joined(separator: " + ")).font(.system(size: 20, weight: .semibold).width(.condensed)).lineLimit(1).minimumScaleFactor(0.7).widgetAccentable().fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Text("Tomorrow").font(.system(size: 13)).foregroundStyle(quiet).fixedSize()
            }
            Spacer(minLength: 2).frame(maxHeight: 10)
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 8, verticalSpacing: rows < 4 ? 6 : rows == 4 ? 2 : 0) {
                ForEach(Array(shown.enumerated()), id: \.offset) { _, line in
                    GridRow {
                        Text(line.name).lineLimit(1).minimumScaleFactor(0.75).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                        Text(line.sets == 0 ? "" : counted(line.sets, .set)).foregroundStyle(quiet).monospacedDigit().fixedSize().gridColumnAlignment(.trailing)
                        Text(line.top).monospacedDigit().fixedSize().gridColumnAlignment(.trailing)
                    }
                }
                if more > 0 { Text("\(more) more").foregroundStyle(quiet).gridCellColumns(3) }
            }
            .font(.system(size: rows < 5 ? 15 : 14, weight: .medium).width(.condensed))
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    /// One day, large.
    private func big(_ day: Glance.Day, over: String = "") -> some View {
        GeometryReader { space in
            let height = space.size.height
            HStack(alignment: .bottom, spacing: 12) {
                VStack(alignment: .leading, spacing: 0) {
                    if !over.isEmpty { Text(over).font(.system(size: 13)).foregroundStyle(quiet) }
                    Text(day.title).font(.system(size: 22, weight: .semibold).width(.condensed)).lineLimit(day.number.isEmpty ? 2 : 1).minimumScaleFactor(0.6).widgetAccentable()
                    Spacer(minLength: 2)
                    // With a second plan the unit goes next to the number, so that the detail has two lines
                    let isBeside = !day.also.isEmpty && !day.number.isEmpty
                    let numberAndUnit = isBeside ? AnyLayout(HStackLayout(alignment: .lastTextBaseline, spacing: 6)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                    numberAndUnit {
                        if !day.number.isEmpty { BigNumber(day.number, size: height * (over.isEmpty ? 0.55 : height < 120 ? 0.36 : 0.42)) }
                        if !day.unit.isEmpty { Text(day.unit).font(.system(size: 17, weight: .semibold).width(.condensed)) }
                    }
                    if !day.detail.isEmpty { Text(day.detail).font(.system(size: 13)).foregroundStyle(quiet).lineLimit(day.number.isEmpty || isBeside ? 2 : 1).minimumScaleFactor(0.8) }
                }
                Spacer(minLength: 0)
                if let figure = day.figure {
                    Lifter(pose: LifterPose(figure), suit: entry.glance?.colour.color ?? .steel, isFlat: isFlat).frame(maxWidth: space.size.width * 0.4, maxHeight: height * (figure == .floor ? 0.88 : 1), alignment: .bottomTrailing)
                } else if !day.parts.isEmpty { RunParts(parts: day.parts, height: height * 0.5, isFlat: isFlat).frame(width: space.size.width * 0.4) }
                else if let glance = entry.glance, let plates = glance.plates(on: entry.today) { // nothing to lift: the week
                    WeekBar(plates: plates, today: entry.today, yours: glance.colour, isDark: true, height: height * 0.5, plateWidth: 14, isFlat: isFlat).frame(width: space.size.width * 0.46).accessibilityHidden(true)
                }
            }
        }
    }

    /// The Lock Screen: the next three days of the plan, or tomorrow and the week under it.
    private var lockScreen: some View {
        VStack(alignment: .leading, spacing: 2) {
            switch entry.show {
            case .week:
                if let ahead, !ahead.isEmpty { lines(Array(ahead.prefix(3))) } else { lockDay(ahead == nil ? openKlift : nothingAhead) }
            case .tomorrow:
                if let tomorrow { lockDay(tomorrow, before: String(localized: "Tomorrow: ")) } else { lockDay(openKlift) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .privacySensitive()
        .accessibilityElement(children: .combine)
    }

    private func lines(_ days: [Glance.Day]) -> some View {
        ForEach(days, id: \.day) { day in
            // The number, in smaller letters if need be. A name that is still too long takes its place: "Upper…" says nothing
            let number = day.also.isEmpty && !day.number.isEmpty ? "\(day.number) \(day.unit)" : ""
            ViewThatFits(in: .horizontal) {
                if !number.isEmpty { line(day, number: number, size: 14); line(day, number: number, size: 12) }
                line(day, size: 14)
            }
        }
    }

    private func line(_ day: Glance.Day, number: String = "", size: CGFloat) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(weekday(day)).lineLimit(1).minimumScaleFactor(0.8).frame(width: 34, alignment: .leading)
            Text(([day.title] + day.also).joined(separator: " + ")).lineLimit(1).minimumScaleFactor(0.8).widgetAccentable()
            Spacer(minLength: 0)
            if !number.isEmpty { Text(number).monospacedDigit().lineLimit(1).fixedSize() }
        }
        .font(.system(size: size, weight: day.day == entry.today ? .bold : .medium).width(.condensed))
    }

    @ViewBuilder private func lockDay(_ day: Glance.Day, before: String = "") -> some View {
        // A free day tomorrow: what comes next needs two lines, more than the week does
        let isFree = !before.isEmpty && day.number.isEmpty && !day.isPlan
        // A routine tomorrow: its exercises by name, on two lines
        let isRoutine = !before.isEmpty && day.lines.count > 1
        Text(before + day.title).font(.headline).lineLimit(1).minimumScaleFactor(0.6).widgetAccentable()
        let number = [day.number, day.unit].filter { !$0.isEmpty }.joined(separator: " ")
        let first = isRoutine ? day.lines.map(\.name).listed : number.isEmpty ? day.detail : number
        let line = ([first] + day.also).filter { !$0.isEmpty }.joined(separator: " + ")
        Text(line).font(.system(.body, weight: .semibold).width(.condensed)).lineLimit(isFree || isRoutine ? 2 : 1).minimumScaleFactor(0.8)
        if !isFree, !isRoutine, let glance = entry.glance, let plates = glance.plates(on: entry.today) {
            WeekBar(plates: plates, today: entry.today, yours: glance.colour, isDark: true, height: 18, plateWidth: 9, isFlat: true, hasLetters: false).accessibilityHidden(true)
        }
    }
}

// MARK: The week

struct WeekWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "week", provider: GlanceProvider()) { WeekGlance(entry: $0) }
            .configurationDisplayName("This week").description("Your week as a loaded bar: a plate for every day you train.")
            .supportedFamilies([.systemSmall])
    }
}

private struct WeekGlance: View {
    @Environment(\.widgetRenderingMode) private var mode
    let entry: GlanceEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let glance = entry.glance, let plates = glance.plates(on: entry.today) {
                let done = plates.count { $0.state == .done }, all = plates.count { $0.state != .rest }
                Text(all > done ? String(localized: "\(done) of \(all) days") : done == 0 ? String(localized: "Nothing yet") : counted(done, .day)).font(.system(size: 26, weight: .semibold).width(.condensed)).lineLimit(1).minimumScaleFactor(0.7).widgetAccentable()
                Text(all > done || done == 0 ? "this week" : "trained this week").font(.system(size: 13)).foregroundStyle(mode == .fullColor ? Color.quietOnDark : .white.opacity(0.7))
                Spacer(minLength: 6)
                WeekBar(plates: plates, today: entry.today, yours: glance.colour, isDark: true, height: 58, plateWidth: 15, isFlat: mode != .fullColor).accessibilityHidden(true)
            } else {
                Text("Open Klift").font(.system(size: 26, weight: .semibold).width(.condensed))
                Text("to see your week").font(.system(size: 13)).foregroundStyle(Color.quietOnDark)
                Spacer(minLength: 0)
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .dynamicTypeSize(.large)
        .containerBackground(Color.rubber, for: .widget)
        .widgetURL(URL(string: "klift-widget://week"))
        .accessibilityElement(children: .combine)
    }
}

// MARK: The race

struct RaceWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "race", provider: GlanceProvider()) { RaceGlance(entry: $0) }
            .configurationDisplayName("Race").description("How many days there are until your next race.")
            .supportedFamilies([.systemSmall])
    }
}

private struct RaceGlance: View {
    @Environment(\.widgetRenderingMode) private var mode
    let entry: GlanceEntry

    var body: some View {
        let race = entry.glance?.race, left = race?.daysLeft(on: entry.today), colour = entry.glance?.colour ?? .steel
        GeometryReader { space in
            let height = space.size.height
            VStack(alignment: .leading, spacing: 0) {
                if let race, let left {
                    BigNumber(left == 0 ? String(localized: "Today") : String(left), size: height * (left == 0 ? 0.46 : 0.62)).widgetAccentable()
                    Spacer(minLength: 4)
                    if left > 0 { Text(left > 1 ? "days to" : "day to") }
                    Text(race.name).lineLimit(2).minimumScaleFactor(0.7).fixedSize(horizontal: false, vertical: true)
                } else {
                    Text("No race yet").font(.system(size: 26, weight: .semibold).width(.condensed)).widgetAccentable()
                    Spacer(minLength: 6)
                    Text("Add one to your schedule in Klift").font(.system(size: 15, weight: .medium))
                }
            }
            .font(.system(size: height * 0.145, weight: .semibold).width(.condensed))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .foregroundStyle(mode == .fullColor ? colour.ink : .white)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .dynamicTypeSize(.large)
        .containerBackground(colour.color, for: .widget)
        .widgetURL(URL(string: "klift-widget://race"))
        .accessibilityElement(children: .combine)
    }
}
