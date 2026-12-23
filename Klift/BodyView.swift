import Charts
import KliftKit
import SwiftUI

struct BodyView: View {
    @AppStorage("bodyShowsMuscles") private var isShowingMuscles = true

    var body: some View {
        List {
            Section {
                Picker("Body", selection: $isShowingMuscles) {
                    Text("Muscles").tag(true)
                    Text("Weight").tag(false)
                }
                .pickerStyle(.segmented)
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
            if isShowingMuscles { MusclesSections() } else { WeightSections() }
        }
        .navigationTitle("Body")
        .scrollDismissesKeyboard(.interactively)
    }
}

private struct WeightSections: View {
    @Environment(AppModel.self) private var model
    @State private var day = Date.now
    @State private var weight = ""
    @State private var toDelete: WeighIn?
    @FocusState private var isTyping: Bool

    var body: some View {
        let trend = WeightTrend(model.log?.bodyweight ?? [])
        Section {
            DatePicker("Date", selection: $day, in: ...Date.now, displayedComponents: .date)
            HStack {
                TextField("Weight in kg", text: $weight).keyboardType(.decimalPad).focused($isTyping)
                Button("Save") { Task { await save() } }.filledAction().disabled(kilos == nil || model.isBusy)
            }
            if let problem = model.problem { Problem(problem) }
        }
        if let last = trend.points.last {
            let change = trend.fourWeekChange
            Section {
                Figures(items: [("Latest", "\(one(last.weighIn.weightKg)) kg"), ("7-day average", "\(one(last.average)) kg"),
                                ("4-week change", change.map { "\($0 > 0 ? "+" : $0 < 0 ? "−" : "±")\(one(abs($0))) kg" } ?? "Needs 4 wk")])
                Chart(trend.points) { point in
                    PointMark(x: .value("Day", point.date), y: .value("kg", point.weighIn.weightKg)).foregroundStyle(Color.quiet).symbolSize(24)
                    LineMark(x: .value("Day", point.date), y: .value("Average", point.average)).foregroundStyle(Color.accentColor)
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .frame(height: 200)
                .padding(.vertical, 8)
            } footer: {
                Note {
                    Text("Dots are single weigh-ins. The line is the 7-day average: judge progress by the line.")
                }
            }
            Section("Recent weigh-ins") {
                ForEach(trend.points.suffix(14).reversed()) { point in
                    LabeledContent(dayText(point.weighIn.measuredOn)) { board("\(one(point.weighIn.weightKg)) kg").foregroundStyle(Color.primary) }
                        .swipeActions(allowsFullSwipe: false) { Button("Delete") { toDelete = point.weighIn }.tint(.red) }
                }
            }
            .alert("Delete this weigh-in?", isPresented: Binding { toDelete != nil } set: { if !$0 { toDelete = nil } }, presenting: toDelete) { weighIn in
                Button("Cancel", role: .cancel) {}
                Button("Delete", role: .destructive) { Task { await model.deleteWeighIn(weighIn.measuredOn) } }
            } message: { Text("\(dayText($0.measuredOn)): \(one($0.weightKg)) kg") }
        } else {
            Section { Text("Weigh in at the same time each morning for a clean trend.").foregroundStyle(Color.quiet) }
        }
    }

    private var kilos: Double? { parseNumber(weight).flatMap { (20...400).contains($0) ? $0 : nil } }
    private func one(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(1))) }

    private func save() async {
        guard let kilos else { return }
        isTyping = false
        if await model.weighIn(kilos, on: calendarDay(day)) { weight = "" }
    }
}

private struct MusclesSections: View {
    @Environment(AppModel.self) private var model
    @State private var days = 7
    @State private var isFront = true
    @State private var selected: Muscle?

    var body: some View {
        if let log = model.log {
            let work = MuscleWork(log, days: days, until: .now), worked = work.sets.count { $0.value > 0 }
            let bodyType = Binding { log.settings.bodyType ?? "" } set: { type in Task { await model.setBodyType(type) } }
            Section {
                Picker("Period", selection: $days) { ForEach([7, 30, 90], id: \.self) { Text("\($0) days") } }.pickerStyle(.segmented)
                if log.settings.bodyType == nil {
                    Text("Which body should the map show? It is saved to your account.")
                    HStack {
                        Button("Male") { bodyType.wrappedValue = "male" }
                        Button("Female") { bodyType.wrappedValue = "female" }
                    }
                    .buttonStyle(.bordered)
                    .disabled(model.isBusy)
                } else {
                    Picker("View", selection: $isFront) {
                        Text("Front").tag(true)
                        Text("Back").tag(false)
                    }
                    .pickerStyle(.segmented)
                    BodyMap(isMale: log.settings.bodyType == "male", isFront: isFront, work: work, selected: selected) { selected = selected == $0 ? nil : $0 }
                        .frame(height: 420)
                        .frame(maxWidth: .infinity)
                    HStack {
                        Text("0")
                        LinearGradient(colors: [.heat(0), .heat(1)], startPoint: .leading, endPoint: .trailing).frame(height: 8).clipShape(.capsule)
                        Text("\(Int(work.target.rounded()))+ sets")
                    }
                    .font(.footnote).foregroundStyle(Color.quiet)
                    .accessibilityHidden(true)
                }
            } header: {
                Text(worked > 0 ? "\(worked) of \(Muscle.allCases.count) muscles worked" : "Muscles worked")
            } footer: {
                Note {
                    Text("Working sets from your sessions. Warm-ups don't count, a secondary muscle counts half, and a set on one side counts half. Full red is 15 sets a week or more.")
                }
            }
            .listRowSeparator(.hidden)
            if let selected {
                Section("\(selected.name): \(sets(work.sets[selected])) of \(Int(work.target.rounded())) sets") {
                    ForEach(work.sources[selected] ?? []) { InfoRow(title: $0.name, detail: $0.isPrimary ? "Primary" : "Secondary", value: sets($0.sets)) }
                    if work.sources[selected] == nil { Text("No logged lift worked this muscle in the last \(days) days").foregroundStyle(Color.quiet) }
                }
            }
            Section("Sets per muscle") {
                ForEach(Muscle.allCases.sorted { (work.sets[$0] ?? 0, $1.name) > (work.sets[$1] ?? 0, $0.name) }) { muscle in
                    Button { selected = selected == muscle ? nil : muscle } label: {
                        HStack(spacing: 12) {
                            Text(muscle.name).frame(width: 100, alignment: .leading)
                            ProgressView(value: min(1, (work.sets[muscle] ?? 0) / work.target)).tint(.kliftRed)
                            Text(sets(work.sets[muscle])).fontWeight(.medium).monospacedDigit().frame(width: 40, alignment: .trailing)
                        }
                    }
                    .foregroundStyle(work.sets[muscle] == nil ? .secondary : .primary)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(muscle.name)
                    .accessibilityValue("\(sets(work.sets[muscle])) sets")
                    .accessibilityAddTraits(selected == muscle ? [.isButton, .isSelected] : .isButton)
                }
                if !work.unmapped.isEmpty {
                    Text("Not counted, because no muscles are set: \(work.unmapped.joined(separator: ", "))").font(.footnote).foregroundStyle(Color.quiet)
                }
            }
            if log.settings.bodyType != nil {
                Section {
                    Picker("Body on the map", selection: bodyType) {
                        Text("Male").tag("male")
                        Text("Female").tag("female")
                    }
                    .disabled(model.isBusy)
                }
            }
        }
    }

    private func sets(_ value: Double?) -> String { plain(((value ?? 0) * 10).rounded() / 10) }
}
