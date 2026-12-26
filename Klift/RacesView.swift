import KliftKit
import SwiftUI

/// Races: the next one in your plan, a calendar of the races in a city you choose, and your own (klift ADR 0053).
struct RaceRows: View {
    static let dayRow = "race day"

    @Environment(AppModel.self) private var model
    /// Only on this phone: the server never learns it.
    @AppStorage("raceCity") private var city = ""
    let log: Log

    var body: some View {
        if let next = log.nextRace(now: model.now) { Section { NextRace(race: next.body, now: model.now) }.listRowBackground(Color.rubber) }
        lists
        calendar
        RaceScores(log: log, most: 5)
    }

    /// With the one you are furthest with.
    @ViewBuilder private var lists: some View {
        if let list = model.raceList, list.series?.isEmpty == false {
            let furthest = list.furthest(log, now: model.now)
            Section {
                NavigationLink(value: Route.raceLists) {
                    Label { InfoRow(title: "Race lists", detail: furthest.map { "\($0.series.name): \($0.summary)" } ?? "SuperHalfs, European marathons and more") } icon: { Image(systemName: "medal") }
                }
            }
        }
    }

    @ViewBuilder private var calendar: some View {
        if let list = model.raceList {
            let races = list.races(in: city), month = MonthDays(model.run.month, now: model.now)
            Section {
                Picker("City", selection: Binding { city } set: { (city, model.run.day) = ($0, nil) }) {
                    if !list.cities.contains(where: { $0.id == city }) { Text("Choose").tag(city) }
                    ForEach(list.cities) { Text($0.name).tag($0.id) }
                }
                if !races.isEmpty { RaceGrid(month: month, races: races, log: log, spot: Bindable(model).run, range: list.months(in: city, now: model.now)) }
            } header: {
                Text("Race calendar")
            } footer: {
                if races.isEmpty { Note { Text("Choose a city to see its races.") } }
            }
            if !races.isEmpty { found(races, month, list) }
        } else if let problem = model.racesProblem {
            Section("Race calendar") {
                Problem(problem)
                Button("Try again", systemImage: "arrow.clockwise") { Task { await model.loadRaces() } }
            }
        } else {
            Section("Race calendar") { HStack(spacing: 12) { ProgressView(); Text("Getting the races…").foregroundStyle(Color.quiet) } }
        }
    }

    /// The races of the tapped day with everything there is to know, or those of the month in a line each.
    @ViewBuilder private func found(_ races: [CityRace], _ month: MonthDays, _ list: RaceList) -> some View {
        if let day = model.run.day {
            let here = races.filter { $0.heldOn == day }, mine = log.toDo(on: day).filter { $0.body.kind == .run }
            Section {
                ForEach(here) { RaceDetails(race: $0, log: log) }
                if here.isEmpty { Text("No race in this list").foregroundStyle(Color.quiet) }
            } header: {
                Text((calendarDate(day) ?? .now).formatted(.dateTime.weekday(.wide).day().month(.wide))).id(Self.dayRow)
            } footer: {
                if !here.isEmpty { checked(list) }
            }
            if !mine.isEmpty { Section("Your plan that day") { ForEach(mine) { PlannedRow(workout: $0, log: log) } } }
        } else {
            let here = races.filter { month.contains($0.heldOn) && $0.heldOn >= calendarDay(model.now) }
            Section {
                ForEach(here) { race in
                    Button { model.run.day = race.heldOn } label: {
                        HStack(spacing: 12) {
                            InfoRow(title: race.name, detail: "\(dayText(race.heldOn)) · \(race.distances)\(race.entry(now: model.now) == .full ? " · Full" : "")")
                            if model.raceReminders.contains(where: { $0.id == race.id }) { Image(systemName: "bell.fill").accessibilityLabel("Klift reminds you") }
                            if log.isPlanned(race) { Image(systemName: "checkmark.circle.fill").accessibilityLabel("In your plan") }
                        }
                    }
                    .tint(.primary)
                    .accessibilityHint("Shows the race")
                }
                if here.isEmpty {
                    Text("No more races this month").foregroundStyle(Color.quiet)
                    if let next = races.first(where: { $0.heldOn >= max(calendarDay(model.now), month.month) && !month.contains($0.heldOn) }) {
                        Button("Next: \(next.name), \(shortDay(next.heldOn))", systemImage: "arrow.forward") { model.run.month = TrainingMonth.offset(of: next.heldOn, now: model.now) }
                    }
                }
            } footer: {
                checked(list)
            }
        }
    }

