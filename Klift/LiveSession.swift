import KliftKit
import SwiftUI

/// An open session: dark in both looks, with its time and one red button for what comes next (klift ADR 0037).
struct LiveSession: View {
    @Environment(AppModel.self) private var model
    @ScaledMetric(relativeTo: .largeTitle) private var clockSize = 64.0
    @State private var isShown = false
    let session: TrainingSession
    let log: Log
    let onFinish: (Date) -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void

    var body: some View {
        let entries = log.entries(in: session.id), results = log.results(in: session.id), steps = model.steps(of: session.id)
        let forgotten = model.forgotten(session), isEmpty = entries.isEmpty && results.isEmpty
        List {
            Section {
                if let forgotten { question(forgotten.reason(session, isEmpty: isEmpty, now: model.now)) } else { header(steps) }
                if !session.notes.isEmpty { Text(session.notes).foregroundStyle(Color.quiet) }
                if let problem = model.problem, model.draft == nil { Problem(problem) }
            }
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 4, leading: 4, bottom: 4, trailing: 4))
            Group {
                if !entries.isEmpty || !results.isEmpty {
                    Section("Done") {
                        ForEach(entries) { DoneLift(entry: $0) }
                        ForEach(results) { DoneWod(result: $0) }
                    }
                }
                if !steps.isEmpty, forgotten == nil {
                    Section("Still to do") { ForEach(steps) { StepRow(step: $0, session: session, log: log, isNext: $0.id == steps.first?.id) } }
                }
            }
            .listRowBackground(Color.white.opacity(0.08))
            if forgotten == nil {
                Section {
                    HStack(spacing: 10) {
                        if !model.isAdding(to: session), !model.hasLiftAside(in: session.id) { Button("Add lift", systemImage: "plus") { model.open(LiftDraft(sessionId: session.id)) } }
                        Button("Add WOD", systemImage: "plus") { model.wodDraft = WodDraft(session: session, today: calendarDay(.now)) }
                    }
                    .buttonStyle(QuietButton())
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
        }
        .listSectionSpacing(16)
        .scrollContentBackground(.hidden)
        .contentMargins(.top, 8, for: .scrollContent)
        .modifier(BottomControls {
            VStack(spacing: 10) {
                if RestClock.shared.timer != nil { RestBar().background(.white.opacity(0.14), in: .capsule) }
                if let forgotten {
                    ForgottenButtons(session: session, forgotten: forgotten, isEmpty: isEmpty, onFinish: onFinish, onEdit: onEdit, onDelete: onDelete)
                } else {
                    main(steps)
                }
            }
            .padding(.horizontal, 20).padding(.vertical, 8)
        })
        .background(Color.rubber.ignoresSafeArea())
        .environment(\.colorScheme, .dark)
        .toolbarColorScheme(isShown ? .dark : nil, for: .navigationBar) // set after it shows: iOS ignores it for the status bar when the app opens here
        .onAppear { isShown = true }
        .toolbar(.hidden, for: .tabBar) // nothing here but the session, as in logging a set; Back leads to the tabs
    }

    private func question(_ reason: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Still training?").font(.title.weight(.bold)).accessibilityAddTraits(.isHeader)
            Text(reason).foregroundStyle(Color.quiet)
        }
        .foregroundStyle(.white)
    }

    private func header(_ steps: [Plan.Step]) -> some View {
        var progress = log.progress(of: session, steps: steps)
        if model.hasLiftAside(in: session.id) { progress.done += model.draft?.sets.count { $0.isDone && !$0.isWarmup } ?? 0 }
        return HStack(alignment: .lastTextBaseline) {
            VStack(alignment: .leading, spacing: 0) {
                if let started = session.startedAt {
                    SessionClock(started: started).font(.system(size: clockSize, weight: .semibold).width(.condensed))
                    Text("Started \(clockTime(started))").font(.subheadline).foregroundStyle(Color.quiet)
                }
            }
            Spacer(minLength: 12)
            VStack(alignment: .trailing, spacing: 0) {
                Text(progress.planned > progress.done ? "\(progress.done)/\(progress.planned)" : "\(progress.done)")
                    .font(.system(size: clockSize * 0.6, weight: .semibold).width(.condensed)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
                Text(progress.planned == 1 ? "set" : "sets").font(.subheadline).foregroundStyle(Color.quiet)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(progress.planned > progress.done ? "\(progress.done) of \(progress.planned) sets done" : "\(counted(progress.done, "set")) done")
        }
        .foregroundStyle(.white)
    }

    /// The next step of the plan. After the last one, finishing. Without a plan, one more lift: finishing is in the bar at the top.
    @ViewBuilder private func main(_ steps: [Plan.Step]) -> some View {
        if model.hasLiftAside(in: session.id), let draft = model.draft, let name = draft.exercise?.name {
            button("Back to \(name)", "Back to \(name), \(counted(draft.countToSave, "set")) not saved yet") { model.isLiftAside = false }
        } else if let step = steps.first, let name = name(step) {
            button("Next: \(name)", "Log \(name)") { model.begin(step, in: session) }
        } else if model.isAdding(to: session) {
            button("Add lift", "Add lift") { model.open(LiftDraft(sessionId: session.id)) }
        } else {
            button("Finish session", "Finish session") { onFinish(.now) }
        }
    }

    private func button(_ title: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).font(.title3.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity, minHeight: 40) }
            .mainAction()
            .accessibilityLabel(label)
    }

    private func name(_ step: Plan.Step) -> String? {
        switch step.item {
        case .lift(let id, _): log.exercise(id)?.name
        case .wod(let id): log.wod(id)?.name
        }
    }
}

