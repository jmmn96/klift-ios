import KliftKit
import SwiftUI

/// One session with its lifts and WODs. Only today's and open ones can be changed (klift ADR 0026).
struct SessionView: View {
    @Environment(AppModel.self) private var model
    let id: UUID

    var body: some View {
        if let log = model.log, let session = log.session(id) {
            let entries = log.entries(in: id), results = log.results(in: id), canEdit = session.isEditable(at: .now)
            List {
                Section {
                    LabeledContent(session.dayText, value: times(session))
                    if !session.notes.isEmpty { Text(session.notes) }
                    if let problem = model.problem, model.draft == nil { Text(problem).foregroundStyle(.red) }
                }
                if !entries.isEmpty {
                    Section("Lifts") {
                        ForEach(entries) { entry in
                            if canEdit {
                                Button { model.draft = LiftDraft(editing: entry, in: id) } label: { EntryRow(entry: entry) }
                                    .tint(.primary)
                                    .accessibilityHint("Opens the lift to change it")
                            } else {
                                EntryRow(entry: entry)
                            }
                        }
                    }
                }
                if !results.isEmpty {
                    Section("WODs") { ForEach(results) { ResultRow(result: $0) } }
                }
                if entries.isEmpty, results.isEmpty, !canEdit {
                    Text("Nothing was logged in this session.").foregroundStyle(.secondary)
                }
                if canEdit {
                    Section {
                        Button("Add lift", systemImage: "plus") { model.draft = LiftDraft(sessionId: id) }
                            .fontWeight(.semibold)
                    }
                }
                if session.isOpen(at: .now) {
                    Section {
                        Button("Finish session") { Task { await model.finish(session) } }
                    }
                }
            }
            .disabled(model.isBusy)
            .refreshable { await model.load() }
            .navigationTitle(session.name)
            .navigationBarTitleDisplayMode(.inline)
        } else {
            ContentUnavailableView("This session is gone", systemImage: "calendar.badge.exclamationmark",
                                   description: Text("It was deleted on the web."))
        }
    }

    private func times(_ session: TrainingSession) -> String {
        guard let start = session.startedAt?.formatted(date: .omitted, time: .shortened) else { return "" }
        guard let end = session.endedAt?.formatted(date: .omitted, time: .shortened), let minutes = session.minutes else {
            return "Started \(start)"
        }
        return "\(start)–\(end) · \(duration(minutes))"
    }
}

private struct EntryRow: View {
    let entry: Entry

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(entry.exercise.name).fontWeight(.medium)
            Text(entry.summary).font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
            if !entry.notes.isEmpty { Text(entry.notes).font(.subheadline).foregroundStyle(.secondary) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

private struct ResultRow: View {
    let result: WodResult

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            LabeledContent {
                Text(result.score).monospacedDigit()
            } label: {
                Text(result.title).fontWeight(.medium)
            }
            Text(result.scaleName).font(.subheadline).foregroundStyle(.secondary)
            if !result.notes.isEmpty { Text(result.notes).font(.subheadline).foregroundStyle(.secondary) }
        }
        .accessibilityElement(children: .combine)
    }
}
