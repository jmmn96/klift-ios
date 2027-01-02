import KliftKit
import SwiftUI

/// Logs a run, or changes one. The rules are in `RunDraft`.
struct RunEditor: View {
    @Environment(AppModel.self) private var model
    @State private var isDiscarding = false
    @State private var isDeleting = false
    @State private var route = RouteEditing()

    var body: some View {
        NavigationStack {
            if let draft = model.runDraft {
                form(draft)
                    .disabled(model.isBusy)
                    .scrollDismissesKeyboard(.interactively)
                    .navigationTitle(draft.runId == nil ? draft.kind == .race ? String(localized: "Log a race") : String(localized: "Log a run") : draft.kind == .race ? String(localized: "Change race") : String(localized: "Change run"))
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancel") { if draft.isDirty, draft.runId == nil { isDiscarding = true } else { model.runDraft = nil } }
                                .confirmationDialog("Throw away this run?", isPresented: $isDiscarding, titleVisibility: .visible) {
                                    Button("Throw away", role: .destructive) { model.runDraft = nil }
                                    Button("Keep editing", role: .cancel) {}
                                }
                        }
                        ToolbarItem(placement: .confirmationAction) { Button("Save") { Task { await model.saveRun() } }.disabled(model.isBusy) }
                    }
            }
        }
        .routeSheets($route)
        .interactiveDismissDisabled(model.isBusy || model.runDraft?.isDirty == true)
        .onAppear { model.problem = nil }
    }

    private func form(_ draft: RunDraft) -> some View {
        CardForm {
            if let problem = model.problem { Problem(problem) }
            Section {
                DatePicker("Date", selection: Binding { calendarDate(draft.day) ?? .now } set: { model.runDraft?.day = calendarDay($0) }, in: ...Date.now, displayedComponents: .date)
                Picker("Kind", selection: Binding { draft.kind } set: { model.runDraft?.kind = $0 }) { ForEach(RunKind.allCases) { Text($0 == .other ? String(localized: "Other") : $0.name).tag($0) } }
                if draft.kind == .race { TextField("Name of the race, such as Reading Half", text: text(\.title)) }
            }
            Section {
                number(String(localized: "Distance in km"), String(localized: "8.2"), \.distance, decimal: true)
                LabeledContent("Time") {
                    HStack(spacing: 4) {
                        part("h", String(localized: "Hours"), \.hours)
                        Text(":").foregroundStyle(Color.quiet)
                        part("min", String(localized: "Minutes"), \.minutes)
                        Text(":").foregroundStyle(Color.quiet)
                        part(String(localized: "sec"), String(localized: "Seconds"), \.seconds)
                    }
                }
            }
            Section(titled: String(localized: "Optional")) {
                number(String(localized: "Average heart rate"), "150", \.heartRate)
                number("RPE", "1–10", \.rpe, decimal: true)
                Picker("How I felt", selection: Binding { draft.feel } set: { model.runDraft?.feel = $0 }) {
                    Text("Not said").tag(RunFeel?.none)
                    ForEach(RunFeel.allCases.reversed()) { Text($0.name).tag(Optional($0)) }
                }
                TextField("Notes", text: text(\.notes), axis: .vertical)
            }
            RunRouteSection(draft: draft, editing: $route)
            if draft.runId != nil {
                Section {
                    Button("Delete run", role: .destructive) { isDeleting = true }
                        .confirmationDialog("Delete this run?", isPresented: $isDeleting, titleVisibility: .visible) {
                            Button("Delete run", role: .destructive) { Task { await model.deleteRun() } }
                        }
                }
            }
        }
    }

    private func part(_ hint: String, _ label: String, _ field: WritableKeyPath<RunDraft, String>) -> some View {
        TextField(hint, text: text(field)).keyboardType(.numberPad).multilineTextAlignment(.center).monospacedDigit().frame(width: 44).accessibilityLabel(label)
    }

    private func number(_ label: String, _ hint: String, _ field: WritableKeyPath<RunDraft, String>, decimal: Bool = false) -> some View {
        LabeledContent(label) {
            TextField(hint, text: decimal ? text(field).number : text(field)).keyboardType(decimal ? .decimalPad : .numberPad).multilineTextAlignment(.trailing).monospacedDigit()
        }
    }

    private func text(_ field: WritableKeyPath<RunDraft, String>) -> Binding<String> {
        Binding { model.runDraft?[keyPath: field] ?? "" } set: { model.runDraft?[keyPath: field] = $0 }
    }
}

/// A run in a list. A tap opens it.
struct RunRow: View {
    @Environment(AppModel.self) private var model
    let run: Run
    var title: String?
    /// "Tue 22", in the calendar.
    var day: String?

    var body: some View {
        let kind = title == nil ? dayText(run.performedOn) : title == run.kind.name ? "" : run.kind.name
        Button { model.runDraft = RunDraft(editing: run) } label: {
            HStack(spacing: 12) {
                KindIcon(symbol: "figure.run", isDone: true)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(title ?? run.name).font(day == nil ? .body : .headline)
                        Spacer(minLength: 8)
                        if let day { Text(day).font(.subheadline).foregroundStyle(Color.quiet) } else { board(kilometres(run.distanceM)) }
                    }
                    Text(([kind, day == nil ? "" : kilometres(run.distanceM), clock(run.durationS), run.pace] + (run.avgHr.map { [String(localized: "\($0) bpm")] } ?? []) + [run.notes]).filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.subheadline).foregroundStyle(Color.quiet).multilineTextAlignment(.leading)
                }
            }
            .contentShape(.rect)
            .accessibilityElement(children: .combine)
        }
        .tint(.primary)
        .accessibilityHint("Opens the run to change it")
    }
}
