import KliftKit
import SwiftUI

/// A week of runs on the dark top, Monday to Sunday: each run stands as high as it is long (#152). Filled is done, outlined is planned, red is today. Hold a planned
/// run and drag it to another day; a tap on a day shows it under the week, where "…" moves it too.
struct RunWeekView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var number = 0
    @State private var picked: String?
    @State private var drag: Drag?
    @State private var size = CGSize.zero
    let log: Log
    /// An iPhone SE.
    let isShort: Bool
    let onPlan: (String) -> Void

    private struct Drag: Equatable {
        let workout: PlannedWorkout
        var place: CGPoint
    }
    private static let space = "run week"
    /// The shortest run has room for its number and your finger.
    private static let least = 36.0

    var body: some View {
        let week = RunWeek(log, week: number, now: model.now, moving: model.moving), target = drag.flatMap { day(at: $0.place, in: week) }
        let goal = target.flatMap { target in drag.flatMap { log.canMove($0.workout, to: target, now: model.now) ? target : nil } }
        let shown = picked ?? week.firstDay(now: model.now)
        VStack(alignment: .leading, spacing: 0) {
            heading(week)
            figure(week).padding(.top, isShort ? 2 : 8)
            HStack(alignment: .bottom, spacing: 0) { ForEach(week.days) { column($0, in: week, isShown: $0.day == shown, isTarget: $0.day == goal) } }
                .coordinateSpace(.named(Self.space))
                .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
                .overlay(alignment: .topLeading) {
                    if let drag {
                        let metres = drag.workout.body.distanceM, height = week.height(metres, in: room, least: Self.least)
                        RunBar(metres: metres, look: .lifted, height: height, yours: model.me.colour)
                            .frame(width: columnWidth - 6).position(x: min(max(drag.place.x, columnWidth / 2), size.width - columnWidth / 2), y: min(max(drag.place.y, 20), size.height - 20))
                            .accessibilityHidden(true)
                    }
                }
                .dynamicTypeSize(...DynamicTypeSize.xLarge) // seven next to each other. The card under them has every size
                .padding(.top, isShort ? 14 : 24)
            card(week, shown).padding(.top, isShort ? 12 : 18)
            if week.days.contains(where: { !$0.plans.isEmpty }) {
                Text("Hold a planned run and drag it to another day.").font(.footnote).foregroundStyle(Color.quiet).accessibilityHidden(true).padding(.top, 12)
            }
        }
        .sensoryFeedback(.impact, trigger: drag?.workout.id) { $1 != nil }
        .sensoryFeedback(.selection, trigger: goal) { $1 != nil }
    }

    private var room: Double { isShort ? 104 : 160 }
    private var columnWidth: CGFloat { max(0, size.width / 7) }

    private func day(at place: CGPoint, in week: RunWeek) -> String? {
        guard size.width > 0, (-40...size.height + 40).contains(place.y) else { return nil } // dropped outside the week: nothing happens
        return week.days[min(6, max(0, Int(place.x / size.width * 7)))].day
    }

    private func heading(_ week: RunWeek) -> some View {
        let moved = model.moved.flatMap { $0.isDragged ? $0 : nil }
        return HStack {
            Text(number == 0 ? String(localized: "This week") : number == 1 ? String(localized: "Next week") : number == -1 ? String(localized: "Last week") : dates(week))
                .font(.homeTitle).accessibilityAddTraits(.isHeader)
                .opacity(moved == nil ? 1 : 0).accessibilityHidden(moved != nil)
                .frame(maxWidth: .infinity, alignment: .leading)
                // In its place, so that no day moves, and in view on the smallest iPhone
                .overlay(alignment: .leading) { if let moved { MovedLine(moved: moved, isShort: true) } }
            step(String(localized: "Earlier week"), "chevron.left", -1).disabled(number <= log.firstWeek(now: model.now))
            step(String(localized: "Later week"), "chevron.right", 1).disabled(number >= log.lastWeek(now: model.now)).padding(.trailing, -12)
        }
    }

    private func dates(_ week: RunWeek) -> String { "\(shortDay(week.days[0].day)) – \(shortDay(week.days[6].day))" }

    private func step(_ label: String, _ symbol: String, _ by: Int) -> some View {
        Button(label, systemImage: symbol) { (number, picked) = (number + by, nil) }
            .labelStyle(.iconOnly).font(.body.weight(.semibold)).buttonStyle(.borderless).frame(width: 44, height: 44).contentShape(.rect)
    }

    /// The km you ran, large, next to what the week comes to. Of a week that is still to come, what is planned.
    private func figure(_ week: RunWeek) -> some View {
        let isAhead = number > 0, big = oneDecimal(isAhead ? week.toDoM : week.doneM)
        let unit = isAhead ? String(localized: "km planned") : week.toDoM > 0 ? String(localized: "of \(oneDecimal(week.doneM + week.toDoM)) km") : "km"
        let detail = switch number {
        case 0: String(localized: "\(oneDecimal(RunWeek(log, week: -1, now: model.now).doneM)) km last week")
        case 1, -1: dates(week)
        default: isAhead ? String(localized: "In \(number) weeks") : String(localized: "\(-number) weeks ago")
        }
        let isLarge = textSize.isAccessibilitySize
        let layout = isLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(alignment: .bottom, spacing: 12))
        return layout {
            BigNumber(big, size: isShort || isLarge ? 76 : 104)
            VStack(alignment: .leading, spacing: 2) {
                Text(unit).font(.title3.weight(.semibold))
                Text(detail).font(.subheadline).foregroundStyle(Color.quiet)
            }
            .lineLimit(isLarge ? nil : 1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(number == 0 ? String(localized: "\(big) \(unit) this week, \(detail)") : "\(big) \(unit), \(detail)")
    }

    private func column(_ day: RunWeek.Day, in week: RunWeek, isShown: Bool, isTarget: Bool) -> some View {
        let date = calendarDate(day.day) ?? .now, today = calendarDay(model.now), isToday = day.day == today
        return VStack(spacing: 0) {
            VStack(spacing: 3) {
                ForEach(day.plans) { bar($0, in: week, look: day.day < today ? .missed : isToday ? .today : .planned) }
                ForEach(day.runs) { RunBar(metres: $0.distanceM, look: .done, height: week.height($0.distanceM, in: room, least: Self.least), yours: model.me.colour).accessibilityHidden(true) }
            }
            .padding(.horizontal, 3)
            .frame(minHeight: room, alignment: .bottom)
            Rectangle().fill(isToday ? Color.kliftRed : .floor).frame(height: 4)
            VStack(spacing: 2) {
                Text("\(date.formatted(.dateTime.weekday(.narrow))) \(date.formatted(.dateTime.day()))").font(.footnote.weight(isToday ? .bold : .medium)).monospacedDigit()
                Text(day.label.isEmpty ? " " : day.label).font(.system(.caption, weight: .medium).width(.condensed))
            }
            .lineLimit(1).minimumScaleFactor(0.7)
            .foregroundStyle(isToday || isShown ? Color.white : .quietOnDark)
            .padding(.horizontal, 2).padding(.vertical, 7)
            .frame(maxWidth: .infinity)
            .background { if isShown { RoundedRectangle(cornerRadius: 8).fill(.white.opacity(0.12)).padding(.top, 2) } }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spoken(day, date, isToday))
            .accessibilityAddTraits(isShown ? [.isButton, .isSelected] : .isButton)
        }
        .frame(maxWidth: .infinity)
        .background { if isTarget { RoundedRectangle(cornerRadius: 10).fill(.white.opacity(0.18)) } }
        .contentShape(.rect)
        .onTapGesture { picked = day.day }
    }

    private func bar(_ plan: PlannedWorkout, in week: RunWeek, look: RunBar.Look) -> some View {
        RunBar(metres: plan.body.distanceM, look: look, height: week.height(plan.body.distanceM, in: room, least: Self.least), yours: model.me.colour)
            .opacity(drag?.workout.id == plan.id ? 0.25 : model.moving[plan.id] != nil ? 0.6 : 1)
            .gesture(HoldAndDrag(space: Self.space) { place in
                drag = Drag(workout: plan, place: place)
            } onEnd: { place in
                drag = nil
                guard let place, let day = day(at: place, in: RunWeek(log, week: number, now: model.now)), log.canMove(plan, to: day, now: model.now) else { return }
                picked = day
                Task { await model.move(plan, to: day, isDragged: true) }
            })
            .accessibilityElement()
            .accessibilityLabel("\(plan.body.name), \(look == .missed ? String(localized: "missed") : String(localized: "planned")), \(dayText(plan.body.plannedOn))")
            .accessibilityHint("Actions move it to another day")
            .accessibilityActions {
                ForEach(log.daysToMove(plan, now: model.now), id: \.self) { day in Button("Move to \(nearDay(day))") { Task { await model.move(plan, to: day) } } }
            }
    }

    private func spoken(_ day: RunWeek.Day, _ date: Date, _ isToday: Bool) -> String {
        let done = day.runs.map { "\($0.name) \(kilometres($0.distanceM))" }
        return [date.formatted(.dateTime.weekday(.wide).day().month(.wide)), isToday ? String(localized: "today") : nil, done.isEmpty ? nil : String(localized: "done: \(done.joined(separator: ", "))")].compactMap(\.self).joined(separator: ", ")
    }

    // MARK: The day under it

    /// What is on the day you chose, or on the one to start with. Of a week with nothing, how to plan something.
    @ViewBuilder private func card(_ week: RunWeek, _ shown: String?) -> some View {
        let today = calendarDay(model.now)
        if let day = week.days.first(where: { $0.day == shown }) {
            VStack(alignment: .leading, spacing: 16) {
                ForEach(day.plans) { PlannedRunCard(workout: $0, hasButton: day.day == today && $0.id == day.plans.first?.id, isMissed: day.day < today) }
                ForEach(day.runs) { RunRow(run: $0, title: $0.name, day: dayText(day.day)).buttonStyle(.plain) }
                if day.runs.isEmpty, day.plans.isEmpty {
                    Text("\(dayText(day.day)): no run").foregroundStyle(Color.quiet)
                    if day.day >= today { Button("Plan a run \(onDay(day.day))", systemImage: "calendar.badge.plus") { onPlan(day.day) }.buttonStyle(ChipButton()) }
                }
                if picked != nil, log.canAddLifting(on: day.day, now: model.now) { // only for a day you chose: the card is for the run
                    Button("Add lifting \(onDay(day.day))", systemImage: "dumbbell") { model.liftingDay = LiftingDay(day.day) }.buttonStyle(ChipButton()).disabled(model.isBusy)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.mat, in: .rect(cornerRadius: 18))
        } else if number >= 0 {
            Button("Plan a run", systemImage: "calendar.badge.plus") { onPlan(number == 0 ? today : week.days[0].day) }.buttonStyle(ChipButton())
        }
    }
}

