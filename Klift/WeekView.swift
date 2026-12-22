import KliftKit
import SwiftUI

/// The first card of Train: last week and this week in one look.
struct WeekCard: View {
    let log: Log

    var body: some View {
        let week = TrainingWeek(log, now: .now), last = TrainingWeek(log, week: -1, now: .now)
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(week.trainedDays)").font(.system(size: 52, weight: .semibold).width(.condensed)).monospacedDigit()
                Text(week.trainedDays == 1 ? "day trained this week" : "days trained this week").font(.headline)
                Spacer(minLength: 0)
                Text("\(last.trainedDays) last week").font(.subheadline).foregroundStyle(.secondary)
            }
            WeekCalendar(weeks: [last.days, week.days])
            GroupChips(week: week)
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }
}

/// A calendar of a few weeks, Monday to Sunday. Only days you trained get a mark: a circle, fuller with more work, and
/// under it what it was. Today has its own ring. Rest days stay quiet.
private struct WeekCalendar: View {
    let weeks: [[TrainingWeek.Day]]

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 0) {
                ForEach(weeks.last ?? []) { day in
                    Text((calendarDate(day.day) ?? .now).formatted(.dateTime.weekday(.narrow)))
                        .font(.caption2.weight(day.day == calendarDay(.now) ? .bold : .regular))
                        .foregroundStyle(day.day == calendarDay(.now) ? .primary : .secondary)
                        .frame(maxWidth: .infinity)
                }
            }
            ForEach(Array(weeks.enumerated()), id: \.offset) { _, days in
                HStack(spacing: 0) { ForEach(days) { DayMark(day: $0).frame(maxWidth: .infinity) } }
            }
        }
        .accessibilityHidden(true) // the numbers above and below say the same
    }
}

private struct DayMark: View {
    let day: TrainingWeek.Day
    var size = 36.0

    var body: some View {
        let isToday = day.day == calendarDay(.now), isAhead = day.day > calendarDay(.now)
        VStack(spacing: 3) {
            Text((calendarDate(day.day) ?? .now).formatted(.dateTime.day()))
                .font(.callout.weight(day.isTrained || isToday ? .semibold : .regular)).monospacedDigit()
                .foregroundStyle(day.level >= 2 ? AnyShapeStyle(.white) : day.isTrained || isToday ? AnyShapeStyle(.primary) : isAhead ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.secondary))
                .frame(width: size, height: size)
                .background { if day.isTrained { Circle().fill(Color.level(day.level)) } }
                .overlay { if isToday { Circle().strokeBorder(.primary, lineWidth: 2).padding(day.isTrained ? -3 : 0) } }
            HStack(spacing: 2) {
                if day.sets > 0 { Image(systemName: "dumbbell.fill") }
                if day.wods > 0 { Image(systemName: "stopwatch.fill") }
            }
            .font(.system(size: 9)).foregroundStyle(.secondary).frame(height: 11)
        }
    }
}

extension Color {
    /// The three steps of a trained day, from light to full red.
    static func level(_ level: Int) -> Color {
        switch level {
        case 1: Color(light: 0xf6c9c6, dark: 0x5c2623)
        case 2: Color(light: 0xd9493f, dark: 0xa52e27)
        default: Color(light: 0xb01c15, dark: 0xd7261e)
        }
    }
}

/// The six groups: hit ones filled, the others outlined.
private struct GroupChips: View {
    let week: TrainingWeek

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
            ForEach(MuscleGroup.allCases) { group in
                let hit = week.groups.first { $0.group == group }
                HStack(spacing: 4) {
                    Text(group.name).fontWeight(.medium)
                    Spacer(minLength: 0)
                    Text(hit.map { plain(($0.sets * 10).rounded() / 10) } ?? "–").monospacedDigit()
                }
                .font(.subheadline).lineLimit(1).minimumScaleFactor(0.7)
                .foregroundStyle(hit == nil ? Color.secondary : .white)
                .padding(.horizontal, 10).frame(minHeight: 34)
                .background(hit == nil ? AnyShapeStyle(Color(.tertiarySystemFill)) : AnyShapeStyle(Color.kliftRed), in: .rect(cornerRadius: 10))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(hit.map { "\(group.name): \(plain($0.sets)) sets" } ?? "\(group.name): not hit yet")
            }
        }
    }
}

/// A week, and the weeks before it. Runs will join it here.
struct WeekView: View {
    @Environment(AppModel.self) private var model
    @State private var number = 0