    private func checked(_ list: RaceList) -> some View {
        Note { Text("Klift keeps this list by hand and last checked it on \((calendarDate(list.checkedOn) ?? .now).formatted(.dateTime.day().month(.wide).year())). It doesn't have every race, and dates can change: look at the organiser's site before you enter.") }
    }
}

extension CityRace {
    /// "5 km, 10 km, Half marathon"
    var distances: String { distancesM.map(distanceName).joined(separator: ", ") }
    /// "Starts at 09:30", as clocks there show it.
    var startText: String? { start.flatMap { Calendar.current.date(from: $0) }.map { "Starts at \(clockTime($0))" } }
}

/// The race you are training for, and how long it still is.
private struct NextRace: View {
    @ScaledMetric(relativeTo: .largeTitle) private var bigSize = 56.0
    let race: PlannedBody
    let now: Date

    var body: some View {
        let days = calendarDate(race.plannedOn).flatMap { there in calendarDate(calendarDay(now)).map { Calendar.current.dateComponents([.day], from: $0, to: there).day ?? 0 } } ?? 0
        VStack(alignment: .leading, spacing: 4) {
            Text(race.title.isEmpty ? "Your next race" : race.title).font(.title2.weight(.bold)).accessibilityAddTraits(.isHeader)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if days > 0 { Text("\(days)").font(.system(size: bigSize, weight: .semibold).width(.condensed)).monospacedDigit() }
                Text(days == 0 ? "Today" : days == 1 ? "day to go" : "days to go").font(.title3).foregroundStyle(days == 0 ? AnyShapeStyle(.primary) : AnyShapeStyle(Color.quiet))
            }
            .accessibilityElement(children: .combine)
            Text([(calendarDate(race.plannedOn) ?? .now).formatted(.dateTime.weekday(.wide).day().month(.wide)), race.distanceM.map(distanceName), race.notes.isEmpty ? nil : race.notes].compactMap(\.self).joined(separator: " · "))
                .font(.subheadline).foregroundStyle(Color.quiet)
        }
        .foregroundStyle(.white)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .environment(\.colorScheme, .dark)
    }
}

/// One month of races. A flag is a race, an outlined day has one in your plan, a filled one you ran, and the red ring is today.
private struct RaceGrid: View {
    let month: MonthDays
    let races: [CityRace]
    let log: Log
    @Binding var spot: RunSpot
    let range: ClosedRange<Int>

    var body: some View {
        let days = Dictionary(grouping: races, by: \.heldOn), ran = Set(log.races.map(\.performedOn))
        VStack(spacing: 4) {
            HStack {
                Text(title).font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
                Spacer()
                HStack(spacing: 4) {
                    step("Earlier month", "chevron.left", -1)
                    step("Later month", "chevron.right", 1)
                }
            }
            HStack(spacing: 0) { ForEach(month.weeks[0], id: \.self) { WeekdayLetter(date: calendarDate($0) ?? .now, isToday: false).frame(maxWidth: .infinity) } }
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                .accessibilityHidden(true)
            ForEach(month.weeks, id: \.[0]) { week in
                HStack(spacing: 0) {
                    ForEach(week, id: \.self) { day in // days of the months next to it stay empty: faded ones are too faint to read
                        Group { if month.contains(day) { cell(day, days[day] ?? [], ran.contains(day)) } else { Color.clear.frame(height: 1) } }.frame(maxWidth: .infinity)
                    }
                }
            }
            HStack(spacing: 16) {
                HStack(spacing: 6) { Image(systemName: "flag.fill").font(.system(size: 11)); Text("Race") }
                HStack(spacing: 6) { Circle().strokeBorder(Color.quiet, lineWidth: 1.5).frame(width: 14, height: 14); Text("In your plan") }
            }
            .font(.footnote).foregroundStyle(Color.quiet).padding(.top, 6)
            .accessibilityHidden(true)
        }
    }