/// A planned run of the chosen day, with how it is built.
private struct PlannedRunCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var textSize
    let workout: PlannedWorkout
    /// The red one, for the first run of today: a screen has one.
    let hasButton, isMissed: Bool

    var body: some View {
        let plan = workout.body, parts = plan.runParts
        let about: [String] = [plan.runKind == .race && !plan.title.isEmpty ? plan.distanceM.map(distanceName) ?? "" : "", plan.pace ?? "", plan.stepText, plan.shownNotes]
        let details = about.filter { !$0.isEmpty }.joined(separator: " · ")
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(isMissed ? String(localized: "Missed, \(dayText(plan.plannedOn)): \(plan.name)") : "\(dayText(plan.plannedOn)): \(plan.name)").font(.system(.title3, weight: .semibold).width(.condensed))
                    if !details.isEmpty { Text(details).font(.subheadline).foregroundStyle(Color.quiet) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                RunPlanMenu(workout: workout).padding(.top, -10).padding(.trailing, -12)
            }
            RouteChip(workout: workout)
            let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(alignment: .bottom, spacing: 16))
            layout {
                if !parts.isEmpty {
                    VStack(spacing: 0) {
                        RunParts(parts: parts, height: 40)
                        Rectangle().fill(Color(hex: 0x4a505a)).frame(height: 3)
                    }
                    .accessibilityHidden(true)
                }
                if hasButton {
                    Button { model.runDraft = RunDraft(doing: workout, today: calendarDay(.now), races: model.raceList) } label: { Text("Log run").fontWeight(.semibold).padding(.horizontal, 4) }
                        .mainAction().buttonBorderShape(.capsule).fixedSize().disabled(model.isBusy)
                        .accessibilityLabel("Log this run")
                }
            }
        }
    }
}

