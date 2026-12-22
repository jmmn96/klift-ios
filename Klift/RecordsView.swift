import Charts
import KliftKit
import SwiftUI

/// Real rep maxes only, never estimates (klift ADR 0005).
struct RecordsView: View {
    @Environment(AppModel.self) private var model
    @State private var isShowingWods = false

    var body: some View {
        List {
            Section {
                Picker("Records", selection: $isShowingWods) {
                    Text("Lifts").tag(false)
                    Text("WODs").tag(true)
                }
                .pickerStyle(.segmented)
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
            if let log = model.log {
                if isShowingWods { wods(log) } else { lifts(log) }
            }
        }
        .navigationTitle("Records")
    }

    @ViewBuilder private func lifts(_ log: Log) -> some View {
        let olympic = log.olympic
        if olympic.contains(where: { $0.best != nil }) {
            Section { TotalTile(lifts: olympic) }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.rubber)
        }
        Section {
            ForEach(log.otherLifts) { exercise in
                let bests = log.bests[exercise.id], top = bests?.heaviest
                NavigationLink(value: Route.records(exercise.id)) {
                    HStack {
                        InfoRow(title: exercise.name, detail: top.map { "\($0.reps == 1 ? "Single" : "\($0.reps) reps"), \(dayText($0.performedOn))" } ?? "Bodyweight")
                        Sparkline(values: Array(log.topWeights(exercise.id).suffix(12)))
                        Text(top.map { "\(plain($0.weightKg)) kg" } ?? "\(bests?.bestRepsBodyweight ?? 0) reps").fontWeight(.medium).monospacedDigit()
                    }
                }
            }
            if log.bests.isEmpty { Text("Log a lift to see records here").foregroundStyle(.secondary) }
        }
    }

    @ViewBuilder private func wods(_ log: Log) -> some View {
        let done = log.wods.filter { wod in log.results.contains { $0.wodId == wod.id } }
        Section {
            ForEach(done) { wod in
                let best = log.bestResults(of: wod.id), count = log.results.count { $0.wodId == wod.id }
                Button { model.wodDraft = WodDraft(session: nil, today: calendarDay(.now), wod: wod) } label: {
                    InfoRow(title: wod.name, detail: best.map { "\($0.scaleName) \($0.score) (\(shortDay($0.performedOn)))" }.joined(separator: " · ") + " · \(count) logged",
                            value: best.first?.score ?? "")
                }
                .tint(.primary)
                .accessibilityHint("Logs it again")
            }
            if done.isEmpty { Text("Log a benchmark or a saved WOD to see your bests here").foregroundStyle(.secondary) }
        }
    }
}

private struct TotalTile: View {
    let lifts: [(exercise: Exercise, best: RepMax?)]

    var body: some View {
        let both = lifts.compactMap(\.best)
        HStack(alignment: .top, spacing: 0) {
            ForEach(lifts, id: \.exercise.id) { lift in
                NavigationLink(value: Route.records(lift.exercise.id)) {
                    cell(lift.exercise.name, lift.best.map { plain($0.weightKg) }) {
                        if let best = lift.best { PlateStack(exercise: lift.exercise, weight: best.weightKg) }
                    }
                }
                .disabled(lift.best == nil)
            }
            cell("Total", both.count == 2 ? plain(both.reduce(0) { $0 + $1.weightKg }) : nil) {
                Text(both.count == 2 ? "kg" : "Log both lifts").font(.footnote).foregroundStyle(.white.opacity(0.7))
            }
        }
        .buttonStyle(.plain)
        .navigationLinkIndicatorVisibility(.hidden)
    }