extension AppModel {
    /// A session without a plan: the main button adds a lift.
    func isAdding(to session: TrainingSession) -> Bool { plan?.sessionId != session.id || plan?.items.isEmpty != false }

    /// The plan is done, or there is none.
    func canFinishInBar(_ session: TrainingSession) -> Bool { !hasLiftAside(in: session.id) && forgotten(session) == nil && (isAdding(to: session) || !steps(of: session.id).isEmpty) }

    /// Opens logging for a step of the plan, on the set that was tapped. That does not mark it as done.
    func begin(_ step: Plan.Step, in session: TrainingSession, at set: Int? = nil) {
        switch step.item {
        case .lift:
            guard let lift = lift(of: step, in: session) else { return }
            if draft?.isDirty != true { firstSet = set }
            open(lift)
        case .wod(let id):
            guard let wod = log?.wod(id) else { return }
            wodDraft = WodDraft(session: session, today: calendarDay(.now), wod: wod)
        }
    }
}

extension AppModel {
    /// A planned lift with its sets filled in.
    func lift(of step: Plan.Step, in session: TrainingSession) -> LiftDraft? {
        guard case .lift(let id, let lines) = step.item, let log, let exercise = log.exercise(id) else { return nil }
        return log.planned(exercise, lines: lines, in: session)
    }
}

struct DoneLift: View {
    @Environment(AppModel.self) private var model
    let entry: Entry

    var body: some View {
        LiftBoard(exercise: entry.exercise, detail: [entry.effort, entry.notes].filter { !$0.isEmpty }.joined(separator: " · "),
                  sets: entry.sets.map { ($0.weightKg, $0.reps, $0.isWarmup) }, isDone: true) { _ in change() } trailing: {
            Button("Change \(entry.exercise.name)", systemImage: "pencil") { change() }.labelStyle(.iconOnly).buttonStyle(.borderless)
        }
    }

    private func change() { if let session = entry.sessionId { model.open(LiftDraft(editing: entry, in: session)) } }
}

struct DoneWod: View {
    @Environment(AppModel.self) private var model
    let result: WodResult

    var body: some View {
        Button { model.wodDraft = WodDraft(editing: result) } label: { ResultRow(result: result) }
            .tint(.primary)
            .accessibilityHint("Opens the result to change it")
    }
}

/// Controls at the bottom that the list fades out under, from iOS 26.
private struct BottomControls<Controls: View>: ViewModifier {
    @ViewBuilder let controls: Controls
    func body(content: Content) -> some View {
        if #available(iOS 26, *) { content.safeAreaBar(edge: .bottom) { controls } } else { content.safeAreaInset(edge: .bottom) { controls.background(Color.rubber) } }
    }
}

/// Above the tabs while a session is open and you are somewhere else in the app.
struct LiveBar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let session = model.openSession, let started = session.startedAt {
            Button { model.show(session.id) } label: {
                HStack(spacing: 10) {
                    Circle().fill(Color.kliftRed).frame(width: 10, height: 10)
                    Text(session.name).fontWeight(.semibold).lineLimit(1)
                    Spacer(minLength: 0)
                    if model.forgotten(session) != nil {
                        Text("Still training?").foregroundStyle(Color.quiet)
                    } else {
                        Text(started, style: .timer).monospacedDigit().multilineTextAlignment(.trailing).frame(maxWidth: 84, alignment: .trailing)
                    }
                    Image(systemName: "chevron.up").font(.footnote.weight(.semibold)).foregroundStyle(Color.quiet)
                }
                .font(.subheadline)
                .padding(.horizontal, 16).padding(.vertical, 8)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel("Back to \(session.name)")
        }
    }
}