/// A run in the week, with how far it is.
private struct RunBar: View {
    enum Look { case done, planned, today, missed, lifted }
    let metres: Int?
    let look: Look
    let height: Double
    let yours: YourColour

    var body: some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: 7, topTrailingRadius: 7)
        let fill: Color = switch look { case .done: yours.color; case .lifted: .white; default: .mat }
        let ink: Color = switch look { case .done: yours.ink; case .lifted: .rubber; case .missed: .quietOnDark; default: .white }
        Text(metres.map(oneDecimal) ?? "–").font(.system(.title3, weight: .semibold).width(.condensed)).monospacedDigit()
            .lineLimit(1).minimumScaleFactor(0.6)
            .foregroundStyle(ink)
            .padding(.horizontal, 3).padding(.top, 6)
            .frame(maxWidth: .infinity)
            .frame(height: height, alignment: .top)
            .background { shape.fill(fill) }
            .overlay {
                switch look {
                case .done, .lifted: EmptyView()
                case .today: shape.strokeBorder(Color.kliftRed, lineWidth: 3)
                case .planned: shape.strokeBorder(Color.quietOnDark, lineWidth: 2)
                case .missed: shape.strokeBorder(Color.quietOnDark, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                }
            }
            .scaleEffect(look == .lifted ? 1.08 : 1)
            .shadow(color: .black.opacity(look == .lifted ? 0.5 : 0), radius: 8, y: 4)
            .contentShape(shape)
    }
}

