import Charts
import KliftKit
import SwiftUI

/// What opens on top of the stretching page, here and in the Library.
enum StretchSheet: Identifiable {
    case goal(StretchGoal?), routine(StretchRoutine), stretch(String)
    var id: String {
        switch self {
        case .goal(let goal): "goal \(goal?.rawValue ?? "")"
        case .routine(let routine): "routine \(routine.rawValue)"
        case .stretch(let id): "stretch \(id)"
        }
    }
}

/// The sheets of the rows. On the screen and not on a row: see `changingPlan` in KliftApp.swift.
struct StretchSheets: ViewModifier {
    @Environment(AppModel.self) private var model
    @Binding var sheet: StretchSheet?
    /// The session opens after the sheet is gone: two at once don't show.
    @State private var starting: StretchSession?

    func body(content: Content) -> some View {
        content.sheet(item: $sheet, onDismiss: {
            model.problem = nil
            if let starting { model.startStretching(starting) }
            starting = nil
        }) { shown in
            switch shown {
            case .goal(let goal): StretchGoalForm(goal)
            case .routine(let routine): StretchRoutineView(routine: routine) { starting = $0 }
            case .stretch(let id): StretchDetail(stretch: .of(id))
            }
        }
    }
}

/// The goal, or choosing one; sessions without a goal; and every stretch (klift ADR 0068).
struct StretchPage: View {
    @Environment(AppModel.self) private var model
    @State private var sheet: StretchSheet?

    var body: some View {
        List {
            if let problem = model.problem { Problem(problem) }
            if let log = model.log { StretchRows(log: log, query: "") { sheet = $0 } }
        }
        .navigationTitle("Stretching")
        .navigationBarTitleDisplayMode(.inline)
        .modifier(StretchSheets(sheet: $sheet))
    }
}

/// The sections of the page. With a search only the stretches that fit.
struct StretchRows: View {
    @Environment(AppModel.self) private var model
    let log: Log
    let query: String
    let onOpen: (StretchSheet) -> Void

    var body: some View {
        if query.trimmingCharacters(in: .whitespaces).isEmpty {
            if let progress = StretchProgress(log, now: model.now) { goal(progress) } else { choice }
            Section("Other stretching") {
                ForEach(StretchRoutine.allCases) { routine in
                    Button { onOpen(.routine(routine)) } label: {
                        HStack(spacing: 12) {
                            StretchPicture(routine.picture, suit: model.me.colour.color).frame(width: 72, height: 56)
                            InfoRow(title: routine.name, detail: routine.note ?? "", value: "\(StretchSession(routine).minutes) min")
                        }
                    }
                        .tint(.primary)
                }
            }
            Section("All stretches") { ForEach(Stretch.all) { row($0, $0.works) } }
        } else {
            let found = Stretch.matching(query)
            ForEach(found) { row($0, $0.works) }
            if found.isEmpty { ContentUnavailableView.search(text: query).listRowBackground(Color.clear) }
        }
    }

    private var choice: some View {
        Section("Choose a goal") {
            ForEach(StretchGoal.allCases) { goal in
                Button { onOpen(.goal(goal)) } label: {
                    HStack(spacing: 12) {
                        StretchPicture(goal.picture, suit: model.me.colour.color).frame(width: 72, height: 56)
                        InfoRow(title: goal.name, detail: goal.about)
                    }
                }
                .tint(.primary)
            }
        }
    }

