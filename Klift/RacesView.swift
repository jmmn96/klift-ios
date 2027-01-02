import KliftKit
import SwiftUI

/// On the dark top: the race you train for, how long it still is, and the weeks on the way to it (#152).
struct RaceTop: View {
    @Environment(AppModel.self) private var model
    let log: Log
    /// An iPhone SE.
    let isShort: Bool
    let onPlan: () -> Void

    var body: some View {
        if let next = log.nextRace(now: model.now) {
            let race = next.body, days = next.daysLeft(now: model.now)
            VStack(alignment: .leading, spacing: 0) {
                Text("\(race.source == "self" ? race.raceName : ServerText.planTitle(race.raceName)), \((calendarDate(race.plannedOn) ?? .now).formatted(.dateTime.weekday(.wide).day().month(.wide)))").font(.homeTitle).accessibilityAddTraits(.isHeader)
                let details = [race.title.isEmpty ? nil : race.distanceM.map(distanceName), race.notes.isEmpty ? nil : race.shownNotes].compactMap(\.self).joined(separator: " · ")
                if !details.isEmpty { Text(details).font(.subheadline).foregroundStyle(Color.quiet).padding(.top, 2) }
                HStack(alignment: .bottom, spacing: 12) {
                    BigNumber(days == 0 ? String(localized: "Today") : "\(days)", size: isShort ? 84 : 120)
                    if days > 0 { Text(days == 1 ? "day to go" : "days to go").font(.title2.weight(.semibold)) } // two keys
                }
                .padding(.top, isShort ? 12 : 20)
                .accessibilityElement(children: .combine)
                RoadBars(road: RaceRoad(to: next, log, now: model.now), raceOn: race.plannedOn, height: isShort ? 84 : 120, yours: model.me.colour).padding(.top, isShort ? 16 : 26)
                if days == 0 {
                    Button { model.runDraft = RunDraft(doing: next, today: calendarDay(.now), races: model.raceList) } label: { Text("Log race").fontWeight(.semibold).frame(maxWidth: .infinity) }
                        .mainAction().disabled(model.isBusy).padding(.top, 20)
                }
                // The goal of your plan, when this is the race it is for
                if let found = model.predictions, found.basedOn != nil, let goal = found.goal, goal.timeS != nil, goal.raceOn == race.plannedOn {
                    Rectangle().fill(Color.floor).frame(height: 1).padding(.vertical, 18)
                    GoalTimes(found: found)
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 6) {
                Text("No race planned").font(.homeTitle).accessibilityAddTraits(.isHeader)
                Text("Add one from the calendar below, or plan your own.").foregroundStyle(Color.quiet)
                Button("Plan a race", systemImage: "flag", action: onPlan).buttonStyle(ChipButton()).padding(.top, 10)
            }
            .padding(.top, 8)
        }
    }
}

/// A bar for every week up to the race: filled is run, outlined is planned, red is this week, and the flag is the race.
private struct RoadBars: View {
    let road: RaceRoad
    let raceOn: String
    let height: Double
    let yours: YourColour