/// Hold, then drag. UIKit's own, because the page has to scroll when a finger that starts on a run moves at once.
private struct HoldAndDrag: UIGestureRecognizerRepresentable {
    let space: String
    let onMove: (CGPoint) -> Void
    /// Nil when it was broken off, by a call for example.
    let onEnd: (CGPoint?) -> Void

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let hold = UILongPressGestureRecognizer()
        hold.minimumPressDuration = 0.2
        return hold
    }

    func handleUIGestureRecognizerAction(_ hold: UILongPressGestureRecognizer, context: Context) {
        let place = context.converter.location(in: .named(space))
        switch hold.state {
        case .began, .changed: onMove(place)
        case .ended: onEnd(place)
        case .cancelled, .failed: onEnd(nil)
        default: break
        }
    }
}

/// One decimal is enough here: 27.4
func oneDecimal(_ metres: Int) -> String { shown((Double(metres) / 100).rounded() / 10) }

/// "today", "tomorrow", or "Monday 28 December".
func nearDay(_ day: String) -> String {
    if day == calendarDay(.now) { return String(localized: "today") }
    if day == calendarDay(.now, addingDays: 1) { return String(localized: "tomorrow") }
    return calendarDate(day)?.formatted(.dateTime.weekday(.wide).day().month(.wide)) ?? day
}

/// "today", "tomorrow" or "on Wednesday", for a day in view.
private func onDay(_ day: String) -> String {
    if day == calendarDay(.now) || day == calendarDay(.now, addingDays: 1) { return nearDay(day) }
    return String(localized: "on \(calendarDate(day)?.formatted(.dateTime.weekday(.wide)) ?? day)")
}

/// Says where a plan went, with a way back, above the tab bar. It goes away by itself. After dragging, it is in the heading of the week.
struct MovedNote: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let moved = model.moved, !moved.isDragged {
            MovedLine(moved: moved)
                .padding(.horizontal, 16).padding(.vertical, 4)
                .background(.regularMaterial, in: .rect(cornerRadius: 16))
                .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(Color.quiet.opacity(0.3)) }
                .padding(.horizontal, 16).padding(.bottom, 8)
                .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}

private struct MovedLine: View {
    @Environment(AppModel.self) private var model
    let moved: MovedPlan
    /// Without its name: it is in view.
    var isShort = false

    var body: some View {
        let text = isShort ? String(localized: "Moved to \(nearDay(moved.day))") : String(localized: "Moved to \(nearDay(moved.day)): \(moved.name)")
        // the day a run left is free now, perhaps for lifting (klift-ios #127)
        let canAdd = moved.kind == .run && model.log?.canAddLifting(on: moved.from, now: model.now) == true
        HStack(spacing: isShort ? 4 : 12) {
            Text(text).font(.subheadline.weight(.medium)).minimumScaleFactor(0.8).frame(maxWidth: .infinity, alignment: .leading)
            if canAdd {
                // in the heading of the week there is room for a dumbbell only
                Button { model.liftingDay = LiftingDay(moved.from) } label: {
                    if isShort { Image(systemName: "dumbbell") } else { Text("Add lifting") }
                }
                .font(.subheadline.weight(.bold)).buttonStyle(.borderless).frame(minWidth: 44, minHeight: 44).contentShape(.rect)
                .accessibilityLabel("Add lifting")
            }
            Button("Undo") { Task { await model.undoMove() } }.font(.subheadline.weight(.bold)).buttonStyle(.borderless).frame(minWidth: 44, minHeight: 44)
        }
        .task(id: moved) {
            AccessibilityNotification.Announcement(text).post()
            try? await Task.sleep(for: .seconds(canAdd ? 10 : 6))
            if !Task.isCancelled { withAnimation { model.moved = nil } }
        }
    }
}