    @ViewBuilder private func goal(_ progress: StretchProgress) -> some View {
        let session = log.stretchSession(progress.goal, now: model.now), change = log.nextHold(goal: progress.goal, stage: progress.stage, now: model.now).change
        Section(progress.goal.name) {
            VStack(alignment: .leading, spacing: 10) {
                if progress.isReached, let latest = progress.latest {
                    Text("You are there").font(.homeTitle)
                    Text(dayText(latest.measuredOn)).foregroundStyle(Color.quiet)
                    Button("Choose the next goal") { onOpen(.goal(nil)) }.buttonStyle(.bordered)
                } else if progress.latest == nil {
                    Text("Not measured yet").font(.headline)
                } else {
                    ToGo(values: progress.toGo, size: 88)
                }
                if let closer = progress.closerText { Text(closer).foregroundStyle(Color.quiet) }
                if progress.points.count > 1 { StretchChart(points: progress.points) }
                Text("Stage \(progress.stage) of 3").font(.subheadline).foregroundStyle(Color.quiet)
            }
            .padding(.vertical, 6)
        }
        Section {
            Button { model.startStretching(session) } label: { Text("Start, \(session.minutes) min").font(.title3.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 40) }
                .mainAction().disabled(model.isBusy)
                .listRowBackground(Color.clear).listRowInsets(EdgeInsets())
        } footer: {
            Note {
                VStack(alignment: .leading, spacing: 6) {
                    if change != 0 { Text("Holds are \(abs(change)) s \(change > 0 ? "longer" : "shorter") than last time.") }
                    if log.stretchLater(now: model.now) { Text("You lift today. Stretch after it: long holds just before make you weaker for a while.") }
                }
            }
        }
        Section {
            ForEach(session.stretches) { row($0, holds($0, session.holdS)) }
            Button { model.measuring = progress.goal } label: {
                Label { InfoRow(title: "Measure", detail: progress.latest.map { ago($0.measuredOn) } ?? "") } icon: { Image(systemName: "ruler") }
            }
            .tint(.primary)
            if let advice = progress.advice { Label(advice.text, systemImage: "lightbulb") }
            Button("Change goal or days", systemImage: "pencil") { onOpen(.goal(progress.goal)) }
        }
    }

    private func row(_ stretch: Stretch, _ detail: String) -> some View {
        Button { onOpen(.stretch(stretch.id)) } label: { StretchRow(stretch: stretch, detail: detail) }.tint(.primary)
    }

    private func ago(_ day: String) -> String {
        let days = daysBetween(day, calendarDay(model.now))
        return days <= 0 ? "Today" : "\(counted(days, "day")) ago"
    }
}

/// "2 × 40 s on each side"
func holds(_ stretch: Stretch, _ seconds: Int) -> String { "\(StretchSession.rounds) × \(seconds) s" + (stretch.sided == nil ? "" : " on each side") }

private struct StretchRow: View {
    @Environment(AppModel.self) private var model
    let stretch: Stretch
    let detail: String

    var body: some View {
        HStack(spacing: 12) {
            StretchPicture(stretch.id, suit: model.me.colour.color).frame(width: 72, height: 56)
            InfoRow(title: stretch.name, detail: detail)
        }
    }
}

/// "12 cm to go", or a number for each leg.
struct ToGo: View {
    let values: [StretchValue]
    let size: CGFloat

    var body: some View {
        let number = values.count > 1 ? size * 0.75 : size
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .lastTextBaseline, spacing: 20) {
                ForEach(values) { value in
                    VStack(alignment: .leading, spacing: 4) {
                        if let side = value.sideName { Text(side).font(.subheadline).foregroundStyle(Color.quiet) }
                        BigNumber(plain(value.cm), size: number).fixedSize(horizontal: true, vertical: false)
                    }
                }
            }
            Text("cm to go").font(.title3.weight(.semibold))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.spoken(values))
    }

    /// "18 cm to go", or "Left 24 cm, right 18 cm to go"
    static func spoken(_ values: [StretchValue]) -> String {
        let parts = values.enumerated().map { i, value in
            let side = value.sideName.map { (i == 0 ? $0 : $0.lowercased()) + " " } ?? ""
            return "\(side)\(plain(value.cm)) cm"
        }
        return parts.joined(separator: ", ") + " to go"
    }
}

extension StretchProgress {
    /// "6 cm closer since 3 Nov". Nil with one check.
    var closerText: String? {
        guard let closer, let day = first?.measuredOn else { return nil }
        let parts = closer.enumerated().map { i, value in
            let side = value.sideName.map { (i == 0 ? $0 : $0.lowercased()) + " " } ?? ""
            return side + (value.cm > 0 ? "\(plain(value.cm)) cm closer" : value.cm < 0 ? "\(plain(-value.cm)) cm further" : "the same")
        }
        let text = parts.joined(separator: ", ")
        return text.prefix(1).uppercased() + text.dropFirst() + " since \(shortDay(day))"
    }
}