    private func cell(_ name: String, _ value: String?, @ViewBuilder _ under: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(name).font(.footnote).foregroundStyle(.white.opacity(0.7))
            Text(value ?? "–").font(.system(size: 34, weight: .semibold)).monospacedDigit().foregroundStyle(.white).minimumScaleFactor(0.6).lineLimit(1)
            under().frame(height: 20)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

private struct Sparkline: View {
    let values: [Double]

    var body: some View {
        if values.count > 1 {
            Chart(Array(values.enumerated()), id: \.offset) { index, value in
                LineMark(x: .value("Day", index), y: .value("kg", value)).foregroundStyle(.secondary)
            }
            .chartXAxis(.hidden).chartYAxis(.hidden)
            .chartYScale(domain: .automatic(includesZero: false))
            .frame(width: 56, height: 26)
            .accessibilityHidden(true)
        }
    }
}

/// One lift: best weight by reps, the top set of each day and a percentage table.
struct LiftRecordsView: View {
    @Environment(AppModel.self) private var model
    @AppStorage("bar") private var bar = 20.0
    @AppStorage("round") private var round = 1.0
    @State private var records: ExerciseRecords?
    @State private var problem: String?
    @State private var base = ""
    let id: Int

    var body: some View {
        if let log = model.log, let exercise = log.exercise(id) {
            let bests = log.bests[id], tops = records?.sessions.filter { $0.topWeightKg > 0 } ?? []
            List {
                Section { Text(headline(bests)).font(.title3.weight(.semibold)) }
                if let records {
                    Section {
                        Figures(items: [
                            ("Sessions", "\(records.sessions.count)"), ("Last session", records.sessions.last.map { shortDay($0.performedOn) } ?? "–"),
                            ("Last top set", records.sessions.last.flatMap { $0.topWeightKg > 0 ? "\(plain($0.topWeightKg)) kg" : nil } ?? "–"),
                        ])
                    }
                }
                Section {
                    ForEach(bests?.repMaxes ?? [], id: \.reps) { best in
                        HStack {
                            InfoRow(title: counted(best.reps, "rep"), detail: dayText(best.performedOn) + (best.rpe.map { " · RPE \(plain($0))" } ?? ""))
                            PlateStack(exercise: exercise, weight: best.weightKg)
                            Text("\(plain(best.weightKg)) kg").fontWeight(.medium).monospacedDigit()
                        }
                    }
                    if bests?.repMaxes.isEmpty != false { Text("No weighted working sets yet").foregroundStyle(.secondary) }
                } header: {
                    Text("Best weight by reps")
                } footer: {
                    Text("Heaviest working set you have logged for each rep count. No estimates.")
                }
                if !tops.isEmpty {
                    Section("Top set by session") {
                        Chart(tops) { top in
                            let day = calendarDate(top.performedOn) ?? .now
                            LineMark(x: .value("Day", day), y: .value("kg", top.topWeightKg))
                            PointMark(x: .value("Day", day), y: .value("kg", top.topWeightKg))
                        }
                        .chartYScale(domain: .automatic(includesZero: false))
                        .frame(height: 200)
                        .padding(.vertical, 8)
                    }
                } else if let problem {
                    Section { Text(problem).foregroundStyle(.red) }
                }
                percentages(exercise)
            }
            .navigationTitle(exercise.name)
            .navigationBarTitleDisplayMode(.inline)
            .onAppear { if base.isEmpty, let single = bests?.repMaxes.first(where: { $0.reps == 1 }) { base = plain(single.weightKg) } }
            .task {
                do { records = try await model.records(id) } catch { problem = error.localizedDescription }
            }
        } else {
            ContentUnavailableView("That exercise no longer exists", systemImage: "trophy")
        }
    }

    private func headline(_ bests: Bests?) -> String {
        if let single = bests?.repMaxes.first(where: { $0.reps == 1 }) { return "Best single \(plain(single.weightKg)) kg" }
        if let top = bests?.heaviest { return "Best \(plain(top.weightKg)) kg × \(top.reps)" }
        return bests?.bestRepsBodyweight.map { "Best set \($0) reps" } ?? "No records yet"
    }

    private func percentages(_ exercise: Exercise) -> some View {
        Section("Percentage table") {
            LabeledContent("Base kg") { TextField("Weight", text: $base).keyboardType(.decimalPad).multilineTextAlignment(.trailing) }
            Picker("Round to", selection: $round) { ForEach([0.5, 1, 2.5], id: \.self) { Text("\(plain($0)) kg").tag($0) } }
            if let base = parseNumber(base), base > 0 {
                ForEach(Array(stride(from: 50, through: 105, by: 5)), id: \.self) { percent in
                    let weight = (base * Double(percent) / 100 / round).rounded() * round
                    HStack {
                        Text("\(percent)%").foregroundStyle(.secondary).frame(width: 52, alignment: .leading)
                        Text("\(plain(weight)) kg").fontWeight(.medium)
                        Spacer()
                        if exercise.isBarbell { Text(load(weight)).font(.footnote).foregroundStyle(.secondary) }
                    }
                    .monospacedDigit()
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private func load(_ weight: Double) -> String {
        guard let load = PlateLoad(total: weight, bar: bar) else { return "under the bar" }
        return (load.plates.isEmpty ? "empty bar" : load.plates.map(plain).joined(separator: " · ")) + (load.left > 0 ? " +\(plain(load.left))" : "")
    }
}
