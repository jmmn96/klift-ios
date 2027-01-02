import KliftKit
import SwiftUI

/// Logs Pilates, yoga or something else, or changes it. The rules are in `ActivityDraft` (klift ADR 0046).
struct ActivityEditor: View {
    @Environment(AppModel.self) private var model
    @State private var isDiscarding = false
    @State private var isDeleting = false

    var body: some View {
        NavigationStack {
            if let draft = model.activityDraft {
                form(draft)
                    .disabled(model.isBusy)
                    .scrollDismissesKeyboard(.interactively)
                    .navigationTitle(draft.isNew ? "Log an activity" : "Change activity")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancel") { if draft.isDirty, draft.isNew { isDiscarding = true } else { model.activityDraft = nil } }
                                .confirmationDialog("Throw away this activity?", isPresented: $isDiscarding, titleVisibility: .visible) {
                                    Button("Throw away", role: .destructive) { model.activityDraft = nil }
                                    Button("Keep editing", role: .cancel) {}
                                }
                        }
                        ToolbarItem(placement: .confirmationAction) { Button("Save") { Task { await model.saveActivity() } }.disabled(model.isBusy) }
                    }
            }
        }
        .interactiveDismissDisabled(model.isBusy || model.activityDraft?.isDirty == true)
        .onAppear { model.problem = nil }
    }

    private func form(_ draft: ActivityDraft) -> some View {
        Form {
            if let problem = model.problem { Problem(problem) }
            Section {
                Picker("Activity", selection: Binding { draft.kind } set: { model.activityDraft?.kind = $0 }) { ForEach(ActivityKind.offered(model.log, chosen: draft.kind)) { Text($0.name).tag($0) } }
                if draft.kind == .other { TextField("Name, such as Climbing", text: text(\.title)) }
                DatePicker("Date", selection: Binding { calendarDate(draft.day) ?? .now } set: { model.activityDraft?.day = calendarDay($0) }, in: ...Date.now, displayedComponents: .date)
            } footer: {
                Note { Text(draft.kind == .stretching ? "Not a trained day, and not for muscles or records." : "Counts as a trained day, not for muscles or records.") }
            }
            Section("Optional") {
                LabeledContent("Time") {
                    HStack(spacing: 4) {
                        part("h", String(localized: "Hours"), \.hours)
                        Text(":").foregroundStyle(Color.quiet)
                        part("min", String(localized: "Minutes"), \.minutes)
                    }
                }
                LabeledContent("How hard, 1 to 10") { TextField("5", text: text(\.rpe).number).keyboardType(.decimalPad).multilineTextAlignment(.trailing).monospacedDigit() }
                TextField("Notes", text: text(\.notes), axis: .vertical)
            }
            if !draft.isNew {
                Section {
                    Button("Delete activity", role: .destructive) { isDeleting = true }
                        .confirmationDialog("Delete this activity?", isPresented: $isDeleting, titleVisibility: .visible) {
                            Button("Delete activity", role: .destructive) { Task { await model.deleteActivity() } }
                        }
                }
            }
        }
    }

    private func part(_ hint: String, _ label: String, _ field: WritableKeyPath<ActivityDraft, String>) -> some View {
        TextField(hint, text: text(field)).keyboardType(.numberPad).multilineTextAlignment(.center).monospacedDigit().frame(width: 44).accessibilityLabel(label)
    }

    private func text(_ field: WritableKeyPath<ActivityDraft, String>) -> Binding<String> {
        Binding { model.activityDraft?[keyPath: field] ?? "" } set: { model.activityDraft?[keyPath: field] = $0 }
    }
}

extension ActivityKind {
    var symbol: String {
        switch self {
        case .functional: "figure.highintensity.intervaltraining"
        case .pilates: "figure.pilates"
        case .yoga: "figure.yoga"
        case .stretching: "figure.flexibility"
        case .cycling: "figure.outdoor.cycle"
        case .swimming: "figure.pool.swim"
        case .other: "figure.mixed.cardio"
        }
    }

    /// Stretching only with a server that knows it, or when it is chosen already.
    static func offered(_ log: Log?, chosen: ActivityKind) -> [ActivityKind] { allCases.filter { $0 != .stretching || log?.knowsStretching == true || chosen == .stretching } }
}

/// An activity in a list. A tap opens it.
struct ActivityRow: View {
    @Environment(AppModel.self) private var model
    let activity: Activity
    /// "Tue 22", in the calendar.
    var day = ""

    var body: some View {
        let stretch = activity.kind == .stretching ? activity.stretch : nil
        // A stretching session is shorter than you think: what was begun counts as a minute
        let minutes = activity.durationS.map { activity.kind == .stretching ? ($0 + 59) / 60 : $0 / 60 }
        let details = [stretch?.goal?.name ?? "", minutes.map(duration) ?? "", stretch.map { String(localized: "\($0.holdS) s holds") } ?? "", activity.rpe.map { "RPE \(shown($0))" } ?? "", activity.notes].filter { !$0.isEmpty }.joined(separator: " · ")
        Button { model.activityDraft = ActivityDraft(editing: activity) } label: {
            HStack(spacing: 12) {
                KindIcon(symbol: activity.kind.symbol, isDone: true)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(activity.name).font(.headline)
                        Spacer(minLength: 8)
                        Text(day).font(.subheadline).foregroundStyle(Color.quiet)
                    }
                    if !details.isEmpty { Text(details).font(.subheadline).foregroundStyle(Color.quiet).multilineTextAlignment(.leading) }
                }
            }
            .contentShape(.rect)
        }
        .tint(.primary)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens it to change it")
    }
}
