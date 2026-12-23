import KliftKit
import SwiftUI

struct HistoryView: View {
    @Environment(AppModel.self) private var model
    @State private var filter = ""

    var body: some View {
        let sessions = model.log?.history(filter) ?? [], runs = model.log?.runs(matching: filter) ?? []
        // both newest first, by day; a day's sessions come before its runs
        let days = Set(sessions.map(\.session.performedOn) + runs.map(\.performedOn)).sorted(by: >)
        List {
            ForEach(days, id: \.self) { day in
                ForEach(sessions.filter { $0.session.performedOn == day }, id: \.session.id) { item in
                    NavigationLink(value: Route.session(item.session.id)) {
                        VStack(alignment: .leading, spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.session.name).font(.headline)
                                Text(item.session.when).font(.subheadline).foregroundStyle(Color.quiet)
                            }
                            ForEach(item.entries) { EntryRow(entry: $0) }
                            ForEach(item.results) { ResultRow(result: $0) }
                            if item.entries.isEmpty, item.results.isEmpty { Text("Nothing logged in this session").foregroundStyle(Color.quiet) }
                        }
                    }
                }
                ForEach(runs.filter { $0.performedOn == day }) { RunRow(run: $0) }
            }
        }
        .overlay {
            if days.isEmpty {
                if filter.isEmpty {
                    ContentUnavailableView("Nothing logged yet", systemImage: "calendar", description: Text("Start a session on the Train tab."))
                } else {
                    ContentUnavailableView.search(text: filter)
                }
            }
        }
        .searchable(text: $filter, prompt: "Filter by lift, WOD, run or session")
        .autocorrectionDisabled()
        .navigationTitle("History")
    }
}
