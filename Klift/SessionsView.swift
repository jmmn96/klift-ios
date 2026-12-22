import KliftKit
import SwiftUI

struct SessionsView: View {
    @Environment(AppModel.self) private var model
    @State private var isSlow = false
    @State private var isNaming = false
    @State private var name = ""

    var body: some View {
        @Bindable var model = model
        NavigationStack(path: $model.path) {
            content
                .navigationTitle("Sessions")
                .toolbar {
                    Menu("Account", systemImage: "person.crop.circle") {
                        Button("Sign out", role: .destructive) { Task { await model.signOut() } }
                    }
                    .disabled(model.isBusy)
                }
                .refreshable { await model.load() }
                .navigationDestination(for: UUID.self) { SessionView(id: $0) }
        }
        .sheet(isPresented: Binding { model.draft != nil } set: { if !$0 { model.draft = nil } }) { LiftEditor() }
        .alert("Start session", isPresented: $isNaming) {
            TextField("Name (optional)", text: $name)
            Button("Cancel", role: .cancel) {}
            Button("Start") { Task { await model.startSession(title: name) } }
        }
        .task { if model.log == nil { await model.load() } }
    }

    @ViewBuilder private var content: some View {
        if let log = model.log {
            List {
                if let problem = model.problem { Text(problem).foregroundStyle(.red) }
                Section {
                    if let open = model.openSession {
                        Button("Continue \(open.title.isEmpty ? "session" : open.title)") { model.path = [open.id] }
                    } else {
                        Button("Start session") {
                            name = ""
                            isNaming = true
                        }
                        .disabled(model.isBusy)
                    }
                }
                .fontWeight(.semibold)
                Section {
                    ForEach(log.latestSessions) { session in
                        NavigationLink(value: session.id) { SessionRow(session: session, log: log) }
                    }
                }
            }
        } else if let problem = model.problem {
            ContentUnavailableView {
                Label("Couldn't load your log", systemImage: "exclamationmark.triangle")
            } description: {
                Text(problem)
            } actions: {
                Button("Try again") { Task { await model.load() } }
            }
        } else {
            VStack(spacing: 12) {
                ProgressView()
                if isSlow {
                    Text("Waking the database. The first load after a break takes up to 20 seconds.")
                        .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
            }
            .padding(32)
            .task {
                try? await Task.sleep(for: .seconds(2.5))
                isSlow = !Task.isCancelled
            }
        }
    }
}

private struct SessionRow: View {
    let session: TrainingSession
    let log: Log

    private var details: String {
        let lifts = log.entries(in: session.id).count, wods = log.results(in: session.id).count
        return [session.dayText, lifts > 0 ? "\(lifts) lift\(lifts == 1 ? "" : "s")" : nil,
                wods > 0 ? "\(wods) WOD\(wods == 1 ? "" : "s")" : nil, session.minutes.map(duration)]
            .compactMap(\.self).joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(session.name)
            Text(details).font(.subheadline).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

extension TrainingSession {
    var dayText: String {
        guard let day else { return performedOn }
        if Calendar.current.isDateInToday(day) { return "Today" }
        if Calendar.current.isDateInYesterday(day) { return "Yesterday" }
        return day.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).year())
    }
}

func duration(_ minutes: Int) -> String {
    minutes < 60 ? "\(minutes) min" : "\(minutes / 60) h" + (minutes % 60 > 0 ? " \(minutes % 60) min" : "")
}
