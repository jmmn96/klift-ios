import KliftKit
import SwiftUI

/// The first screen: this week, the session to start or continue, and what was done last.
struct TrainView: View {
    @Environment(AppModel.self) private var model
    @State private var isNaming = false
    @State private var isAddingPast = false
    @State private var name = ""

    var body: some View {
        List {
            if let log = model.log {
                if let problem = model.problem { Text(problem).foregroundStyle(.red) }
                Section { WeekStrip(trained: Set(log.sessions.map(\.performedOn))) }
                Section { start }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                let again = log.repeatable(at: .now)
                if !again.isEmpty {
                    Section("Do again") {
                        ForEach(again) { session in
                            HStack {
                                InfoRow(title: session.name, detail: log.entries(in: session.id).map(\.exercise.name).uniqued().joined(separator: ", "))
                                Button("Repeat") { Task { await model.repeatSession(session) } }
                                    .buttonStyle(.bordered)
                                    .accessibilityLabel("Repeat \(session.name)")
                            }
                        }
                    }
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
        .alert("Start session", isPresented: $isNaming) {
            TextField("Name (optional)", text: $name)
            Button("Cancel", role: .cancel) {}
            Button("Start") { Task { await model.startSession(title: name) } }
        }
        .sheet(isPresented: $isAddingPast) { SessionForm(session: nil) }
    }

    private var start: some View {
        VStack(spacing: 8) {
            if let open = model.openSession {
                Button { model.show(open.id) } label: {
                    Text("Continue \(open.title.isEmpty ? "session" : open.title)").fontWeight(.semibold).lineLimit(1).frame(maxWidth: .infinity)
                }
                .mainAction()
            } else {
                Button { ask() } label: { Text("Start session").fontWeight(.semibold).frame(maxWidth: .infinity) }.mainAction()
            }
            HStack {
                if model.openSession != nil { Button("Start another session") { ask() } }
                Button("Add a past session") { isAddingPast = true }
            }
            .buttonStyle(.bordered)
            .font(.subheadline)
        }
        .frame(maxWidth: .infinity)
        .disabled(model.isBusy)
    }

    private func ask() {
        name = ""
        isNaming = true
    }
}

private struct WeekStrip: View {
    let trained: Set<String>

    var body: some View {
        let week = thisWeek(.now), today = calendarDay(.now), count = week.filter(trained.contains).count
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                ForEach(week, id: \.self) { day in
                    let isOn = trained.contains(day), date = calendarDate(day) ?? .now
                    VStack(spacing: 4) {
                        Text(date.formatted(.dateTime.weekday(.narrow))).font(.caption2).foregroundStyle(.secondary)
                        Text(date.formatted(.dateTime.day()))
                            .font(.callout.weight(.semibold)).monospacedDigit()
                            .foregroundStyle(isOn ? Color(.systemBackground) : .secondary)
                            .frame(maxWidth: .infinity, minHeight: 36)
                            .background(isOn ? Color.primary : Color(.tertiarySystemFill), in: .rect(cornerRadius: 10))
                            .overlay { if day == today { RoundedRectangle(cornerRadius: 12).strokeBorder(.secondary, lineWidth: 2).padding(-3) } }
                    }
                }
            }
            .accessibilityHidden(true)
            Text(count == 0 ? "No sessions this week yet" : "Trained \(counted(count, "day")) this week")
                .font(.subheadline).foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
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