    private var title: String {
        let date = calendarDate(month.month + "-01") ?? .now, isThisYear = month.month.prefix(4) == calendarDay(.now).prefix(4)
        return date.formatted(isThisYear ? .dateTime.month(.wide) : .dateTime.month(.wide).year())
    }

    private func step(_ label: String, _ symbol: String, _ by: Int) -> some View {
        Button(label, systemImage: symbol) { (spot.month, spot.day) = (spot.month + by, nil) }
            .labelStyle(.iconOnly).font(.body.weight(.semibold)).buttonStyle(.borderless).frame(minWidth: 44, minHeight: 44)
            .disabled(!range.contains(spot.month + by))
    }

    private func cell(_ day: String, _ here: [CityRace], _ isRun: Bool) -> some View {
        let isPlanned = here.contains(where: log.isPlanned)
        return Button { spot.day = spot.day == day ? nil : day } label: {
            RaceDot(day: day, hasRace: !here.isEmpty, isPlanned: isPlanned, isRun: isRun)
                .padding(.vertical, 2).padding(.horizontal, 3)
                .background { if spot.day == day { RoundedRectangle(cornerRadius: 12).fill(Color(.tertiarySystemFill)) } }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel([(calendarDate(day) ?? .now).formatted(.dateTime.weekday(.wide).day().month(.wide)), day == calendarDay(.now) ? "today" : nil,
                             here.isEmpty ? nil : here.map(\.name).joined(separator: ", "), isPlanned ? "in your plan" : nil, isRun ? "you ran a race" : nil].compactMap(\.self).joined(separator: ", "))
        .accessibilityAddTraits(spot.day == day ? .isSelected : [])
    }
}

/// The same marks as in the Calendar (`DayDot`), with a flag for a race.
private struct RaceDot: View {
    @ScaledMetric(relativeTo: .callout) private var size = 38.0
    let day: String
    let hasRace, isPlanned, isRun: Bool

    var body: some View {
        let isToday = day == calendarDay(.now)
        VStack(spacing: 3) {
            Text((calendarDate(day) ?? .now).formatted(.dateTime.day()))
                .font(.callout.weight(hasRace || isToday ? .semibold : .regular)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                .foregroundStyle(isRun ? AnyShapeStyle(Color.onAccent) : hasRace || isToday ? AnyShapeStyle(.primary) : AnyShapeStyle(Color.quiet))
                .frame(width: min(size, 44), height: min(size, 44))
                .background { if isRun { Circle().fill(Color.accentColor) } else if isToday { Circle().fill(Color.kliftRed.opacity(0.16)) } }
                .overlay { if isPlanned, !isRun, !isToday { Circle().strokeBorder(.primary, lineWidth: 1.5) } }
                .overlay { if isToday { Circle().strokeBorder(Color.kliftRed, lineWidth: 3).padding(isRun ? -5 : 0) } }
            Group { if hasRace { Image(systemName: "flag.fill").font(.system(size: 11)) } else { Color.clear } }.frame(width: 13, height: 13)
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge) // seven in a row: larger circles would touch
    }
}

/// One race with everything Klift knows, and what you can do with it.
private struct RaceDetails: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var textSize
    let race: CityRace
    let log: Log

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(race.name).font(.headline).accessibilityAddTraits(.isHeader)
                line("mappin.and.ellipse", race.place)
                if let start = race.startText { line("clock", start) }
                line("figure.run", race.distances)
                line("ticket", race.entryText(now: model.now))
            }
            if race.heldOn > calendarDay(.now) {
                if log.isPlanned(race) { Label("In your plan", systemImage: "checkmark.circle.fill").font(.subheadline.weight(.semibold)) }
                else { choose("Add to my plan", "calendar.badge.plus") { metres in Task { await model.plan(race, metres) } } }
            } else {
                choose("Log this race", "square.and.pencil") { model.runDraft = RunDraft(ran: race, $0) }
            }
            RaceReminderButton(race: race)
            if race.url.scheme == "https" { Link(destination: race.url) { Label("Organiser's site", systemImage: "safari") } }
        }
        .buttonStyle(.borderless)
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
        .modifier(NoSymbols(isOn: textSize.isAccessibilitySize)) // or the words don't fit next to them
        .padding(.vertical, 4)
        .disabled(model.isBusy)
    }

    private func line(_ symbol: String, _ text: String) -> some View {
        Label { Text(text) } icon: { Image(systemName: symbol).imageScale(.small).frame(width: 20).accessibilityHidden(true) }.font(.subheadline).foregroundStyle(Color.quiet)
    }

    /// With more than one distance, which one comes first.
    @ViewBuilder private func choose(_ title: String, _ symbol: String, _ action: @escaping (Int) -> Void) -> some View {
        if race.distancesM.count == 1 { Button(title, systemImage: symbol) { action(race.distancesM[0]) } }
        else { Menu { ForEach(race.distancesM, id: \.self) { metres in Button(distanceName(metres)) { action(metres) } } } label: { Label(title, systemImage: symbol) } }
    }
}

