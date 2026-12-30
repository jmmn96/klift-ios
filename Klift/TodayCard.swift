import KliftKit
import SwiftUI

/// The first thing on Today: what to do now, with one red button (klift ADR 0037). `Log.firstCard` decides what it is.
struct TodayCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var textSize
    @AppStorage("bar") private var bar = 20.0
    @ScaledMetric(relativeTo: .largeTitle) private var bigSize = 56.0
    @State private var isDeleting = false
    let log: Log
    let due: DueMuscles
    /// A small screen: no bar, so the button stays in view.
    let isShort: Bool
    let onCheckIn: (PlannedWorkout) -> Void
    let onEnd: () -> Void
    let onEmptySession: () -> Void
    let onPastSession: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: isShort ? 12 : 16) {
            switch card {
            case .open(let session): open(session)
            case .forgotten(let session, let forgotten):
                let isEmpty = log.entries(in: session.id).isEmpty && log.results(in: session.id).isEmpty
                heading("Still training?", forgotten.reason(session, isEmpty: isEmpty, now: model.now))
                ForgottenButtons(session: session, forgotten: forgotten, isEmpty: isEmpty, onFinish: { model.finish(session, at: $0) }, onEdit: onEnd, onDelete: { isDeleting = true })
            case .planned(let plan): if plan.body.kind == .run { run(plan) } else { gym(plan) }
            case .suggestion(let suggestion):
                heading(suggestion.name, list(suggestion.works).lowercased().firstUppercased)
                lines(log.plan(of: suggestion))
                buttons("Start", "Start \(suggestion.name)") { await model.start(suggestion) }
            case .done(let sessions, let runs, let others): done(sessions, runs, others)
            case .empty:
                heading("Start a session", "What you log here fills your week, your records and the muscle map.")
                buttons("Start session", "Start session") { onEmptySession() }
            }
            if model.openSession == nil, !log.routineGroups.isEmpty {
                // Text only: Start is the one button of the card (klift ADR 0061)
                Button { model.isMakingRoutine = true } label: { Text("Suggest a routine").font(.subheadline.weight(.medium)).frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect) }
                    .buttonStyle(.plain).padding(.vertical, isShort ? -8 : -6)
            }
        }
        .foregroundStyle(.white)
        .padding(.vertical, 8)
        .environment(\.colorScheme, .dark)
        .disabled(model.isBusy)
        .modifier(DeleteSessionAlert(session: model.openSession, isPresented: $isDeleting))
    }

    // MARK: What it can be

    @ViewBuilder private func open(_ session: TrainingSession) -> some View {
        let progress = log.progress(of: session, steps: model.steps(of: session.id))
        heading(session.name, progress.planned > 0 ? "\(progress.done) of \(counted(progress.planned, "set")) done" : "Nothing logged yet")
        if let started = session.startedAt { SessionClock(started: started).font(.system(size: bigSize, weight: .semibold).width(.condensed)) }
        buttons("Continue", "Continue \(session.title.isEmpty ? "session" : session.title)") { model.show(session.id) }
    }

    @ViewBuilder private func gym(_ plan: PlannedWorkout) -> some View {
        let routine = plan.body.routineId.flatMap { id in log.routines.first { $0.id == id } }
        heading(plan.body.name, ["Planned for today", plan.body.notes].filter { !$0.isEmpty }.joined(separator: ". "))
        if let routine {
            lines(log.plan(of: routine))
            buttons("Start", "Start \(routine.name)", plan) { await model.start(routine) }
        } else if plan.body.kind == .crossfit {
            // A class often starts with strength: that needs a session, and the WOD can go in it too (#121)
            buttons("Log WOD", "Log WOD", plan, orSession: plan.body.name) { model.wodDraft = WodDraft(session: nil, today: calendarDay(.now)) }
        } else if plan.body.kind == .other {
            buttons("Log it", "Log \(plan.body.name)", plan) { model.activityDraft = ActivityDraft(doing: plan, today: calendarDay(.now)) }
        } else {
            buttons("Start", "Start \(plan.body.name)", plan) { await model.startSession(title: plan.body.name) }
        }
    }

    @ViewBuilder private func run(_ plan: PlannedWorkout) -> some View {
        let body = plan.body
        heading(body.title.isEmpty ? body.runKind?.name ?? "Run" : body.title, "Planned for today")
        if let distance = body.distanceM { bigText(kilometres(distance)) }
        let details = [body.pace ?? "", body.stepText, body.notes].filter { !$0.isEmpty }
        if !details.isEmpty { VStack(alignment: .leading, spacing: 4) { ForEach(details, id: \.self) { Text($0) } } }
        if !model.checkedIn.has(plan) { CheckInButton { onCheckIn(plan) }.buttonStyle(QuietButton()) }
        buttons("Log this run", "Log this run", plan) { model.runDraft = RunDraft(doing: plan, today: calendarDay(.now), races: model.raceList) }
    }

    @ViewBuilder private func done(_ sessions: [TrainingSession], _ runs: [Run], _ others: [Activity]) -> some View {
        let next = log.hasSchedule ? log.nextPlanned(now: .now) : nil
        heading("\(sessions.first?.name ?? runs.first?.name ?? others.first?.name ?? "Training") done",
                next.flatMap { next in next.workouts.first.map { "Next: \($0.body.name), \(dayText(next.day))" } } ?? "Nothing left to do today")
        HStack(spacing: 10) {
            Button("Look back") {
                if let session = sessions.first { model.todayPath.append(.session(session.id)) } else if let run = runs.first { model.runDraft = RunDraft(editing: run) }
                else if let other = others.first { model.activityDraft = ActivityDraft(editing: other) }
            }
            .buttonStyle(QuietButton())
            more(nil)
        }
    }

    // MARK: Parts

    private func heading(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.title.weight(.bold)).lineLimit(2).minimumScaleFactor(0.7).accessibilityAddTraits(.isHeader)
            if !detail.isEmpty { Text(detail).font(.subheadline).foregroundStyle(Color.quiet) }
        }
    }

    private var card: FirstCard { log.firstCard(due, now: model.now, wentOn: model.wentOn) }

    /// The session on the card, when it isn't a routine yet (#90).
    private var toSave: TrainingSession? {
        switch card {
        case .suggestion(let suggestion): if case .session(let session) = suggestion.source, log.canBecomeRoutine(session.id) { session } else { nil }
        case .done(let sessions, _, _): sessions.first { log.canBecomeRoutine($0.id) }
        default: nil
        }
    }

    private func bigText(_ value: String) -> some View {
        let parts = value.split(separator: " ", maxSplits: 1)
        return HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(parts.first ?? "").font(.system(size: bigSize, weight: .semibold).width(.condensed)).monospacedDigit()
            if parts.count > 1 { Text(parts[1]).font(.title3).foregroundStyle(Color.quiet) }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func lines(_ items: [PlanItem]) -> some View {
        let all = log.preview(items, now: model.now), shown = all.prefix(isShort ? 3 : 5), isLarge = textSize.isAccessibilitySize
        if !isShort, !isLarge, let top = all.first(where: { $0.exercise?.isBarbell == true && $0.weight > 0 }), let load = PlateLoad(total: top.weight, bar: bar) { BarView(plates: load.plates) }
        VStack(spacing: 8) {
            ForEach(shown) { line in
                let layout = isLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 10))
                layout {
                    Text(line.name).lineLimit(2)
                    if !isLarge { Spacer(minLength: 0) }
                    Text(line.sets > 0 ? counted(line.sets, "set") : "WOD").font(.subheadline).foregroundStyle(Color.quiet)
                    if !line.top.isEmpty {
                        HStack(spacing: 4) {
                            if let step = line.step { Image(systemName: step.isUp ? "arrow.up" : "arrow.down").font(.caption.weight(.bold)).foregroundStyle(Color.quiet).accessibilityLabel(step.text) }
                            board(line.top).lineLimit(1)
                        }
                        .frame(minWidth: isLarge ? nil : 96, alignment: isLarge ? .leading : .trailing)
                        .fixedSize(horizontal: !isLarge, vertical: false) // a long name wraps, a weight is never cut off
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
            }
            if all.count > shown.count { Text("and \(all.count - shown.count) more").font(.subheadline).foregroundStyle(Color.quiet).frame(maxWidth: .infinity, alignment: .leading) }
        }
    }

    /// `orSession`: the name of a session you can start instead, next to the red button. With large text it goes under it.
    private func buttons(_ title: String, _ label: String, _ plan: PlannedWorkout? = nil, orSession session: String? = nil, _ action: @escaping () async -> Void) -> some View {
        let main = Button { Task { await action() } } label: { Text(title).font(.title3.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity, minHeight: 40) }
            .mainAction()
            .accessibilityLabel(label)
        let isStacked = session != nil && textSize.isAccessibilitySize
        return VStack(spacing: 10) {
            if isStacked { main }
            HStack(spacing: 10) {
                if !isStacked { main }
                if let session { Button("Log session") { Task { await model.startSession(title: session) } }.buttonStyle(QuietButton(height: 56)) }
                more(plan)
            }
        }
    }

    /// Everything else you can start, and what you can do with the plan.
    private func more(_ plan: PlannedWorkout?) -> some View {
        Menu {
            if let plan { Section(plan.body.name) { PlanOptions(workout: plan, onCheckIn: { onCheckIn(plan) }) { model.changingPlan = plan } } }
            if let session = toSave { Section { Button("Save as routine", systemImage: "list.bullet.rectangle") { model.routineDraft = RoutineDraft(from: session, in: log) } } }
            Button("Empty session", systemImage: "plus", action: onEmptySession)
            if !log.routines.isEmpty {
                Section("Routines") { ForEach(log.routines) { routine in Button(routine.name) { Task { await model.start(routine) } } } }
            }
            let again = log.repeatable(at: .now, limit: 6)
            if !again.isEmpty {
                Section("Repeat") { ForEach(again) { session in Button("\(session.name), \(dayText(session.performedOn))") { Task { await model.repeatSession(session) } } } }
            }
            Button("Log only a WOD", systemImage: "stopwatch") { model.wodDraft = WodDraft(session: nil, today: calendarDay(.now)) }
            Button("Log an activity", systemImage: "figure.mixed.cardio") { model.activityDraft = ActivityDraft(today: calendarDay(.now)) }
            Button("Add a past session", systemImage: "calendar", action: onPastSession)
        } label: {
            Image(systemName: "ellipsis").font(.title3.weight(.semibold)).foregroundStyle(.white).frame(width: 56, height: 56).background(.white.opacity(0.16), in: .circle).contentShape(.circle)
        }
        .menuStyle(.button).buttonStyle(.plain)
        .accessibilityLabel(model.openSession == nil ? "Start something else" : "Start another session")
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