    var body: some View {
        let last = road.weeks.count - 1, now = road.weeks.firstIndex { $0.number == 0 } ?? 0
        VStack(spacing: 6) {
            HStack(alignment: .bottom, spacing: 4) {
                ForEach(Array(road.weeks.enumerated()), id: \.element.id) { index, week in
                    if index == last, road.skipped > 0 { Text("…").font(.headline).foregroundStyle(Color.quietOnDark).fixedSize() }
                    VStack(spacing: 3) {
                        if index == last {
                            Image(systemName: "flag.checkered").font(.system(size: 14, weight: .semibold))
                            UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 4).fill(.white).frame(maxWidth: 44).frame(height: max(6, share(road.raceM)))
                        }
                        WeekColumn(week: week, height: share(week.doneM + week.toDoM), fill: yours.color, outline: index == now ? .kliftRed : .quietOnDark)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.bottom, 4)
                    .overlay(alignment: .bottom) { Rectangle().fill(index == now ? Color.kliftRed : .floor).frame(height: 4).padding(.horizontal, -2) }
                }
            }
            .frame(minHeight: height + 24, alignment: .bottom)
            HStack(spacing: 4) {
                ForEach(Array(road.weeks.enumerated()), id: \.element.id) { index, week in
                    Color.clear.frame(height: 18)
                        .overlay(alignment: .leading) { if index == 0, last > 0 { Text(now == 0 ? String(localized: "This week") : shortDay(week.monday)).fixedSize() } }
                        // In the middle, when it is clear of the two dates
                        .overlay { if index == now, now >= 5, now <= last - 5 { Text("This week").fontWeight(.semibold).foregroundStyle(.white).fixedSize() } }
                        .overlay(alignment: .trailing) { if index == last { Text(shortDay(raceOn)).fixedSize() } }
                }
            }
            .font(.footnote).foregroundStyle(Color.quietOnDark)
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    private func share(_ metres: Int) -> Double { height * Double(metres) / Double(road.mostM) }

    private var spoken: String {
        let past = road.weeks.filter { $0.number < 0 }, week = road.weeks.first { $0.number == 0 }
        let before = past.last.map { String(localized: "\(oneDecimal($0.doneM)) km last week") }, now = week.map { String(localized: "\(oneDecimal($0.doneM)) km done this week") }
        let toDo: String? = week.flatMap { $0.toDoM > 0 ? String(localized: "\(oneDecimal($0.toDoM)) km planned") : nil }
        return [String(localized: "The weeks up to the race"), before, now, toDo].compactMap(\.self).joined(separator: ", ")
    }
}

/// On the sheet: a calendar of the races in a city you choose, and your own (klift ADR 0053).
struct RaceRows: View {
    static let dayRow = "race day"

    @Environment(AppModel.self) private var model
    /// Only on this phone: the server never learns it.
    @AppStorage("raceCity") private var city = ""
    let log: Log

    var body: some View {
        calendar
        lists
        RaceBoard(log: log)
    }