private struct NoSymbols: ViewModifier {
    let isOn: Bool
    func body(content: Content) -> some View { if isOn { content.labelStyle(.titleOnly) } else { content } }
}

// MARK: The scoreboard

/// Your best time at each distance, then every race, newest first. Real times only (klift ADR 0005).
struct RaceScores: View {
    @Environment(AppModel.self) private var model
    let log: Log
    /// Nil shows them all.
    var most: Int?

    var body: some View {
        let races = log.races, bests = log.raceBests, best = Set(bests.map(\.run.id))
        if !bests.isEmpty { Section { BestTimes(bests: bests) }.listRowBackground(Color.rubber) }
        Section {
            ForEach(races.prefix(most ?? .max)) { RaceRow(race: $0, isBest: best.contains($0.id)) }
            if races.isEmpty { Text("No races yet. A race you log shows up here with its time.").foregroundStyle(Color.quiet) }
            if let most, races.count > most { NavigationLink("All \(races.count) races", value: Route.allRaces) }
            Button("Log a race", systemImage: "plus") { model.runDraft = RunDraft(today: calendarDay(.now), kind: .race) }
        } header: {
            Text("Your races")
        } footer: {
            if !bests.isEmpty { Note { Text("Best times are races you really ran, within 3% of the distance. Klift never works one out from another distance.") } }
        }
    }
}

private struct BestTimes: View {
    @Environment(\.dynamicTypeSize) private var textSize
    let bests: [(distance: RaceDistance, run: Run)]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Best times").font(.headline).accessibilityAddTraits(.isHeader)
            ForEach(bests, id: \.distance) { best in
                let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(alignment: .center, spacing: 12))
                layout {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(best.distance.name)
                        Text("\(best.run.name), \(dayText(best.run.performedOn))").font(.footnote).foregroundStyle(Color.quiet)
                    }
                    if !textSize.isAccessibilitySize { Spacer(minLength: 0) }
                    Text(clock(best.run.durationS)).font(.board(.largeTitle)).monospacedDigit().lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
            }
        }
        .foregroundStyle(.white)
        .padding(.vertical, 8)
        .environment(\.colorScheme, .dark)
    }
}

/// A race you ran. A tap opens it.
private struct RaceRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var textSize
    let race: Run
    let isBest: Bool

    var body: some View {
        let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 12))
        Button { model.runDraft = RunDraft(editing: race) } label: {
            layout {
                VStack(alignment: .leading, spacing: 2) {
                    Text(race.name).font(.headline)
                    Text("\(dayText(race.performedOn)) · \(RaceDistance(metres: race.distanceM)?.name ?? kilometres(race.distanceM)) · \(race.pace)").font(.subheadline).foregroundStyle(Color.quiet)
                    if isBest { HStack(spacing: 6) { Image(systemName: "trophy.fill").accessibilityHidden(true); Text("Best time") }.font(.footnote.weight(.semibold)) } // a Label would move the line under the row
                }
                .multilineTextAlignment(.leading)
                if !textSize.isAccessibilitySize { Spacer(minLength: 0) }
                Text(clock(race.durationS)).font(.board(.title2)).monospacedDigit()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
            .accessibilityElement(children: .combine)
        }
        .tint(.primary)
        .accessibilityHint("Opens the race to change it")
    }
}

struct AllRacesView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        List { if let log = model.log { RaceScores(log: log) } }
            .navigationTitle("All races")
            .navigationBarTitleDisplayMode(.inline)
    }
}
