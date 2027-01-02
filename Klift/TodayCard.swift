import KliftKit
import SwiftUI

/// The top of Today: what to do now, as large as it gets, with one red button (klift ADR 0037, 0067). `Log.firstCard` decides what it is. The lifter says
/// it too: the bar is on the floor when it is still to do, and in their hands when it is done.
struct TodayCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var textSize
    @ScaledMetric(relativeTo: .largeTitle) private var titleSize = 46.0
    @State private var isDeleting = false
    let log: Log
    let due: DueMuscles
    /// A small screen: a smaller lifter, so the button stays in view.
    let isShort: Bool
    let onCheckIn: (PlannedWorkout) -> Void
    let onEnd: () -> Void
    let onEmptySession: () -> Void
    let onPastSession: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            switch card {
            case .open(let session): open(session)
            case .forgotten(let session, let forgotten):
                let isEmpty = log.entries(in: session.id).isEmpty && log.results(in: session.id).isEmpty
                heading(String(localized: "Still training?"), forgotten.reason(session, isEmpty: isEmpty, now: model.now))
                figure(.pull).frame(maxWidth: .infinity, alignment: .trailing)
                Floor()
                ForgottenButtons(session: session, forgotten: forgotten, isEmpty: isEmpty, onFinish: { model.finish(session, at: $0) }, onEdit: onEnd, onDelete: { isDeleting = true }).padding(.horizontal, 20).padding(.top, 16)
            case .planned(let plan): if plan.body.kind == .run { run(plan) } else if plan.body.isStretching { stretching(plan) } else { gym(plan) }
            case .suggestion(let suggestion):
                lift(suggestion.name, log.plan(of: suggestion), minutes: log.lastMinutes(named: suggestion.name))
                buttons(String(localized: "Start"), String(localized: "Start \(suggestion.name)")) { await model.start(suggestion) }
            case .done(let sessions, let runs, let others): done(sessions, runs, others)
            case .empty:
                heading(String(localized: "Start a session"), String(localized: "What you log here fills your week, your records and the muscle map."))
                stage(number: nil, unit: "", notes: [], pose: .floor)
                buttons(String(localized: "Start session"), String(localized: "Start session")) { onEmptySession() }
            }
        }
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .disabled(model.isBusy)
        .modifier(DeleteSessionAlert(session: model.openSession, isPresented: $isDeleting))
    }

    // MARK: What it can be

    @ViewBuilder private func open(_ session: TrainingSession) -> some View {
        let progress = model.sheet.flatMap { $0.sessionId == session.id ? $0.progress : nil } ?? log.progress(of: session, steps: model.steps(of: session.id))
        heading(session.name, progress.planned > 0 ? String(localized: "\(progress.done) of \(counted(progress.planned, .set)) done") : String(localized: "Nothing logged yet"))
        if let started = session.startedAt {
            SessionClock(started: started).font(.system(size: numberSize, weight: .semibold).width(.condensed)).minimumScaleFactor(0.4).fixedSize(horizontal: false, vertical: true)
                .frame(height: numberSize * 0.73).padding(.horizontal, 20).padding(.top, numberGap)
        }
        stage(number: nil, unit: "", notes: [String(localized: "Since \(clockTime(session.startedAt ?? .now))")], pose: .pull, height: figureSize)
        buttons(String(localized: "Continue"), session.title.isEmpty ? String(localized: "Continue session") : String(localized: "Continue \(session.title)")) { model.show(session.id) }
    }

    @ViewBuilder private func gym(_ plan: PlannedWorkout) -> some View {
        let routine = plan.body.routineId.flatMap { id in log.routines.first { $0.id == id } }, notes = plan.body.shownNotes
        if let routine {
            lift(plan.body.name, log.plan(of: routine), minutes: log.lastMinutes(named: routine.name), notes)
            buttons(String(localized: "Start"), String(localized: "Start \(routine.name)"), plan) { await model.start(routine) }
        } else {
            heading(plan.body.name, [String(localized: "Planned for today"), notes].filter { !$0.isEmpty }.joined(separator: ". "))
            if plan.body.kind == .wod {
                stage(number: nil, unit: "", notes: [], pose: .hang)
                // A class often starts with strength: that needs a session, and the WOD can go in it too (#121)
                buttons(String(localized: "Log WOD"), String(localized: "Log WOD"), plan, orSession: plan.body.apiName) { model.wodDraft = WodDraft(session: nil, today: calendarDay(.now)) }
            } else if plan.body.kind == .other {
                Image(systemName: plan.body.symbol).font(.system(size: figureSize * 0.7)).foregroundStyle(model.me.colour.color).accessibilityHidden(true)
                    .frame(maxWidth: .infinity).frame(height: figureSize * 1.2)
                Floor()
                buttons(String(localized: "Log it"), String(localized: "Log \(plan.body.name)"), plan) { model.activityDraft = ActivityDraft(doing: plan, today: calendarDay(.now)) }
            } else {
                stage(number: nil, unit: "", notes: [], pose: .floor)
                buttons(String(localized: "Start"), String(localized: "Start \(plan.body.name)"), plan) { await model.startSession(title: plan.body.apiName) }
            }
        }
    }

    @ViewBuilder private func run(_ plan: PlannedWorkout) -> some View {
        let body = plan.body, race = log.nextRace(now: model.now), parts = body.runParts
        let left = race.map { $0.daysLeft(now: model.now) } ?? 0
        heading(body.title.isEmpty ? body.runKind?.name ?? String(localized: "todayCard.run", defaultValue: "Run") : body.name, race.flatMap { left > 0 ? String(localized: "\($0.body.raceName) in \(counted(left, .day))") : nil } ?? String(localized: "Planned for today"))
        if let distance = body.distanceM {
            HStack(alignment: .lastTextBaseline, spacing: 10) {
                BigNumber(shown(Double(distance) / 1000), size: isShort || textSize.isAccessibilitySize ? 100 : 168).alignmentGuide(.lastTextBaseline) { $0[.bottom] }
                Text("km").font(.system(size: 44, weight: .semibold).width(.condensed))
            }
            .padding(.horizontal, 20).padding(.top, numberGap)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(kilometres(distance))
        }
        let details = [body.pace ?? "", body.stepText, body.shownNotes].filter { !$0.isEmpty }
        if !details.isEmpty { VStack(alignment: .leading, spacing: 4) { ForEach(details, id: \.self) { Text($0) } }.font(.callout).padding(.horizontal, 20).padding(.top, 20) }
        if !parts.isEmpty { RunParts(parts: parts, height: isShort ? 44 : 74).padding(.horizontal, 20).padding(.top, 16) }
        Floor()
        buttons(String(localized: "Log this run"), String(localized: "Log this run"), plan) { model.runDraft = RunDraft(doing: plan, today: calendarDay(.now), races: model.raceList) }
        if !model.checkedIn.has(plan) { CheckInButton { onCheckIn(plan) }.font(.subheadline.weight(.semibold)).buttonStyle(.plain).frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect).padding(.top, 4) }
    }

    /// How long, and the last stretch of the session on the floor.
    @ViewBuilder private func stretching(_ plan: PlannedWorkout) -> some View {
        let session = log.stretchToStart(now: model.now)
        heading(String(localized: "Stretching"), [session.name, plan.body.shownNotes].filter { !$0.isEmpty }.joined(separator: ". "))
        HStack(alignment: .bottom, spacing: 8) {
            HStack(alignment: .lastTextBaseline, spacing: 10) {
                BigNumber(String(session.minutes), size: numberSize).alignmentGuide(.lastTextBaseline) { $0[.bottom] }.fixedSize()
                Text("min").font(.system(size: isShort ? 30 : 44, weight: .semibold).width(.condensed))
            }
            .padding(.bottom, isShort ? 12 : 22)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(session.minutes) minutes")
            Spacer(minLength: 0)
            if !isLarge, let last = session.stretches.last { StretchPicture(last.id, suit: model.me.colour.color).frame(maxWidth: 190, maxHeight: figureSize) }
        }
        .padding(.horizontal, 20).padding(.top, numberGap)
        .overlay(alignment: .bottom) { Floor().offset(y: 6) }
        .padding(.bottom, 6)
        buttons(String(localized: "Start"), String(localized: "Start stretching"), plan) { model.startStretching(session) }
    }

    @ViewBuilder private func done(_ sessions: [TrainingSession], _ runs: [Run], _ others: [Activity]) -> some View {
        let summary = sessions.first.flatMap { SessionSummary($0.id, in: log) }, record = summary?.records.first, top = sessions.first.flatMap(heaviest)
        heading(String(localized: "\(sessions.first?.name ?? runs.first?.name ?? others.first?.name ?? String(localized: "Training")) done"), facts(summary, runs.first, others.first))
        if let record { ThreeLights(size: 30).padding(.horizontal, 20).padding(.top, 14); stage(number: record.big, unit: record.unit, notes: [record.title, record.since], pose: .stand, isDone: true) }
        else if let top { let (exercise, set) = top; stage(number: shown(set.weightKg), unit: String(localized: "kg × \(exercise.times(set.reps))"), notes: [exercise.shownName], pose: .stand, isDone: true) }
        else if let run = runs.first { stage(number: shown((Double(run.distanceM) / 100).rounded() / 10), unit: "km", notes: [], pose: nil, isDone: true) }
        else { stage(number: nil, unit: "", notes: [], pose: .stand) }
        HStack(spacing: 10) {
            Button("Look back") {
                if let session = sessions.first { model.todayPath.append(.session(session.id)) } else if let run = runs.first { model.runDraft = RunDraft(editing: run) }
                else if let other = others.first { model.activityDraft = ActivityDraft(editing: other) }
            }
            .buttonStyle(QuietButton(height: 56))
            if let record { ShareRecord(record: record) { Label("Share", systemImage: "square.and.arrow.up") }.buttonStyle(QuietButton(height: 56)) }
            more(nil, isRound: true)
        }
        .padding(.horizontal, 20).padding(.top, 16)
    }

    /// "46 min, 9 sets"
    private func facts(_ summary: SessionSummary?, _ run: Run?, _ other: Activity?) -> String {
        var facts: [String] = []
        if let summary {
            if let minutes = summary.session.minutes { facts.append(duration(minutes)) }
            if summary.sets > 0 { facts.append(counted(summary.sets, .set)) }
            if summary.wods > 0 { facts.append(counted(summary.wods, .wod)) }
        } else if let run { facts = [clock(run.durationS), run.pace] } else if let seconds = other?.durationS { facts = [duration(seconds / 60)] }
        return facts.joined(separator: ", ")
    }

    /// The heaviest set of a session, for a day without a record.
    private func heaviest(_ session: TrainingSession) -> (exercise: Exercise, set: LiftSet)? {
        var top: (exercise: Exercise, set: LiftSet)?
        for entry in log.entries(in: session.id) {
            for set in entry.sets where !set.isWarmup && set.weightKg > top?.set.weightKg ?? 0 { top = (entry.exercise, set) }
        }
        return top
    }

    // MARK: Parts

    private var isLarge: Bool { textSize.isAccessibilitySize }
    private var numberSize: CGFloat { isLarge ? 88 : isShort ? 104 : 148 }
    private var numberGap: CGFloat { isShort ? 14 : 22 }
    private var figureSize: CGFloat { isShort ? 118 : 178 }

    /// The first lift with its weight, and the lifter with the bar still on the floor.
    @ViewBuilder private func lift(_ name: String, _ items: [PlanItem], minutes: Int?, _ notes: String = "") -> some View {
        let lines = log.preview(items, now: model.now), main = lines.main, names = lines.names
        let rest = [minutes.map { String(localized: "\(duration($0)) last time.") } ?? "", notes].filter { !$0.isEmpty }
        heading(name, names.isEmpty || rest.isEmpty ? names + rest.joined(separator: " ") : names + ". " + rest.joined(separator: " "))
        if let main, let exercise = main.exercise {
            let step = main.step.map { step in main.lastDay.map { String(localized: "\(step.words) than \(agoText($0, now: model.now))") } ?? String(localized: "\(step.words) than last time") }
            stage(number: main.weight > 0 ? shown(main.weight) : String(main.reps), unit: main.weight > 0 ? String(localized: "kg × \(exercise.times(main.reps))") : exercise.countName,
                  notes: ["\(main.name), \(counted(main.sets, .set))", step ?? ""], pose: LifterPose(toDo: exercise), drawing: exercise)
        } else { stage(number: nil, unit: "", notes: [], pose: lines.isEmpty ? .floor : .hang) }
    }

    private func heading(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: isShort ? 2 : 4) {
            Text(title).font(.system(size: isShort ? titleSize * 0.8 : titleSize, weight: .semibold).width(.condensed)).lineLimit(2).minimumScaleFactor(0.6).accessibilityAddTraits(.isHeader)
            if !detail.isEmpty { Text(detail).font(.callout).foregroundStyle(Color.quietOnDark).lineLimit(isLarge ? nil : 3) }
        }
        .padding(.horizontal, 20)
    }

    @ViewBuilder private func figure(_ pose: LifterPose, _ height: CGFloat? = nil) -> some View {
        if !isLarge { Lifter(pose: pose, suit: model.me.colour.color).frame(height: height ?? figureSize) }
    }

    /// The number, and under it what it means, next to the lifter on the floor. When it is done the lifter stands next to all of it.
    /// `drawing`: for an exercise the lifter can't show, one without a barbell, its own drawing stands there.
    private func stage(number: String?, unit: String, notes: [String], pose: LifterPose?, isDone: Bool = false, height: CGFloat? = nil, drawing: Exercise? = nil) -> some View {
        let picture = drawing.flatMap { $0.isBarbell || $0.hangs || $0.custom ? nil : Drawings.shared.pictures[$0.name] } // data
        return VStack(alignment: .leading, spacing: 0) {
            let isTall = isDone && pose != nil && !isLarge
            if let number, !isTall { BigNumber(number, size: numberSize).padding(.leading, -numberSize * 0.03).padding(.top, numberGap) }
            HStack(alignment: .bottom, spacing: 8) {
                VStack(alignment: .leading, spacing: 8) {
                    if let number, isTall { BigNumber(number, size: isShort ? 84 : 116).padding(.bottom, 6) }
                    if !unit.isEmpty { Text(unit).font(.system(size: isShort ? 30 : 38, weight: .semibold).width(.condensed)).lineLimit(1).minimumScaleFactor(0.6) }
                    let lines = notes.filter { !$0.isEmpty }
                    if !lines.isEmpty { VStack(alignment: .leading, spacing: 2) { ForEach(lines, id: \.self) { Text($0) } }.font(.callout.weight(.medium)).lineLimit(isLarge ? nil : 3).fixedSize(horizontal: false, vertical: true) }
                }
                .padding(.bottom, isShort ? 12 : 22).padding(.top, 14)
                Spacer(minLength: 0)
                if let picture {
                    if !isLarge { Image(uiImage: picture).resizable().scaledToFit().frame(maxWidth: 190, maxHeight: figureSize).accessibilityHidden(true) }
                } else if let pose {
                    figure(pose, isTall ? (isShort ? 190 : 292) : height ?? (number == nil ? figureSize * 1.3 : figureSize))
                }
            }
            .frame(minHeight: isShort ? 0 : 120)
        }
        .padding(.horizontal, 20)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(([[number ?? "", unit].filter { !$0.isEmpty }.joined(separator: " ")] + notes).filter { !$0.isEmpty }.joined(separator: ", "))
        .accessibilityHidden(number == nil && unit.isEmpty && notes.allSatisfy(\.isEmpty))
        .overlay(alignment: .bottom) { Floor().offset(y: 6) }
        .padding(.bottom, 6)
    }

    private var card: FirstCard { log.firstCard(due, now: model.now, wentOn: model.wentOn, touched: model.touched) }

    /// The session on the card, when it isn't a routine yet (#90).
    private var toSave: TrainingSession? {
        switch card {
        case .suggestion(let suggestion): if case .session(let session) = suggestion.source, log.canBecomeRoutine(session.id) { session } else { nil }
        case .done(let sessions, _, _): sessions.first { log.canBecomeRoutine($0.id) }
        default: nil
        }
    }

    /// `orSession`: the name of a session you can start instead, next to the red button. With large text it goes under it. "Swap" is too wide next to two buttons.
    private func buttons(_ title: String, _ label: String, _ plan: PlannedWorkout? = nil, orSession session: String? = nil, _ action: @escaping () async -> Void) -> some View {
        let main = Button { Task { await action() } } label: { Text(title).font(.title3.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity, minHeight: 42) }
            .mainAction().buttonBorderShape(.capsule)
            .accessibilityLabel(label)
        let isStacked = session != nil && isLarge
        return VStack(spacing: 10) {
            if isStacked { main }
            HStack(spacing: 10) {
                if !isStacked { main }
                if let session { Button("Log session") { Task { await model.startSession(title: session) } }.buttonStyle(QuietButton(height: 56)) }
                more(plan, isRound: isLarge || session != nil)
            }
        }
        .padding(.horizontal, 20).padding(.top, 16)
    }

    /// Everything else you can start, and what you can do with the plan.
    private func more(_ plan: PlannedWorkout?, isRound: Bool) -> some View {
        Menu {
            if let plan { Section(plan.body.name) { PlanOptions(workout: plan, onCheckIn: { onCheckIn(plan) }) { model.changingPlan = plan } } }
            if let session = toSave { Section { Button("Save as routine", systemImage: "list.bullet.rectangle") { model.routineDraft = RoutineDraft(from: session, in: log) } } }
            Button("Empty session", systemImage: "plus", action: onEmptySession)
            if model.openSession == nil, !log.routineGroups.isEmpty { Button("Suggest a routine", systemImage: "list.bullet.rectangle") { model.isMakingRoutine = true } }
            if !log.routines.isEmpty {
                Section("Routines") { ForEach(log.routines) { routine in Button(routine.name) { Task { await model.start(routine) } } } }
            }
            let again = log.repeatable(at: .now, limit: 6)
            if !again.isEmpty {
                Section("Repeat") { ForEach(again) { session in Button("\(session.name), \(dayText(session.performedOn))") { Task { await model.repeatSession(session) } } } }
            }
            Button("Log only a WOD", systemImage: "stopwatch") { model.wodDraft = WodDraft(session: nil, today: calendarDay(.now)) }
            Button("Log an activity", systemImage: "figure.mixed.cardio") { model.activityDraft = ActivityDraft(today: calendarDay(.now)) }
            if log.knowsStretching { Button("Stretch", systemImage: "figure.flexibility") { model.todayPath.append(.stretching) } }
            Button("Add a past session", systemImage: "calendar", action: onPastSession)
        } label: {
            Group {
                if isRound { Image(systemName: "ellipsis").font(.title3.weight(.semibold)).frame(width: 56) } else { Label("Swap", systemImage: "arrow.left.arrow.right").font(.headline).lineLimit(1).padding(.horizontal, 20) }
            }
            .foregroundStyle(.white).frame(minHeight: 56).background(.white.opacity(0.14), in: .capsule).contentShape(.capsule)
        }
        .menuStyle(.button).buttonStyle(.plain)
        .accessibilityLabel(model.openSession == nil ? "Start something else" : "Start another session")
        .accessibilityInputLabels(["Swap", "Start something else"])
    }
}

