import KliftKit
import SwiftUI

struct HistoryView: View {
    @Environment(AppModel.self) private var model
    @State private var filter = ""

    var body: some View {
        let sessions = model.log?.history(filter) ?? []
        List {
            ForEach(sessions, id: \.session.id) { item in
                NavigationLink(value: Route.session(item.session.id)) {
                    VStack(alignment: .leading, spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.session.name).font(.headline)
                            Text(item.session.when).font(.subheadline).foregroundStyle(.secondary)
                        }
                        ForEach(item.entries) { EntryRow(entry: $0) }
                        ForEach(item.results) { ResultRow(result: $0) }
                        if item.entries.isEmpty, item.results.isEmpty { Text("Nothing logged in this session").foregroundStyle(.secondary) }
                    }
                }
            }
        }
        .overlay {
            if sessions.isEmpty {
                if filter.isEmpty {
                    ContentUnavailableView("Nothing logged yet", systemImage: "calendar", description: Text("Start a session on the Train tab."))
                } else {
                    ContentUnavailableView.search(text: filter)
                }
            }
        }
        .searchable(text: $filter, prompt: "Filter by lift, WOD or session")
        .autocorrectionDisabled()
        .navigationTitle("History")
    }
}
