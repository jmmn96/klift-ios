import KliftKit
import SwiftUI

/// What the cover of a stretching session shows: first the whole session as a list, then the player, without closing in between (klift ADR 0068).
struct StretchCover: View {
    @Environment(AppModel.self) private var model
    /// A list that is closed stays drawn while it slides away.
    @State private var seen: StretchSession?

    var body: some View {
        Group {
            if model.stretchClock != nil { StretchPlayer() } else if let session = model.stretchToSee ?? seen { StretchList(session: session) }
        }
        .onChange(of: model.stretchToSee, initial: true) { if let session = model.stretchToSee { seen = session } }
        .onChange(of: model.stretchClock != nil) { if model.stretchClock != nil { seen = nil } }
    }
}

/// Every stretch of a session before it starts, in order, moving. A tap says how.
private struct StretchList: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var open: Set<String> = []
    let session: StretchSession

    var body: some View {
        NavigationStack {
            List {
                Text(session.summary).font(.subheadline).foregroundStyle(Color.quiet)
                    .listRowBackground(Color.clear).listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))
                Section {
                    ForEach(session.rows) { row($0) }
                } footer: {
                    Note { if let note = session.routine?.note { Text(note) } }
                }
            }
            .navigationTitle(session.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { model.stretchToSee = nil } } }
            .safeAreaInset(edge: .bottom) {
                Button { model.beginStretching() } label: { Text("Start").font(.title3.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 40) }
                    .mainAction().dynamicTypeSize(...DynamicTypeSize.accessibility1)
                    .padding(.horizontal).padding(.vertical, 8)
                    .background(Color(.systemGroupedBackground)) // solid: no tap goes through to a row
            }
        }
    }

    private func row(_ row: StretchSession.Row) -> some View {
        // Large text: the picture goes above the words
        let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
        let isOpen = open.contains(row.id)
        return Button { if isOpen { open.remove(row.id) } else { open.insert(row.id) } } label: {
            VStack(alignment: .leading, spacing: 8) {
                layout {
                    StretchPicture(row.stretch.id, suit: model.me.colour.color, moves: true).frame(width: 96, height: 76)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(row.stretch.name).font(.headline)
                        if let sides = row.sides { Text(sides).font(.subheadline) }
                        Text(row.time).font(.subheadline).monospacedDigit()
                        Text(row.stretch.works).font(.subheadline).foregroundStyle(Color.quiet)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                if isOpen { Text(row.stretch.how).font(.callout).fixedSize(horizontal: false, vertical: true) }
            }
            .contentShape(Rectangle())
        }
        .tint(.primary)
        .accessibilityHint(isOpen ? "Hides how to do it" : "Shows how to do it")
    }
}