    var body: some View {
        if let log = model.log {
            let week = TrainingWeek(log, week: number, now: .now), before = TrainingWeek(log, week: number - 1, now: .now)
            List {
                Section { picker(log, week) }
                Section {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("\(week.trainedDays)").font(.system(size: 64, weight: .semibold).width(.condensed)).monospacedDigit()
                        Text(week.trainedDays == 1 ? "day trained" : "days trained").font(.headline)
                        Spacer()
                        Text("\(before.trainedDays) the week before").font(.subheadline).foregroundStyle(.secondary)
                    }
                    Figures(items: [("Sessions", "\(week.sessions)"), ("Sets", "\(week.sets)"), ("WODs", "\(week.wods)"), ("Time", week.minutes > 0 ? duration(week.minutes) : "–")])
                    if number == 0 { Text("This week is still going. The week before had \(counted(before.sets, "set")).").font(.footnote).foregroundStyle(.secondary) }
                    else { Text("The week before had \(counted(before.sets, "set")).").font(.footnote).foregroundStyle(.secondary) }
                }
                Section("Days") { ForEach(week.days) { day in row(day) } }
                groups(week)
                if log.settings.bodyType != nil {
                    Section("On the body") {
                        HStack(spacing: 24) {
                            ForEach([true, false], id: \.self) { isFront in
                                BodyMap(isMale: log.settings.bodyType == "male", isFront: isFront, work: week.work) { _ in }.allowsHitTesting(false)
                            }
                        }
                        .frame(height: 260).frame(maxWidth: .infinity)
                    }
                }
                Section {
                    WeekGrid(log: log, upTo: number) { number = $0 }
                } header: {
                    Text("Eight weeks")
                } footer: {
                    Text("A stronger red means more work: ten sets or a WOD are one step.")
                }
            }
            .navigationTitle("Your week")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private func picker(_ log: Log, _ week: TrainingWeek) -> some View {
        HStack {
            Button("Earlier week", systemImage: "chevron.left") { number -= 1 }.disabled(number <= log.firstWeek(now: .now))
            Spacer()
            VStack(spacing: 2) {
                Text(number == 0 ? "This week" : number == -1 ? "Last week" : "\(-number) weeks ago").font(.headline)
                Text("\(shortDay(week.days[0].day)) – \(shortDay(week.days[6].day))").font(.subheadline).foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            Spacer()
            Button("Later week", systemImage: "chevron.right") { number += 1 }.disabled(number >= 0)
        }
        .labelStyle(.iconOnly).font(.title3.weight(.semibold)).buttonStyle(.borderless)
    }

    @ViewBuilder private func row(_ day: TrainingWeek.Day) -> some View {
        let name = calendarDate(day.day)?.formatted(.dateTime.weekday(.wide)) ?? day.day
        if day.sessions.isEmpty {
            LabeledContent(name) { Text(day.day > calendarDay(.now) ? "" : "Rest") }.foregroundStyle(.secondary)
        } else {
            ForEach(day.sessions) { session in
                NavigationLink(value: Route.session(session.id)) {
                    InfoRow(title: name, detail: [session.name, day.groups.map(\.name).joined(separator: ", ")].filter { !$0.isEmpty }.joined(separator: " · "),
                            value: session.minutes.map(duration) ?? "")
                }
            }
        }
    }

    private func groups(_ week: TrainingWeek) -> some View {
        let most = max(1, week.groups.first?.sets ?? 1)
        return Section {
            ForEach(week.groups) { hit in
                HStack(spacing: 12) {
                    Text(hit.group.name).frame(width: 88, alignment: .leading)
                    ProgressView(value: hit.sets / most).tint(.kliftRed)
                    Text("\(plain((hit.sets * 10).rounded() / 10)) sets").monospacedDigit().fontWeight(.medium)
                    Text("\(hit.days)×").monospacedDigit().foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(hit.group.name): \(plain(hit.sets)) sets on \(counted(hit.days, "day"))")
            }
            if !week.missed.isEmpty { Text("Not hit: \(week.missed.map { $0.name.lowercased() }.joined(separator: ", "))").foregroundStyle(.secondary) }
        } header: {
            Text("Muscle groups")
        } footer: {
            Text("Working sets, and the number of days. A secondary muscle counts half. WODs don't count, because Klift doesn't know which muscles they work.")
        }
    }
}

/// Eight weeks, one row each: which days, and how many. Tap a week to open it.
private struct WeekGrid: View {
    let log: Log
    let upTo: Int
    let onPick: (Int) -> Void

    var body: some View {
        VStack(spacing: 5) {
            ForEach(log.trainedDays(upTo: upTo, now: .now), id: \.week) { week in
                Button { onPick(week.week) } label: {
                    HStack(spacing: 5) {
                        Text(shortDay(week.monday)).font(.caption).monospacedDigit().foregroundStyle(.secondary).frame(width: 52, alignment: .leading)
                        ForEach(TrainingWeek(log, week: week.week, now: .now).days) { day in
                            Group {
                                if day.isTrained { Circle().fill(Color.level(day.level)).frame(width: 24, height: 24) } else { Circle().fill(.tertiary).frame(width: 5, height: 5) }
                            }
                            .frame(maxWidth: .infinity).frame(height: 28)
                        }
                        Text("\(week.days)").font(.subheadline.weight(.semibold)).monospacedDigit().frame(width: 24, alignment: .trailing)
                    }
                    .padding(.horizontal, 6)
                    .background { if week.week == upTo { RoundedRectangle(cornerRadius: 10).fill(Color(.tertiarySystemFill)) } }
                    .contentShape(.rect)
                }
                .accessibilityLabel("Week of \(shortDay(week.monday)): \(counted(week.days, "day"))")
            }
        }
        .buttonStyle(.plain)
        .padding(.vertical, 4)
    }
}
