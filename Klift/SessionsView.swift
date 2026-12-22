import KliftKit
import SwiftUI

struct SessionsView: View {
    @Environment(AppModel.self) private var model
    @State private var isSlow = false

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Sessions")
                .toolbar {
                    Button("Sign out") { Task { await model.signOut() } }.disabled(model.isBusy)
                }
                .refreshable { await model.loadSessions() }
        }
        .task { await model.loadSessions() }
    }

    @ViewBuilder private var content: some View {
        if let sessions = model.sessions, !sessions.isEmpty {
            List {
                if let problem = model.problem { Text(problem).foregroundStyle(.red) }
                ForEach(sessions) { SessionRow(session: $0) }
            }
        } else if let problem = model.problem {
            ContentUnavailableView {
                Label("Couldn't load your sessions", systemImage: "exclamationmark.triangle")
            } description: {
                Text(problem)
            } actions: {
                Button("Try again") { Task { await model.loadSessions() } }
            }
        } else if model.sessions != nil {
            ContentUnavailableView("No sessions yet", systemImage: "figure.strengthtraining.traditional",
                                   description: Text("Sessions you log on the web show up here."))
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

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(session.title.isEmpty ? "Training" : session.title)
            Text(session.day?.formatted(date: .complete, time: .omitted) ?? session.performedOn)
                .font(.subheadline).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}
