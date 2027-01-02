import KliftKit
import SwiftUI

/// One week: what you did or plan on which day, how it compares with the week before, and which muscles worked.
struct WeekView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var textSize
    @ScaledMetric private var column = 88.0
    @State private var number: Int
    @State private var isPlanning = false

    /// 0 is this week, -1 last week.
    init(number: Int = 0) { _number = State(initialValue: number) }

    var body: some View {
        if let log = model.log {
            let week = TrainingWeek(log, week: number, now: .now)
            List {
                Section { picker(log, week) }
                days(week, log)
                if number <= 0 {
                    comparison(week, TrainingWeek(log, week: number - 1, now: .now))
                    muscles(week, log)
                    CountingLink()
                }
            }
            .navigationTitle("Your week")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $isPlanning) { PlanEditor(PlannedBody(on: max(week.days[0].day, calendarDay(.now)), log.showsRuns ? .run : .gym), title: "Add to schedule") { await model.save($0) } }
        }
    }

    private func picker(_ log: Log, _ week: TrainingWeek) -> some View {
        HStack {
            Button("Earlier week", systemImage: "chevron.left") { number -= 1 }.disabled(number <= log.firstWeek(now: .now))
            Spacer()
            VStack(spacing: 2) {
                Text(number == 0 ? "This week" : number == -1 ? "Last week" : number == 1 ? "Next week" : number > 1 ? "In \(number) weeks" : "\(-number) weeks ago").font(.headline) // two keys
                Text("\(shortDay(week.days[0].day)) – \(shortDay(week.days[6].day))").font(.subheadline).foregroundStyle(Color.quiet)
            }
            .accessibilityElement(children: .combine)
            Spacer()
            Button("Later week", systemImage: "chevron.right") { number += 1 }.disabled(number >= (log.hasSchedule ? log.lastWeek(now: .now) : 0))
        }
        .labelStyle(.iconOnly).font(.title3.weight(.semibold)).buttonStyle(.borderless)
    }

    /// The days with something in them, as in the Calendar, then the rest days in one line.
    private func days(_ week: TrainingWeek, _ log: Log) -> some View {
        let today = calendarDay(.now), toRun = week.days.flatMap(\.planned).compactMap(\.body.distanceM).reduce(0, +)
        let full = week.days.filter { $0.hasLog || !$0.planned.isEmpty }, rest = week.days.filter { !$0.hasLog && $0.planned.isEmpty && $0.day < today }
        let names = rest.compactMap { calendarDate($0.day)?.formatted(.dateTime.weekday(.wide)) }
        return Section {
            ForEach(full) { TrainingRows(day: $0, log: log, showsDay: true) }
            if full.isEmpty { Text(number > 0 ? "Nothing planned" : number == 0 ? "Nothing yet this week" : "No training this week").foregroundStyle(Color.quiet) }
            else if !rest.isEmpty { Text(counted(rest.count, .restDay)).foregroundStyle(Color.quiet).accessibilityLabel("Rest on \(listed(names))") }
            if log.hasSchedule, number >= 0 { Button("Add to schedule", systemImage: "calendar.badge.plus") { isPlanning = true } }
        } header: {
            HStack(alignment: .firstTextBaseline) {
                Text(number > 0 ? "Planned" : number == 0 ? "Day by day" : "What you did")
                Spacer()
                if toRun > 0, number >= 0 { Text("\(kilometres(toRun)) still to run").font(.subheadline.weight(.regular)).foregroundStyle(Color.quiet) }
            }
        }
    }

    /// Two named columns, so no number has to say what it is compared with.
    private func comparison(_ week: TrainingWeek, _ before: TrainingWeek) -> some View {
        let names = number == 0 ? (String(localized: "This week"), String(localized: "Last week"))
            : number == -1 ? (String(localized: "Last week"), String(localized: "Week before")) : (String(localized: "This one"), String(localized: "Week before"))
        let rows: [(name: String, now: String, before: String, shows: Bool)] = [
            (String(localized: "Days trained"), "\(week.trainedDays)", "\(before.trainedDays)", true),
            (String(localized: "Working sets"), "\(week.sets)", "\(before.sets)", week.sets + before.sets > 0),
            (String(localized: "WODs"), "\(week.wods)", "\(before.wods)", week.wods + before.wods > 0),
            (String(localized: "Running"), kilometres(week.runM), kilometres(before.runM), week.runM + before.runM > 0),
            (String(localized: "Other activities"), "\(week.activities)", "\(before.activities)", week.activities + before.activities > 0),
            (String(localized: "Stretching"), "\(week.stretches)", "\(before.stretches)", week.stretches + before.stretches > 0),
            (String(localized: "Time"), week.minutes > 0 ? duration(week.minutes) : "–", before.minutes > 0 ? duration(before.minutes) : "–", week.minutes + before.minutes > 0),
        ]
        return Section {
            if !textSize.isAccessibilitySize {
                line("", Text(names.0).fontWeight(.semibold), Text(names.1).foregroundStyle(Color.quiet)).font(.subheadline).accessibilityHidden(true)
            }
            ForEach(rows.filter(\.shows), id: \.name) { row in
                Group {
                    if textSize.isAccessibilitySize {
                        InfoRow(title: row.name, detail: "\(names.1): \(row.before)", value: row.now)
                    } else {
                        line(row.name, board(row.now), board(row.before).foregroundStyle(Color.quiet))
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(row.name), \(names.0.lowercased()): \(row.now), \(names.1.lowercased()): \(row.before)")
            }
        } header: {
            Text("Compared with the week before")
        }
    }

    private func line(_ name: String, _ now: some View, _ before: some View) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(name).frame(maxWidth: .infinity, alignment: .leading)
            now.lineLimit(1).minimumScaleFactor(0.7).frame(width: column, alignment: .trailing)
            before.lineLimit(1).minimumScaleFactor(0.7).frame(width: column, alignment: .trailing)
        }
    }

    private func muscles(_ week: TrainingWeek, _ log: Log) -> some View {
        Section {
            if let type = log.settings.bodyType, !week.groups.isEmpty {
                HStack(spacing: 24) {
                    ForEach([true, false], id: \.self) { BodyMap(isMale: type == "male", isFront: $0, work: week.work) { _ in }.allowsHitTesting(false) }
                }
                .frame(height: 190).frame(maxWidth: .infinity).padding(.vertical, 4)
                .accessibilityHidden(true) // the rows under it say the same
            }
            ForEach(week.groups) { hit in
                let amount = shown((hit.sets * 10).rounded() / 10)
                let sets = hit.sets == 1 ? String(localized: "1 set") : String(localized: "\(amount) sets"), days = String(localized: "week.onDays", defaultValue: "on \(counted(hit.days, .day))")
                VStack(alignment: .leading, spacing: 6) {
                    let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
                    layout {
                        Text(hit.group.name).font(.headline)
                        if !textSize.isAccessibilitySize { Spacer() }
                        HStack(spacing: 6) {
                            Text(sets).monospacedDigit().fontWeight(.medium)
                            Text(days).monospacedDigit().foregroundStyle(Color.quiet)
                        }
                    }
                    ProgressView(value: hit.share).tint(.kliftRed)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(hit.group.name): \(sets) \(days)")
            }
            if !week.missed.isEmpty { Text("Not worked: \(listed(week.missed.map { $0.name.lowercased() }))").foregroundStyle(Color.quiet) }
        } header: {
            Text("Muscles")
        }
    }
}
