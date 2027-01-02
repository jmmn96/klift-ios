import Charts
import KliftKit
import SwiftUI

extension Color {
    /// The sheet under the platform, where you read (klift ADR 0067).
    static let chalk = Color(light: 0xecece8, dark: 0x24272d)
    fileprivate static let card = Color(light: 0xffffff, dark: 0x30343c)
}

extension Font {
    /// The headings of the sheet.
    static let homeTitle = Font.system(.title2, weight: .semibold).width(.condensed)
}

extension View {
    /// A row between two lines.
    func homeRow() -> some View {
        frame(maxWidth: .infinity, minHeight: 64, alignment: .leading).overlay(alignment: .bottom) { Rectangle().fill(Color.primary.opacity(0.16)).frame(height: 1) }
    }

    /// Something that asks a question: a card on the sheet. Nothing when there is nothing in it.
    func sheetCard() -> some View { padding(.horizontal, 16).padding(.vertical, 10).frame(maxWidth: .infinity, alignment: .leading).background(Color.card, in: .rect(cornerRadius: 18)) }
}

struct HomeSection<Content: View>: View {
    let title, detail: String
    @ViewBuilder let content: Content
    init(_ title: String, detail: String = "", @ViewBuilder content: () -> Content) { (self.title, self.detail, self.content) = (title, detail, content()) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(title).font(.homeTitle).accessibilityAddTraits(.isHeader)
                if !detail.isEmpty {
                    Spacer(minLength: 0)
                    Text(detail).font(.subheadline).foregroundStyle(Color.quiet).multilineTextAlignment(.trailing)
                }
            }
            VStack(alignment: .leading, spacing: 0) {
                Rectangle().fill(Color.primary).frame(height: 2)
                content
            }
        }
    }
}