    /// With the one you are furthest with.
    @ViewBuilder private var lists: some View {
        if let list = model.raceList, list.series?.isEmpty == false {
            let furthest = list.furthest(log, now: model.now)
            NavigationLink(value: Route.raceLists) {
                HStack(spacing: 12) {
                    Image(systemName: "medal").font(.title3).accessibilityHidden(true)
                    InfoRow(title: String(localized: "Race lists"), detail: furthest.map { "\($0.series.name): \($0.summary)" } ?? String(localized: "SuperHalfs, European marathons and more"))
                    Image(systemName: "chevron.right").imageScale(.small).fontWeight(.semibold).foregroundStyle(Color.quiet).accessibilityHidden(true)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .sheetCard()
        }
    }

    @ViewBuilder private var calendar: some View {
        if let list = model.raceList {
            let races = list.races(in: city), month = MonthDays(model.run.month, now: model.now)
            HomeSection(String(localized: "Race calendar")) {
                Menu {
                    Picker("City", selection: Binding { city } set: { (city, model.run.day) = ($0, nil) }) { ForEach(list.cities) { Text($0.name).tag($0.id) } }.pickerStyle(.inline)
                } label: {
                    HStack(spacing: 6) {
                        Text("City")
                        Spacer(minLength: 8)
                        Text(list.cities.first { $0.id == city }?.name ?? String(localized: "Choose")).fontWeight(.semibold)
                        Image(systemName: "chevron.up.chevron.down").imageScale(.small).foregroundStyle(Color.quiet).accessibilityHidden(true)
                    }
                    .contentShape(.rect)
                    .accessibilityElement(children: .combine)
                }
                .menuStyle(.button).buttonStyle(.plain)
                .homeRow()
                if races.isEmpty { Note { Text("Choose a city to see its races.") }.font(.subheadline).padding(.top, 12) }
                else { RaceGrid(month: month, races: races, log: log, spot: Bindable(model).run, range: list.months(in: city, now: model.now)).padding(.top, 6) }
            }
            if !races.isEmpty { found(races, month, list) }
        } else if let problem = model.racesProblem {
            HomeSection(String(localized: "Race calendar")) {
                Problem(problem).homeRow()
                Button("Try again", systemImage: "arrow.clockwise") { Task { await model.loadRaces() } }.buttonStyle(.plain).homeRow()
            }
        } else {
            HomeSection(String(localized: "Race calendar")) { HStack(spacing: 12) { ProgressView(); Text("Getting the races…").foregroundStyle(Color.quiet) }.homeRow() }
        }
    }

    /// The races of the tapped day with everything there is to know, or those of the month in a line each.
    @ViewBuilder private func found(_ races: [CityRace], _ month: MonthDays, _ list: RaceList) -> some View {
        if let day = model.run.day {
            let here = races.filter { $0.heldOn == day }, mine = log.toDo(on: day).filter { $0.body.kind == .run }
            VStack(alignment: .leading, spacing: 10) {
                HomeSection((calendarDate(day) ?? .now).formatted(.dateTime.weekday(.wide).day().month(.wide))) {
                    ForEach(here) { RaceDetails(race: $0, log: log).padding(.vertical, 10).homeRow() }
                    if here.isEmpty { Text("No race in this list").foregroundStyle(Color.quiet).homeRow() }
                }
                if !here.isEmpty { checked(list) }
            }
            .id(Self.dayRow)
            if !mine.isEmpty { HomeSection(String(localized: "Your plan that day")) { ForEach(mine) { PlannedRow(workout: $0, log: log).padding(.vertical, 8).homeRow() } } }
        } else {
            let here = races.filter { month.contains($0.heldOn) && $0.heldOn >= calendarDay(model.now) }
            VStack(alignment: .leading, spacing: 10) {
                HomeSection(String(localized: "In \((calendarDate(month.month + "-01") ?? .now).formatted(.dateTime.month(.wide)))")) {
                    ForEach(here) { race in Button { model.run.day = race.heldOn } label: { RaceInMonth(race: race, log: log) }.buttonStyle(.plain).accessibilityHint("Shows the race").homeRow() }
                    if here.isEmpty {
                        Text("No more races this month").foregroundStyle(Color.quiet).homeRow()
                        if let next = races.first(where: { $0.heldOn >= max(calendarDay(model.now), month.month) && !month.contains($0.heldOn) }) {
                            Button("Next: \(next.name), \(shortDay(next.heldOn))", systemImage: "arrow.forward") { model.run.month = TrainingMonth.offset(of: next.heldOn, now: model.now) }
                                .buttonStyle(.plain).fontWeight(.semibold).homeRow()
                        }
                    }
                }
                checked(list)
            }
        }
    }

    private func checked(_ list: RaceList) -> some View {
        Note { Text("Last checked on \((calendarDate(list.checkedOn) ?? .now).formatted(.dateTime.day().month(.wide).year())). Races can be missing and dates can change: look at the organiser's site before you enter.") }.font(.footnote)
    }
}

/// A race of the month in a line: its day, its name, and if you have it.
private struct RaceInMonth: View {
    @Environment(AppModel.self) private var model
    let race: CityRace
    let log: Log

    var body: some View {
        let date = calendarDate(race.heldOn) ?? .now, isFull = race.entry(now: model.now) == .full, isPlanned = log.isPlanned(race), reminds = model.raceReminders.contains { $0.id == race.id }
        let spoken: [String?] = [race.name, dayText(race.heldOn), race.distances, isFull ? String(localized: "Full") : nil, reminds ? String(localized: "Klift reminds you") : nil, isPlanned ? String(localized: "In your plan") : nil]
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 0) {
                Text(date.formatted(.dateTime.day())).font(.board(.title)).monospacedDigit()
                Text(date.formatted(.dateTime.weekday(.abbreviated))).font(.footnote).foregroundStyle(Color.quiet)
            }
            .frame(minWidth: 40, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(race.name).fontWeight(.semibold)
                Text(race.distances + (isFull ? " · " + String(localized: "Full") : "")).font(.subheadline).foregroundStyle(Color.quiet)
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            if reminds { Image(systemName: "bell.fill") }
            if isPlanned { Image(systemName: "checkmark.circle.fill") }
        }
        .padding(.vertical, 8)
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken.compactMap(\.self).joined(separator: ", "))
    }
}

extension CityRace {
    /// "5 km, 10 km, Half marathon"
    var distances: String { distancesM.map(distanceName).joined(separator: ", ") }
    /// "Starts at 09:30", as clocks there show it.
    var startText: String? { start.flatMap { Calendar.current.date(from: $0) }.map { String(localized: "Starts at \(clockTime($0))") } }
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
                Text(title).font(.system(.title3, weight: .semibold).width(.condensed)).accessibilityAddTraits(.isHeader)
                Spacer()
                HStack(spacing: 4) {
                    step(String(localized: "Earlier month"), "chevron.left", -1)
                    step(String(localized: "Later month"), "chevron.right", 1)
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
        .accessibilityLabel([(calendarDate(day) ?? .now).formatted(.dateTime.weekday(.wide).day().month(.wide)), day == calendarDay(.now) ? String(localized: "today") : nil,
                             here.isEmpty ? nil : here.map(\.name).joined(separator: ", "), isPlanned ? String(localized: "in your plan") : nil, isRun ? String(localized: "you ran a race") : nil].compactMap(\.self).joined(separator: ", "))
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
                else { choose(String(localized: "Add to plan"), "calendar.badge.plus") { metres in Task { await model.plan(race, metres) } } }
            } else {
                choose(String(localized: "Log this race"), "square.and.pencil") { model.runDraft = RunDraft(ran: race, $0) }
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

/// Your best time at each distance on the platform, then your last races. Real times only (klift ADR 0005).
private struct RaceBoard: View {
    @Environment(AppModel.self) private var model
    let log: Log

    var body: some View {
        let races = log.races, bests = log.raceBests, best = Set(bests.map(\.run.id))
        if !bests.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                BestTimes(bests: bests)
                Text("Your fastest race within 3% of the distance.").font(.footnote).foregroundStyle(Color.quietOnDark)
            }
            .padding(.horizontal, 20).padding(.vertical, 16)
            .background(Color.rubber)
            .padding(.horizontal, -20) // from edge to edge
        }
        HomeSection(String(localized: "Your races")) {
            ForEach(races.prefix(5)) { RaceRow(race: $0, isBest: best.contains($0.id)).buttonStyle(.plain).padding(.vertical, 8).homeRow() }
            if races.isEmpty { Text("No races yet. A race you log shows up here with its time.").foregroundStyle(Color.quiet).padding(.vertical, 12).homeRow() }
            if races.count > 5 { SheetLink(String(localized: "All \(races.count) races"), to: .allRaces) }
            Button { model.runDraft = RunDraft(today: calendarDay(.now), kind: .race) } label: {
                Label("Log a race", systemImage: "plus").fontWeight(.semibold).frame(maxWidth: .infinity, minHeight: 52, alignment: .leading).contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
    }
}

private struct BestTimes: View {
    @Environment(\.dynamicTypeSize) private var textSize
    let bests: [(distance: RaceDistance, run: Run)]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Best times").font(.homeTitle).accessibilityAddTraits(.isHeader)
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
        List {
            if let log = model.log {
                let bests = log.raceBests, best = Set(bests.map(\.run.id))
                if !bests.isEmpty { Section { BestTimes(bests: bests) }.listRowBackground(Color.rubber) }
                Section {
                    ForEach(log.races) { RaceRow(race: $0, isBest: best.contains($0.id)) }
                    Button("Log a race", systemImage: "plus") { model.runDraft = RunDraft(today: calendarDay(.now), kind: .race) }
                } header: {
                    Text("Your races")
                } footer: {
                    if !bests.isEmpty { Note { Text("Your fastest race within 3% of the distance.") } }
                }
            }
        }
            .navigationTitle("All races")
            .navigationBarTitleDisplayMode(.inline)
    }
}
