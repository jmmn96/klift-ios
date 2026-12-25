import Charts
import KliftKit
import SwiftUI

/// Body weight: weigh in, the 7-day average and the last weigh-ins.
struct WeightView: View {
    var body: some View {
        List { WeightSections() }.navigationTitle("Body weight").navigationBarTitleDisplayMode(.inline).scrollDismissesKeyboard(.interactively)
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
                Figures(items: [("Latest", "\(oneDecimal(last.weighIn.weightKg)) kg"), ("7-day average", "\(oneDecimal(last.average)) kg"),
                                ("4-week change", change.map { "\(signed($0)) kg" } ?? "Needs 4 wk")])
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
                    LabeledContent(dayText(point.weighIn.measuredOn)) { board("\(oneDecimal(point.weighIn.weightKg)) kg").foregroundStyle(Color.primary) }
                        .swipeActions(allowsFullSwipe: false) { Button("Delete") { toDelete = point.weighIn }.tint(.red) }
                }
            }
            .alert("Delete this weigh-in?", isPresented: Binding { toDelete != nil } set: { if !$0 { toDelete = nil } }, presenting: toDelete) { weighIn in
                Button("Cancel", role: .cancel) {}
                Button("Delete", role: .destructive) { Task { await model.deleteWeighIn(weighIn.measuredOn) } }
            } message: { Text("\(dayText($0.measuredOn)): \(oneDecimal($0.weightKg)) kg") }
        } else {
            Section { Text("Weigh in at the same time each morning for a clean trend.").foregroundStyle(Color.quiet) }
        }
    }

    private var kilos: Double? { parseNumber(weight).flatMap { (20...400).contains($0) ? $0 : nil } }

    private func save() async {
        guard let kilos else { return }
        isTyping = false
        if await model.weighIn(kilos, on: calendarDay(day)) { weight = "" }
    }
}

/// The body with the work of 7, 30 or 90 days, then the muscles that were worked, most first. A muscle opens in place, from the list or
/// from the body, and shows the exercises and WODs that worked it.
struct MuscleMapView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var days = 7
    @State private var selected: Muscle?

    var body: some View {
        ScrollViewReader { scroll in
            List {
                if let log = model.log {
                    let work = MuscleWork(log, days: days, until: model.now)
                    map(log, work) { muscle in
                        selected = selected == muscle ? nil : muscle
                        if selected != nil { withAnimation { scroll.scrollTo(work.ranked.contains(muscle) ? muscle.id : "rest", anchor: .center) } }
                    }
                    list(work)
                    if log.settings.bodyType != nil {
                        Section {
                            Picker("Body on the map", selection: bodyType(log)) {
                                Text("Male").tag("male")
                                Text("Female").tag("female")
                            }
                            .disabled(model.isBusy)
                        }
                    }
                }
            }
        }
        .navigationTitle("Muscles")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func bodyType(_ log: Log) -> Binding<String> { Binding { log.settings.bodyType ?? "" } set: { type in Task { await model.setBodyType(type) } } }

    private func map(_ log: Log, _ work: MuscleWork, onTap: @escaping (Muscle) -> Void) -> some View {
        Section {
            Picker("Period", selection: $days) { ForEach([7, 30, 90], id: \.self) { Text("\($0) days") } }.pickerStyle(.segmented)
            if let type = log.settings.bodyType {
                HStack(spacing: 24) { ForEach([true, false], id: \.self) { BodyMap(isMale: type == "male", isFront: $0, work: work, selected: selected, onTap: onTap) } }
                    .frame(height: 290)
                    .frame(maxWidth: .infinity)
                HStack {
                    Text("0")
                    LinearGradient(colors: [.heat(0), .heat(1)], startPoint: .leading, endPoint: .trailing).frame(height: 8).clipShape(.capsule)
                    Text("\(Int(work.target.rounded()))+ sets")
                }
                .font(.footnote).foregroundStyle(Color.quiet)
                .accessibilityHidden(true)
            } else {
                Text("Which body should the map show? It is saved to your account.")
                HStack {
                    Button("Male") { bodyType(log).wrappedValue = "male" }
                    Button("Female") { bodyType(log).wrappedValue = "female" }
                }
                .buttonStyle(.bordered)
                .disabled(model.isBusy)
            }
        }
        .listRowSeparator(.hidden)
    }

    private func list(_ work: MuscleWork) -> some View {
        let ranked = work.ranked, rest = Muscle.allCases.filter { !ranked.contains($0) }
        return Section {
            if ranked.isEmpty { Text("Nothing worked a muscle in the last \(days) days").foregroundStyle(Color.quiet) }
            ForEach(ranked) { muscle in
                row(muscle, work).id(muscle.id)
                if selected == muscle {
                    ForEach(work.sources[muscle] ?? []) { source in
                        InfoRow(title: source.name, detail: (source.kind.label.map { $0 + " · " } ?? "") + (source.isPrimary ? "Primary" : "Secondary, counted half"), value: sets(source.sets))
                            .padding(.leading, 16)
                    }
                    NavigationLink("Weeks and exercises for \(muscle.name.lowercased())", value: Route.muscle(muscle)).padding(.leading, 16)
                }
            }
            if !ranked.isEmpty, !rest.isEmpty { Text("Not worked: \(rest.map { $0.name.lowercased() }.formatted(.list(type: .and)))").foregroundStyle(Color.quiet).id("rest") }
            if !work.unmapped.isEmpty { Text("Not counted, because no muscles are set: \(work.unmapped.joined(separator: ", "))").foregroundStyle(Color.quiet) }
        } header: {
            Text(ranked.isEmpty ? "Muscles worked" : "\(ranked.count) of \(Muscle.allCases.count) muscles worked")
        } footer: {
            Note {
                Text("Your work in sets, most first. Warm-ups don't count, a secondary muscle counts half, and a set on one side counts half. A WOD counts as 3 to 6 sets: more when it is long or hard. A run counts for the legs: 1 set for every 30 minutes, 2 when it is hard. Full red is 15 sets a week or more.")
            }
        }
    }

    private func row(_ muscle: Muscle, _ work: MuscleWork) -> some View {
        let count = work.sets[muscle] ?? 0, amount = "\(sets(count)) \(count == 1 ? "set" : "sets")", isOpen = selected == muscle
        return Button { withAnimation { selected = isOpen ? nil : muscle } } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
                    layout {
                        Text(muscle.name).font(.headline)
                        if !textSize.isAccessibilitySize { Spacer() }
                        Text(amount).monospacedDigit().fontWeight(.medium)
                    }
                    ProgressView(value: min(1, count / work.target)).tint(.kliftRed)
                }
                Image(systemName: "chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(Color.quiet).rotationEffect(.degrees(isOpen ? 180 : 0))
            }
            .contentShape(.rect)
        }
        .foregroundStyle(Color.primary)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(muscle.name)
        .accessibilityValue(amount + (isOpen ? ", open" : ""))
        .accessibilityHint(isOpen ? "Closes it" : "Shows what worked it")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { withAnimation { selected = isOpen ? nil : muscle } }
    }

    private func sets(_ value: Double) -> String { plain((value * 10).rounded() / 10) }
}