/// The line the lifter stands on, from edge to edge.
struct Floor: View {
    var body: some View { Rectangle().fill(Color.floor).frame(height: 6).padding(.horizontal, -40).accessibilityHidden(true) }
}

extension NextStep {
    /// "2.5 kg more", "1 rep more" or "5 kg less"
    var words: String {
        switch change { case .up(let kg): String(localized: "\(shown(kg)) kg more"); case .rep: String(localized: "1 rep more"); case .down(let kg): String(localized: "\(shown(kg)) kg less") }
    }
}

/// "yesterday", "last Thursday" or "on 3 December": for after "than".
func agoText(_ day: String, now: Date) -> String {
    guard let date = calendarDate(day) else { return String(localized: "last time") }
    let days = daysBetween(day, calendarDay(now))
    return days == 1 ? String(localized: "yesterday") : (2...7).contains(days) ? String(localized: "last \(date.formatted(.dateTime.weekday(.wide)))") : days == 0 ? String(localized: "earlier today") : String(localized: "on \(date.formatted(.dateTime.day().month(.wide)))")
}

extension Celebration {
    /// "2.5 kg more than on 3 December". Empty when no one number says it, as for a WOD.
    var since: String {
        guard let oldDay, gain.hasPrefix("+") else { return gain.isEmpty ? "" : gain }
        let days = daysBetween(oldDay, day), when = days == 7 ? String(localized: "a week ago") : days < 7 ? String(localized: "last time") : String(localized: "on \(calendarDate(oldDay)?.formatted(.dateTime.day().month(.wide)) ?? oldDay)")
        return String(localized: "\(String(gain.dropFirst())) more than \(when)")
    }
}

/// How long the session has been going: 24:10, or 1:02:05.
struct SessionClock: View {
    let started: Date
    var body: some View { Text(started, style: .timer).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5).accessibilityLabel("Session time") }
}

/// A button on the dark platform that isn't the main one.
struct QuietButton: ButtonStyle {
    var height = 52.0
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.headline).lineLimit(2).minimumScaleFactor(0.7).foregroundStyle(.white.opacity(isEnabled ? 1 : 0.5)).frame(maxWidth: .infinity, minHeight: height).padding(.horizontal, 12)
            .background(.white.opacity(configuration.isPressed ? 0.24 : 0.12), in: .capsule).contentShape(.capsule)
    }
}

/// A small one, as wide as its words.
struct ChipButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.subheadline.weight(.semibold)).foregroundStyle(.white).padding(.horizontal, 16).frame(minHeight: 44).background(.white.opacity(configuration.isPressed ? 0.24 : 0.12), in: .capsule).contentShape(.capsule)
    }
}
