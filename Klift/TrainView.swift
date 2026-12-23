import KliftKit
import SwiftUI

/// The first screen starts from the body (klift ADR 0031): which muscles are due, and a session for them.
struct TrainView: View {
    @Environment(AppModel.self) private var model
    @State private var isNaming = false
    @State private var isAddingPast = false
    @State private var name = ""
    @State private var isAskingHelp = false
    @State private var isPlanning = false

    var body: some View {
        List {
            if let log = model.log {
                let due = DueMuscles(log, now: .now)
                if model.isCopy {
                    Section {
                        if model.isRefreshing {
                            HStack(spacing: 12) { ProgressView(); Text("Getting your latest log…").foregroundStyle(.secondary) }
                        } else {
                            Text("This is your last saved log. You can log sets; saving needs a connection.")
                            if let problem = model.problem { Text(problem).foregroundStyle(.red) }
                            Button("Try again") { Task { await model.load() } }
                        }
                    }
                }
                if let problem = model.problem, !model.isCopy { Text(problem).foregroundStyle(.red) }
                if log.profile == nil, !model.isCopy { HelpCard { isAskingHelp = true } }
                Section { NavigationLink(value: Route.week) { WeekCard(log: log) } }
                if log.showsRuns { schedule(log) }
                Section { body(due, log) }.listRowSeparator(.hidden)
                Section { start(due, log) }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                Section("Routines") {
                    ForEach(log.routines.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }) { routine in
                        HStack {
                            Button { model.routineDraft = RoutineDraft(editing: routine) } label: { InfoRow(title: routine.name, detail: details(routine, log)) }
                                .tint(.primary)
                                .accessibilityHint("Opens the routine to change it")
                            Button("Start") { Task { await model.start(routine) } }.buttonStyle(.bordered).accessibilityLabel("Start routine \(routine.name)")
                        }
                        .buttonStyle(.borderless)
                    }
                    Button("New routine", systemImage: "plus") { model.routineDraft = RoutineDraft() }
                }
                .disabled(model.isBusy)
                if log.olympic.contains(where: { $0.best != nil }) {
                    Section { TotalTile(lifts: log.olympic) }
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.rubber)
                }
                if let record = log.latestRecord {
                    Section("Latest record") {
                        NavigationLink(value: Route.records(record.entry.exercise.id)) {
                            HStack {
                                InfoRow(title: record.entry.exercise.name, detail: dayText(record.entry.performedOn))
                                PlateStack(exercise: record.entry.exercise, weight: record.set.weightKg)
                                Text("\(plain(record.set.weightKg)) kg × \(record.set.reps)").fontWeight(.medium).monospacedDigit()
                            }
                        }
                    }
                }
                Section("Recent sessions") {
                    ForEach(log.latestSessions.prefix(6)) { session in
                        NavigationLink(value: Route.session(session.id)) { SessionRow(session: session, log: log) }
                    }
                    if log.sessions.isEmpty { Text("No sessions yet. Start your first one.").foregroundStyle(.secondary) }
                }
            }
        }
        .navigationTitle(Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide)))
        .navigationBarTitleDisplayMode(.inline)
        .alert("Start session", isPresented: $isNaming) {
            TextField("Name (optional)", text: $name)
            Button("Cancel", role: .cancel) {}
            Button("Start") { Task { await model.startSession(title: name) } }
        }
        .sheet(isPresented: $isAddingPast) { SessionForm(session: nil) }
        .sheet(isPresented: $isAskingHelp) { HelpForm(nil) { if $0.level == .runs { model.trainPath.append(.runPlan) } } }
        .sheet(isPresented: $isPlanning) { PlanEditor(PlannedBody(on: calendarDay(.now), .run), title: "Add to schedule") { await model.save($0) } }
    }

    private func schedule(_ log: Log) -> some View {
        Section("Schedule") {
            ForEach(log.toDo(on: calendarDay(.now))) { workout in
                PlannedRow(workout: workout, log: log, day: "Today")
                if workout.body.kind == .run { CheckInButton(workout: workout, log: log) }
            }
            if let next = log.nextPlanned(now: .now) { ForEach(next.workouts) { PlannedRow(workout: $0, log: log, day: dayText(next.day)) } }
            if log.plansRuns { NavigationLink(value: Route.runPlan) { Label(log.hasRunPlan(now: .now) ? "Plan my runs again" : "See the runs Klift proposes", systemImage: "figure.run") } }
            Button("Log a run", systemImage: "plus") { model.runDraft = RunDraft(today: calendarDay(.now)) }
            Button("Add to schedule", systemImage: "calendar.badge.plus") { isPlanning = true }
        }
    }

    @ViewBuilder private func body(_ due: DueMuscles, _ log: Log) -> some View {
        Text(due.muscles.isEmpty ? (log.entries.isEmpty ? "Log a lift to see it on your body" : "Every muscle you train had work this week")
            : "Time for \(list(due.muscles).lowercased())")
            .font(.title.weight(.semibold))
        if log.settings.bodyType == nil {
            Text("Which body should the map show? It is saved to your account.").foregroundStyle(.secondary)
            HStack {
                Button("Male") { Task { await model.setBodyType("male") } }
                Button("Female") { Task { await model.setBodyType("female") } }
            }
            .buttonStyle(.bordered)
        } else {
            HStack(spacing: 24) {
                ForEach([true, false], id: \.self) { isFront in
                    BodyMap(isMale: log.settings.bodyType == "male", isFront: isFront, work: due.week) { model.trainPath.append(.muscle($0)) }
                }
            }
            .frame(height: 280)
            .frame(maxWidth: .infinity)
        }
        if !due.muscles.isEmpty {
            HStack(spacing: 8) {
                ForEach(due.muscles) { muscle in
                    Button { model.trainPath.append(.muscle(muscle)) } label: {
                        VStack(spacing: 2) {
                            Text(muscle.name).font(.subheadline.weight(.semibold))
                            Text("\(plain(((due.week.sets[muscle] ?? 0) * 10).rounded() / 10)) of \(Int(due.week.target)) sets").font(.footnote).foregroundStyle(.secondary)
                        }
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity, minHeight: 56)
                        .background(Color(.tertiarySystemFill), in: .rect(cornerRadius: 14))
                    }
                }
            }
            .buttonStyle(.plain)
        }
    }

    private func start(_ due: DueMuscles, _ log: Log) -> some View {
        VStack(spacing: 10) {
            if let open = model.openSession {
                main("Continue \(open.title.isEmpty ? "session" : open.title)") { model.show(open.id) }
            } else if let suggestion = due.suggestion {
                main("Start \(suggestion.name)") { Task { await model.start(suggestion) } }
                Text("Works your \(list(suggestion.works).lowercased())").font(.subheadline).foregroundStyle(.secondary)
            } else {
                main("Start session", ask)
            }
            Menu {
                if model.openSession != nil || due.suggestion != nil { Button("Empty session", systemImage: "plus", action: ask) }
                if !log.routines.isEmpty {
                    Section("Routines") { ForEach(log.routines) { routine in Button(routine.name) { Task { await model.start(routine) } } } }
                }
                let again = log.repeatable(at: .now, limit: 6)
                if !again.isEmpty {
                    Section("Repeat") { ForEach(again) { session in Button("\(session.name), \(dayText(session.performedOn))") { Task { await model.repeatSession(session) } } } }
                }
                Button("Log only a WOD", systemImage: "stopwatch") { model.wodDraft = WodDraft(session: nil, today: calendarDay(.now)) }
                Button("Add a past session", systemImage: "calendar") { isAddingPast = true }
            } label: {
                Text(model.openSession == nil ? "Start something else" : "Start another session").frame(minHeight: 32).frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
        }
        .frame(maxWidth: .infinity)
        .disabled(model.isBusy)
    }

    private func main(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).font(.title3.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity, minHeight: 40) }
            .mainAction()
    }

    private func details(_ routine: Routine, _ log: Log) -> String {
        let names = routine.items.compactMap { $0.exerciseId.flatMap(log.exercise)?.name ?? $0.wodId.flatMap(log.wod)?.name }.joined(separator: ", ")
        return names + (log.lastDone(routine).map { " · \(dayText($0.performedOn))" } ?? "")
    }

    private func ask() {
        name = ""
        isNaming = true
    }
}

struct SessionRow: View {
    let session: TrainingSession
    let log: Log

    var body: some View {
        let lifts = log.entries(in: session.id).count, wods = log.results(in: session.id).count
        InfoRow(title: session.name, detail: [
            dayText(session.performedOn), lifts > 0 ? counted(lifts, "lift") : nil, wods > 0 ? counted(wods, "WOD") : nil,
            session.minutes.map(duration),
        ].compactMap(\.self).joined(separator: " · "))
    }
}

extension Array where Element: Hashable {
    func uniqued() -> [Element] {
        var seen = Set<Element>()
        return filter { seen.insert($0).inserted }
    }
}