/// This week as a loaded bar. A plate opens its day in the Calendar, the line above it opens the week.
struct HomeWeek: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var look
    @Environment(\.dynamicTypeSize) private var textSize
    let log: Log

    var body: some View {
        let week = TrainingWeek(log, now: model.now), plates = log.plates(of: week), today = calendarDay(model.now)
        let done = plates.count { $0.state == .done }, all = plates.count { $0.state != .rest }
        VStack(spacing: 4) {
            Button { model.todayPath.append(.week(0)) } label: {
                let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
                layout {
                    Text("This week").font(.homeTitle)
                    if !textSize.isAccessibilitySize { Spacer(minLength: 8) }
                    HStack(spacing: 5) {
                        Text(all > done ? "\(done) of \(counted(all, .day)) done" : done == 0 ? "Nothing yet" : "\(counted(done, .day)) trained")
                        Image(systemName: "chevron.right").imageScale(.small).accessibilityHidden(true)
                    }
                    .font(.subheadline).foregroundStyle(Color.quiet)
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(.rect)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(counted(week.trainedDays, .day)) trained this week, \(TrainingWeek(log, week: -1, now: model.now).trainedDays) last week")
            .accessibilityAddTraits(.isButton)
            HStack(alignment: .top, spacing: 0) {
                ForEach(Array(zip(week.days, plates)), id: \.1.id) { day, plate in
                    Button { model.show(day: day.day) } label: {
                        WeekPlateColumn(plate: plate, isToday: plate.day == today, yours: model.me.colour, isDark: look == .dark, height: 66, width: 24).frame(maxWidth: .infinity).contentShape(.rect)
                    }
                    .accessibilityLabel(day.spoken)
                    .accessibilityHint("Opens the day in the Calendar")
                }
            }
            .background(alignment: .top) { WeekBarLine(isDark: look == .dark).padding(.top, 30) }
        }
        .buttonStyle(.plain)
    }
}

/// The whole session: every lift with its sets and what it starts with. Nothing on a day without one.
struct HomeSession: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var textSize
    let log: Log
    let due: DueMuscles

    var body: some View {
        let (name, lines) = session
        VStack(alignment: .leading, spacing: 6) {
            if lines.count > 1 {
                HomeSection(name) {
                    ForEach(lines) { line in
                        let isLarge = textSize.isAccessibilitySize
                        let layout = isLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 10))
                        layout {
                            Text(line.name).lineLimit(2)
                            if !isLarge { Spacer(minLength: 0) }
                            Text(line.sets > 0 ? counted(line.sets, .set) : "WOD").font(.subheadline).foregroundStyle(Color.quiet)
                            if !line.top.isEmpty {
                                HStack(spacing: 4) {
                                    if let step = line.step { Image(systemName: step.isUp ? "arrow.up" : "arrow.down").font(.caption.weight(.bold)).foregroundStyle(Color.quiet).accessibilityLabel(step.text) }
                                    board(line.top).lineLimit(1)
                                }
                                .frame(minWidth: isLarge ? nil : 96, alignment: isLarge ? .leading : .trailing)
                                .fixedSize(horizontal: !isLarge, vertical: false) // a long name wraps, a weight is never cut off
                            }
                        }
                        .homeRow()
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            if isAsking || lines.count > 1, !log.routineGroups.isEmpty {
                Button { model.isMakingRoutine = true } label: { Text("Suggest a routine").font(.subheadline.weight(.semibold)).frame(minHeight: 44).contentShape(.rect) }.buttonStyle(.plain)
            }
        }
    }

    /// Nothing planned and nothing to suggest: then a routine is what helps.
    private var isAsking: Bool { if case .empty = log.firstCard(due, now: model.now, wentOn: model.wentOn, touched: model.touched) { true } else { false } }

    private var session: (name: String, lines: [PreviewLine]) {
        switch log.firstCard(due, now: model.now, wentOn: model.wentOn, touched: model.touched) {
        case .suggestion(let suggestion): return (suggestion.name, log.preview(log.plan(of: suggestion), now: model.now))
        case .planned(let plan):
            guard plan.body.kind == .gym, let routine = log.routines.first(where: { $0.id == plan.body.routineId }) else { return ("", []) }
            return (plan.body.name, log.preview(log.plan(of: routine), now: model.now))
        default: return ("", [])
        }
    }
}

/// The lift that moved most: the best you really did on each day (klift ADR 0044).
struct HomeTrend: View {
    @Environment(AppModel.self) private var model
    let trend: LiftTrend

    var body: some View {
        let first = trend.points.first?.kg ?? 0, last = trend.points.last?.kg ?? 0
        Button { model.todayPath.append(.records(trend.exercise.id)) } label: {
            VStack(alignment: .leading, spacing: 12) {
                Text("\(trend.exercise.shownName) is up\n\(shown(trend.gain)) kg in ten weeks").font(.system(.largeTitle, weight: .semibold).width(.condensed)).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                Chart(trend.points) { point in
                    LineMark(x: .value("Day", calendarDate(point.day) ?? .now), y: .value("kg", point.kg)).lineStyle(StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round)).foregroundStyle(Color.primary)
                    PointMark(x: .value("Day", calendarDate(point.day) ?? .now), y: .value("kg", point.kg)).symbolSize(point.id == trend.points.last?.id ? 260 : 70)
                        .foregroundStyle(point.id == trend.points.last?.id ? model.me.colour.color : Color.primary)
                }
                .chartYScale(domain: (first - max(2, trend.gain * 0.35))...(last + max(2, trend.gain * 0.35)))
                .chartXAxis(.hidden).chartYAxis(.hidden)
                .frame(height: 96)
                HStack {
                    Text("\(shown(first)) kg \(shortDay(trend.points.first?.day ?? ""))")
                    Spacer()
                    Text("Best \(trend.exercise.text(last, trend.reps))")
                }
                .font(.footnote).foregroundStyle(Color.quiet)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(trend.exercise.shownName) is up \(shown(trend.gain)) kg in ten weeks, from \(shown(first)) to \(shown(last)) kg")
        .accessibilityHint("Shows this lift")
        .accessibilityAddTraits(.isButton)
    }
}

/// The last 7 days on the body, next to the muscles worked most. A tap shows them all, and what worked them.
struct HomeMuscles: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var textSize
    let log: Log
    let due: DueMuscles

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Button { model.todayPath.append(.muscles) } label: {
                HStack(spacing: 4) {
                    Text("Muscles used").font(.homeTitle)
                    Image(systemName: "chevron.right").imageScale(.small).foregroundStyle(Color.quiet).accessibilityHidden(true)
                }
                .contentShape(.rect)
            }
            .accessibilityHint("Shows every muscle and what worked it")
            if let line = dueLine { Text(line).foregroundStyle(Color.quiet).padding(.top, -10) }
            if log.settings.bodyType == nil {
                Text("Which body should the map show? It is saved to your account.").foregroundStyle(Color.quiet)
                HStack {
                    Button("Male") { Task { await model.setBodyType("male") } }
                    Button("Female") { Task { await model.setBodyType("female") } }
                }
                .buttonStyle(.bordered)
            }
            Button { model.todayPath.append(.muscles) } label: {
                let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 16)) : AnyLayout(HStackLayout(spacing: 20))
                layout {
                    if let type = log.settings.bodyType {
                        HStack(spacing: 12) { ForEach([true, false], id: \.self) { BodyMap(isMale: type == "male", isFront: $0, work: due.week) { _ in } } }
                            .frame(height: 210).allowsHitTesting(false).accessibilityHidden(true)
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        let worked = due.week.ranked.prefix(3)
                        if worked.isEmpty { Text(log.entries.isEmpty && log.results.isEmpty && log.runs.isEmpty ? "Log a lift to see it on your body" : "Nothing in the last 7 days").font(.headline) }
                        else { Text("Last 7 days").font(.subheadline).foregroundStyle(Color.quiet) }
                        ForEach(worked) { muscle in
                            let sets = ((due.week.sets[muscle] ?? 0) * 10).rounded() / 10
                            VStack(alignment: .leading, spacing: 0) {
                                Text(shown(sets)).font(.board(.title)).monospacedDigit()
                                Text(sets == 1 ? "set for \(muscle.name.lowercased())" : "sets for \(muscle.name.lowercased())").font(.subheadline).foregroundStyle(Color.quiet) // two keys
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(.rect)
                .accessibilityElement(children: .combine)
            }
        }
        .buttonStyle(.plain)
    }
}

extension HomeMuscles {
    /// "Lats and biceps are due. Pull day works both." Two at most: it says why this session, and is not a list of what you missed (klift ADR 0067).
    private var dueLine: String? {
        let named = Array(due.muscles.prefix(2))
        guard !named.isEmpty, model.openSession == nil else { return nil }
        let names = listed(named.map { $0.name.lowercased() }).firstUppercased
        // English only has to agree: the English key of one muscle says whether its name is a plural
        let line = named.count == 1 && !named[0].rawValue.hasSuffix("s") ? String(localized: "\(names) is due.") : String(localized: "\(names) are due.")
        guard case .suggestion(let suggestion) = log.firstCard(due, now: model.now, wentOn: model.wentOn, touched: model.touched), Set(named).isSubset(of: suggestion.works) else { return line }
        return line + " " + (named.count == 1 ? String(localized: "\(suggestion.name) works them.") : String(localized: "\(suggestion.name) works both."))
    }
}

/// A plan on another day: its date as on a calendar page, then what it is.
struct ComingUpRow: View {
    @Environment(AppModel.self) private var model
    let workout: PlannedWorkout
    let log: Log

    var body: some View {
        let plan = workout.body, date = calendarDate(plan.plannedOn) ?? .now, left = workout.daysLeft(now: model.now), routine = plan.routineId.flatMap { id in log.routines.first { $0.id == id } }
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 0) {
                Text(date.formatted(.dateTime.day())).font(.board(.title)).monospacedDigit()
                Text(date.formatted(left < 7 ? .dateTime.weekday(.abbreviated) : .dateTime.month(.abbreviated))).font(.footnote).foregroundStyle(Color.quiet)
            }
            .frame(minWidth: 40, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(plan.name).fontWeight(.semibold)
                Text([plan.runKind == .race ? String(localized: "In \(counted(left, .day))") : "", routine.map(log.contents) ?? "", plan.pace ?? "", plan.stepText, plan.shownNotes].filter { !$0.isEmpty }.prefix(2).joined(separator: ". ")).font(.subheadline).foregroundStyle(Color.quiet).lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Menu {
                if plan.kind == .run { Button("Log this run", systemImage: "figure.run") { model.runDraft = RunDraft(doing: workout, today: calendarDay(.now), races: model.raceList) } }
                else if plan.kind == .other, !plan.isStretching { Button("Log it", systemImage: "square.and.pencil") { model.activityDraft = ActivityDraft(doing: workout, today: calendarDay(.now)) } }
                PlanOptions(workout: workout) { model.changingPlan = workout }
            } label: {
                Image(systemName: "ellipsis").fontWeight(.semibold).foregroundStyle(Color.quiet).frame(width: 44, height: 44).contentShape(.rect)
            }
            .menuStyle(.button).buttonStyle(.plain)
            .accessibilityLabel("Options for \(plan.name)")
            .disabled(model.isBusy)
            .padding(.trailing, -10)
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(dayText(plan.plannedOn)): \(plan.name)")
    }
}

/// The newest record, on the platform again, with what was on the bar.
struct HomeRecord: View {
    @Environment(AppModel.self) private var model
    @AppStorage("bar") private var bar = 20.0
    let log: Log

    var body: some View {
        if let record = log.latestRecord {
            let exercise = record.entry.exercise
            Button { model.todayPath.append(.records(exercise.id)) } label: {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(alignment: .bottom) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Latest record, \(dayText(record.entry.performedOn))").font(.subheadline).foregroundStyle(Color.quietOnDark)
                            Text(exercise.shownName).font(.homeTitle)
                        }
                        Spacer(minLength: 8)
                        HStack(alignment: .lastTextBaseline, spacing: 6) {
                            BigNumber(shown(record.set.weightKg), size: 64).alignmentGuide(.lastTextBaseline) { $0[.bottom] }.fixedSize()
                            Text("kg × \(exercise.times(record.set.reps))").font(.callout).foregroundStyle(Color.quietOnDark).fixedSize()
                        }
                    }
                    if exercise.isBarbell, let load = PlateLoad(total: record.set.weightKg, bar: bar) { BarView(plates: load.plates) }
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 20).padding(.vertical, 24)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.rubber)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .environment(\.colorScheme, .dark)
        }
    }
}