/// What was measured over time. 0 is always at the bottom.
private struct StretchChart: View {
    let points: [StretchProgress.Point]

    var body: some View {
        Chart(points) { point in
            LineMark(x: .value("Day", calendarDate(point.day) ?? .now), y: .value("cm", point.cm)).foregroundStyle(Color.primary).lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
            PointMark(x: .value("Day", calendarDate(point.day) ?? .now), y: .value("cm", point.cm)).foregroundStyle(Color.primary)
                .accessibilityLabel(shortDay(point.day)).accessibilityValue("\(plain(point.cm)) cm to go")
        }
        .chartYScale(domain: 0...max(1, (points.map(\.cm).max() ?? 0) * 1.1))
        .chartXAxis(.hidden)
        .frame(height: 100)
    }
}

/// One stretch, large.
private struct StretchDetail: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let stretch: Stretch

    var body: some View {
        NavigationStack {
            List {
                StretchPicture(stretch.id, suit: model.me.colour.color).frame(maxWidth: .infinity, maxHeight: 280)
                Text(stretch.how)
                LabeledContent("Works", value: stretch.works)
            }
            .navigationTitle(stretch.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

/// A session without a goal, before it starts.
private struct StretchRoutineView: View {
    @Environment(\.dismiss) private var dismiss
    let routine: StretchRoutine
    let onStart: (StretchSession) -> Void

    var body: some View {
        let session = StretchSession(routine)
        NavigationStack {
            List {
                Section {
                    ForEach(session.stretches) { StretchRow(stretch: $0, detail: holds($0, session.holdS)) }
                } footer: {
                    Note { if let note = routine.note { Text(note) } }
                }
            }
            .navigationTitle(routine.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .safeAreaInset(edge: .bottom) {
                Button { onStart(session); dismiss() } label: { Text("Start, \(session.minutes) min").font(.title3.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 40) }
                    .mainAction().padding(.horizontal).padding(.vertical, 8)
                    .background(Color(.systemGroupedBackground)) // solid: no tap goes through to a row
            }
        }
    }
}

// MARK: - The goal

private struct StretchGoalForm: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    private let chosen: StretchGoal?
    @State private var goal = StretchGoal.toeTouch
    @State private var days: Set<Int> = []
    @State private var draft = StretchCheckDraft(.toeTouch)
    @State private var problem: String?
    @State private var isStopping = false

    init(_ chosen: StretchGoal?) { self.chosen = chosen }

    var body: some View {
        NavigationStack {
            Form {
                if let problem = problem ?? model.problem { Problem(problem) }
                Section("Goal") {
                    ForEach(StretchGoal.allCases) { option in
                        Button { if option != goal { (goal, draft) = (option, StretchCheckDraft(option)) } } label: {
                            HStack {
                                InfoRow(title: option.name, detail: option.about)
                                if option == goal { Image(systemName: "checkmark").fontWeight(.semibold) }
                            }
                        }
                        .tint(.primary)
                        .accessibilityAddTraits(option == goal ? .isSelected : [])
                    }
                }
                Section {
                    StretchFields(draft: $draft)
                } header: {
                    Text("How far are you now?")
                } footer: {
                    Note { Text("\(goal.measuring)\(goal.hasSides ? " One side is enough." : "") You can also leave it empty and measure after the first session, when you are warm.") }
                }
                Section("Days") {
                    ForEach(1...7, id: \.self) { day in
                        Toggle(weekdayName(day), isOn: Binding { days.contains(day) } set: { if $0 { days.insert(day) } else { days.remove(day) } })
                    }
                }
                if model.log?.stretchPlan != nil {
                    Section {
                        Button("Stop this goal", role: .destructive) { isStopping = true }
                            .confirmationDialog("Stop this goal?", isPresented: $isStopping, titleVisibility: .visible) {
                                Button("Stop this goal", role: .destructive) { Task { if await model.deleteStretchPlan() { dismiss() } } }
                            } message: {
                                Text("What you measured stays.")
                            }
                    }
                }
            }
            .disabled(model.isBusy)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Stretching goal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { Task { await save() } }.disabled(model.isBusy) }
            }
        }
        .onAppear {
            model.problem = nil
            guard days.isEmpty, let log = model.log else { return }
            goal = chosen ?? log.stretchPlan?.goal ?? .toeTouch
            draft = StretchCheckDraft(goal)
            days = Set(log.stretchPlan?.days ?? log.proposedStretchDays)
        }
    }

    private func save() async {
        problem = nil
        guard !days.isEmpty else { problem = "Choose at least one day"; return }
        var check: StretchCheck?
        do { if !draft.isEmpty { check = try draft.check(on: calendarDay(.now)) } } catch {
            problem = error.localizedDescription
            return
        }
        // The same goal keeps its start: what was planned before is still planned
        let old = model.log?.stretchPlan, since = old.flatMap { $0.goal == goal ? $0.startedOn : nil } ?? calendarDay(.now)
        guard await model.saveStretchPlan(StretchPlan(goal: goal, days: Array(days), startedOn: since)) else { return }
        if let check, !(await model.saveCheck(check)) { return }
        dismiss()
    }
}

// MARK: - Measuring

/// The fields in cm, with the last value next to each.
private struct StretchFields: View {
    @Binding var draft: StretchCheckDraft
    var last: StretchCheck?
    /// The name of the field that is typed in.
    @FocusState private var typing: String?

    var body: some View {
        if draft.goal.hasSides {
            field("Left", $draft.left, last?.leftCm)
            field("Right", $draft.right, last?.rightCm)
        } else {
            field("To go", $draft.cm, last?.cm)
        }
    }

    private func field(_ name: String, _ text: Binding<String>, _ last: Double?) -> some View {
        LabeledContent {
            HStack(spacing: 6) {
                TextField("–", text: text).keyboardType(.decimalPad).multilineTextAlignment(.trailing).monospacedDigit().focused($typing, equals: name).accessibilityLabel("\(name), cm")
                    .toolbar { if typing == name { ToolbarItemGroup(placement: .keyboard) { Spacer(); Button("Done") { typing = nil } } } }
                Text("cm").foregroundStyle(Color.quiet).accessibilityHidden(true)
            }
        } label: {
            Text(name)
            if let last { Text("Last: \(plain(last))") }
        }
    }
}

/// How far there is to go today.
struct StretchMeasureView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let goal: StretchGoal
    @State private var draft: StretchCheckDraft
    @State private var problem: String?

    init(_ goal: StretchGoal) { (self.goal, _draft) = (goal, State(initialValue: StretchCheckDraft(goal))) }

    var body: some View {
        NavigationStack {
            Form {
                if let problem = problem ?? model.problem { Problem(problem) }
                Section { Text("Warm up first. \(goal.measuring)") }
                Section {
                    StretchFields(draft: $draft, last: model.log?.checks(of: goal).last)
                    if goal == .toeTouch {
                        ViewThatFits {
                            HStack { chips(0..<4) }
                            VStack(alignment: .leading) { HStack { chips(0..<2) }; HStack { chips(2..<4) } }
                            VStack(alignment: .leading) { chips(0..<4) }
                        }
                        .buttonStyle(.bordered)
                    }
                } footer: {
                    Note { Text("A few cm more or less from day to day is normal. Measure at the end of a session, so you are always warm.") }
                }
            }
            .disabled(model.isBusy)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Measure")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Not now") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { Task { await save() } }.disabled(model.isBusy) }
            }
        }
        .onAppear { model.problem = nil }
    }

    private func chips(_ range: Range<Int>) -> some View {
        ForEach([("Knees", "45"), ("Mid-shin", "25"), ("Ankles", "10"), ("Floor", "0")][range], id: \.0) { name, cm in
            Button { draft.cm = cm } label: { Text("\(name) \(cm)").font(.subheadline).lineLimit(1).fixedSize() }
        }
    }

    private func save() async {
        problem = nil
        do {
            if await model.saveCheck(try draft.check(on: calendarDay(.now))) { dismiss() }
        } catch {
            problem = error.localizedDescription
        }
    }
}
