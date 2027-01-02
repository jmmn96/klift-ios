import KliftKit
import SwiftUI

/// The question for a session that went quiet (klift ADR 0042): on Today and in the session itself, both dark.
struct ForgottenButtons: View {
    @Environment(AppModel.self) private var model
    let session: TrainingSession
    let forgotten: Forgotten
    let isEmpty: Bool
    let onFinish: (Date) -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            if let end = forgotten.lastLogged {
                main(String(localized: "Finish at \(clockTime(end))")) { onFinish(end) }
            } else if isEmpty {
                main(String(localized: "Delete session"), onDelete)
            } else {
                main(String(localized: "Set when it ended"), onEdit)
            }
            HStack(spacing: 10) {
                Button("Carry on") { model.goOn(with: session) }
                if !isEmpty { Button("Delete", action: onDelete).accessibilityLabel("Delete session") }
            }
            .buttonStyle(QuietButton())
        }
    }

    private func main(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).font(.title3.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity, minHeight: 40) }.mainAction()
    }
}

extension Forgotten {
    /// "Pull day has nothing new since 19:12 yesterday."
    func reason(_ session: TrainingSession, isEmpty: Bool, now: Date) -> String {
        func moment(_ date: Date) -> String { // it is open for a day at most
            let time = clockTime(date)
            return calendarDay(date) == calendarDay(now) ? time : String(localized: "\(time) yesterday")
        }
        let name = session.title.isEmpty ? String(localized: "This session") : session.title, start = String(localized: "\(name) started at \(moment(session.startedAt ?? now)).")
        if let lastLogged { return String(localized: "\(name) has nothing new since \(moment(lastLogged)).") }
        return start + " " + (isEmpty ? String(localized: "Nothing is logged in it.") : String(localized: "When did it end?"))
    }
}

/// Asks before a session is deleted, and says what goes with it.
struct DeleteSessionAlert: ViewModifier {
    @Environment(AppModel.self) private var model
    let session: TrainingSession?
    @Binding var isPresented: Bool
    var onDelete: () -> Void = {}

    func body(content: Content) -> some View {
        let lifts = session.flatMap { model.log?.entries(in: $0.id).count } ?? 0, wods = session.flatMap { model.log?.results(in: $0.id).count } ?? 0
        content.alert("Delete \(session?.name ?? String(localized: "session"))?", isPresented: $isPresented, presenting: session) { session in
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive) {
                onDelete()
                model.delete(session)
            }
        } message: { _ in
            if lifts + wods == 0 {
                Text("Nothing is logged in it.")
            } else {
                Text("This also deletes \(listed([lifts == 0 ? nil : counted(lifts, .lift), wods == 0 ? nil : counted(wods, .wod)].compactMap(\.self))). It can't be undone.")
            }
        }
    }
}

/// Finished, deleted or logged here, but the server doesn't have it yet. Nothing when it arrives within a moment.
struct UnsentNote: View {
    @Environment(AppModel.self) private var model
    /// Only about this session.
    var session: UUID?

    var body: some View {
        if model.isWaiting {
            ForEach(model.unsent.filter { $0.isSession && (session == nil || $0.id == session) }) { item in
                note(item.isDelete ? String(localized: "\(item.name) is deleted on this iPhone, but not saved yet. Klift keeps trying.")
                    : String(localized: "\(item.name) is finished on this iPhone, but not saved yet. Klift keeps trying."))
            }
            let lifts = model.unsent.count { !$0.isSession && (session == nil || $0.draft?.sessionId == session) }
            if lifts > 0 { note(String(localized: "\(counted(lifts, .lift)) not sent yet. Klift keeps trying.")) }
        }
    }

    private func note(_ text: String) -> some View {
        HStack(spacing: 12) {
            ProgressView()
            Text(text).foregroundStyle(Color.quiet)
        }
        .accessibilityElement(children: .combine)
    }
}
