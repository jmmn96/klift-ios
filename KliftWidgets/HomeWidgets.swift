import KliftKit
import SwiftUI
import WidgetKit

/// What the widgets show on a day. Nil: signed out, or the app wasn't opened for a week.
nonisolated struct GlanceEntry: TimelineEntry {
    let date: Date
    let glance: Glance?
    var today: String { calendarDay(date) }
}

/// Reads what the app left for it, and moves on at every midnight. The app asks for a new timeline when something changes (klift ADR 0067).
nonisolated struct GlanceProvider: TimelineProvider {
    func placeholder(in context: Context) -> GlanceEntry { GlanceEntry(date: .now, glance: .example(.now)) }

    func getSnapshot(in context: Context, completion: @escaping (GlanceEntry) -> Void) {
        completion(GlanceEntry(date: .now, glance: (try? GlanceStore()?.load()) ?? (context.isPreview ? .example(.now) : nil)))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<GlanceEntry>) -> Void) {
        do {
            let glance = try GlanceStore()?.load(), midnight = Calendar.current.startOfDay(for: .now)
            let days = glance == nil ? [] : (1...7).compactMap { Calendar.current.date(byAdding: .day, value: $0, to: midnight) }
            completion(Timeline(entries: ([.now] + days).map { GlanceEntry(date: $0, glance: glance) }, policy: .never))
        } catch {
            // Not unlocked since the iPhone started: it can't be read yet
            completion(Timeline(entries: [GlanceEntry(date: .now, glance: nil)], policy: .after(.now + 15 * 60)))
        }
    }
}

// MARK: Today

struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "today", provider: GlanceProvider()) { TodayGlance(entry: $0) }
            .configurationDisplayName("Today").description("What to do today, with the weight you start with.")
            .supportedFamilies([.systemMedium, .accessoryRectangular])
    }
}

private struct TodayGlance: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var mode
    let entry: GlanceEntry

    var body: some View {
        let day = entry.glance?.day(entry.today) ?? Glance.Day(day: entry.today, title: "Open Klift", detail: "to see what is next", figure: .floor)
        Group { if family == .accessoryRectangular { lockScreen(day) } else { wide(day) } }
            .containerBackground(Color.rubber, for: .widget)
            .widgetURL(URL(string: "klift-widget://today"))
    }

    private var isFlat: Bool { mode != .fullColor }

    private func wide(_ day: Glance.Day) -> some View {
        GeometryReader { space in
            let height = space.size.height
            HStack(alignment: .bottom, spacing: 12) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(day.title).font(.system(size: 22, weight: .semibold).width(.condensed)).lineLimit(day.number.isEmpty ? 2 : 1).minimumScaleFactor(0.6).widgetAccentable()
                    Spacer(minLength: 2)
                    if !day.number.isEmpty { BigNumber(day.number, size: height * 0.55); Spacer(minLength: 4) }
                    if !day.unit.isEmpty { Text(day.unit).font(.system(size: 17, weight: .semibold).width(.condensed)) }
                    if !day.detail.isEmpty { Text(day.detail).font(.system(size: 13)).foregroundStyle(isFlat ? .white.opacity(0.7) : Color.quietOnDark).lineLimit(day.number.isEmpty ? 2 : 1).minimumScaleFactor(0.8) }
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
        .foregroundStyle(.white)
        .dynamicTypeSize(.large) // the room is the same for every text size
        .accessibilityElement(children: .combine)
    }

    /// The Lock Screen: today, and the week under it.
    private func lockScreen(_ day: Glance.Day) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(day.title).font(.headline).lineLimit(1).minimumScaleFactor(0.8).widgetAccentable()
            let line = [day.number, day.unit].filter { !$0.isEmpty }.joined(separator: " ")
            Text(line.isEmpty ? day.detail : line).font(.system(.body, weight: .semibold).width(.condensed)).lineLimit(1).minimumScaleFactor(0.8)
            if let glance = entry.glance, let plates = glance.plates(on: entry.today) {
                WeekBar(plates: plates, today: entry.today, yours: glance.colour, isDark: true, height: 18, plateWidth: 9, isFlat: true, hasLetters: false).accessibilityHidden(true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .privacySensitive()
        .accessibilityElement(children: .combine)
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
                Text(all > done ? "\(done) of \(all) days" : done == 0 ? "Nothing yet" : done == 1 ? "1 day" : "\(done) days").font(.system(size: 26, weight: .semibold).width(.condensed)).lineLimit(1).minimumScaleFactor(0.7).widgetAccentable()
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
                    BigNumber(left == 0 ? "Today" : String(left), size: height * (left == 0 ? 0.46 : 0.62)).widgetAccentable()
                    Spacer(minLength: 4)
                    if left > 0 { Text(left == 1 ? "day to" : "days to") }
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
