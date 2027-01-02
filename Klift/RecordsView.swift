import Charts
import KliftKit
import SwiftUI

/// Every record. Real rep maxes only, never estimates (klift ADR 0005).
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
        .navigationBarTitleDisplayMode(.inline)
    }

    private func lifts(_ log: Log) -> some View {
        Section {
            ForEach(log.olympic.filter { $0.best != nil }.map(\.exercise) + log.otherLifts) { LiftProgressRow(exercise: $0, log: log) }
            if log.bests.isEmpty { Text("Log a lift to see records here").foregroundStyle(Color.quiet) }
        }
    }

    @ViewBuilder private func wods(_ log: Log) -> some View {
        let done = log.wods.filter { wod in log.results.contains { $0.wodId == wod.id } }
        Section {
            ForEach(done) { wod in
                let best = log.bestResults(of: wod.id), count = log.results.count { $0.wodId == wod.id }
                Button { model.wodDraft = WodDraft(session: nil, today: calendarDay(.now), wod: wod) } label: {
                    InfoRow(title: wod.name, detail: best.map { "\($0.scaleName) \($0.shownScore) (\(shortDay($0.performedOn)))" }.joined(separator: " · ") + " · " + (count > 1 ? String(localized: "\(count) logged") : String(localized: "1 logged")),
                            value: best.first?.shownScore ?? "")
                }
                .tint(.primary)
                .accessibilityHint("Logs it again")
            }
            if done.isEmpty { Text("Log a benchmark or a saved WOD to see your bests here").foregroundStyle(Color.quiet) }
        }
    }
}

/// One lift: its record on the bar, how it moved, the work it got, and last time's sets.
struct LiftRecordsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var textSize
    @AppStorage("bar") private var bar = 20.0
    @ScaledMetric(relativeTo: .largeTitle) private var bigSize = 72.0
    @State private var records: ExerciseRecords?
    @State private var problem: String?
    let id: Int

    var body: some View {
        if let log = model.log, let exercise = log.exercise(id) {
            let tops = records?.sessions.filter { $0.topWeightKg > 0 } ?? [], work = log.work(of: id, now: .now)
            List {
                Section { best(exercise, log.bests[id]) }.listRowBackground(Color.rubber)
                if !tops.isEmpty { topSets(tops, log.recordChange(of: id, now: .now)) } else if let problem { Section { Problem(problem) } }
                if work.weeks.contains(where: { $0.kg > 0 }) { self.work(work) }
                if let last = log.lastTime(id) { lastTime(last) }
                Section {
                    NavigationLink("Best weight by \(exercise.countName)", value: Route.bestByReps(id))
                    if exercise.step != nil, !exercise.timed { NavigationLink("Percentages", value: Route.percentages(id)) }
                    NavigationLink("How it's done", value: Route.exercise(id))
                }
            }
            .listSectionSpacing(20)
            .navigationTitle(exercise.shownName)
            .navigationBarTitleDisplayMode(.inline)
            .task {
                do { records = try await model.records(id) } catch { problem = error.localizedDescription }
            }
        } else {
            ContentUnavailableView("That exercise no longer exists", systemImage: "trophy")
        }
    }

    private func best(_ exercise: Exercise, _ bests: Bests?) -> some View {
        let top = bests?.heaviest, reps = bests?.bestRepsBodyweight
        return VStack(alignment: .leading, spacing: 10) {
            if top != nil || reps != nil {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(top.map { shown($0.weightKg) } ?? "\(reps ?? 0)").font(.system(size: bigSize, weight: .semibold).width(.condensed)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
                    Text(top.map { "kg × \(exercise.times($0.reps))" } ?? (exercise.timed ? "s" : String(localized: "reps"))).font(.title3).foregroundStyle(Color.quiet)
                }
                .accessibilityElement(children: .combine)
                if exercise.isBarbell, let top, let load = PlateLoad(total: top.weightKg, bar: bar) { BarView(plates: load.plates) }
                Text(top.map { String(localized: "Record, \(dayText($0.performedOn))") + ($0.rpe.map { " · RPE \(shown($0))" } ?? "") } ?? (exercise.timed ? String(localized: "Your longest without weight") : String(localized: "Your best set without weight"))).font(.subheadline).foregroundStyle(Color.quiet)
            } else {
                Text("No records yet").font(.title2.weight(.semibold))
                Text("They start with the first working set you log.").font(.subheadline).foregroundStyle(Color.quiet)
            }
        }
        .foregroundStyle(.white)
        .padding(.vertical, 8)
        .environment(\.colorScheme, .dark)
    }

    private func topSets(_ tops: [ExerciseRecords.Top], _ change: RecordChange?) -> some View {
        Section {
            Chart(tops) { top in
                let day = calendarDate(top.performedOn) ?? .now
                LineMark(x: .value("Day", day), y: .value("kg", top.topWeightKg)).lineStyle(.init(lineWidth: 2.5, lineCap: .round))
                PointMark(x: .value("Day", day), y: .value("kg", top.topWeightKg)).symbolSize(top.id == tops.last?.id ? 80 : 24)
                    .annotation(position: .top, spacing: 4, overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                        if top.id == tops.last?.id { board(shown(top.topWeightKg)) }
                    }
            }
            .chartYScale(domain: .automatic(includesZero: false))
            .chartXAxis(.hidden)
            .chartYAxis { AxisMarks(values: .automatic(desiredCount: 3)) }
            .chartXScale(range: .plotDimension(startPadding: 6, endPadding: 14)) // or the last dot covers the number next to it
            .frame(height: 170)
            .padding(.top, 8)
            .listRowSeparator(.hidden, edges: .bottom)
            HStack { // two dates, not on the axis: there the last one was cut off
                Text(tops.first.map { shortDay($0.performedOn) } ?? "")
                Spacer()
                if tops.count > 1 { Text(tops.last.map { shortDay($0.performedOn) } ?? "") }
            }
            .font(.footnote).foregroundStyle(Color.quiet).padding(.trailing, 40).accessibilityHidden(true)
        } header: {
            Text("Top set of each session")
        } footer: {
            Note { Text([change?.text, counted(tops.count, .session)].compactMap(\.self).joined(separator: " · ")) }
        }
    }

    /// Weight times reps. More work is not a better record, so it never says "stronger" (klift ADR 0044).
    private func work(_ work: LiftWork) -> some View {
        Section {
            Chart(work.weeks) { week in
                BarMark(x: .value("Week", week.end), y: .value("kg", week.kg), width: .ratio(0.7)).cornerRadius(4)
                    .accessibilityLabel("Seven days up to \(shortDay(week.end))").accessibilityValue("\(kilos(week.kg)) kg")
            }
            .chartXAxis(.hidden)
            .chartYAxis { AxisMarks(values: .automatic(desiredCount: 3)) }
            .frame(height: 130)
            .padding(.top, 8)
            .listRowSeparator(.hidden, edges: .bottom)
            HStack { // not on the axis: a bar is too narrow for a date
                Text(work.weeks.first.map { shortDay($0.end) } ?? "")
                Spacer()
                Text("Now")
            }
            .font(.footnote).foregroundStyle(Color.quiet).padding(.trailing, 40).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                if let percent = work.percent { Text(percent == 0 ? String(localized: "As much as before") : percent > 0 ? String(localized: "\(percent)% more than before") : String(localized: "\(-percent)% less than before")).font(.headline) }
                Text("Last 5 weeks \(kilos(work.lately)) kg, the 5 before \(kilos(work.before)) kg").font(.subheadline).monospacedDigit().foregroundStyle(Color.quiet)
            }
            .accessibilityElement(children: .combine)
        } header: {
            Text("Work per week")
        } footer: {
            Note { Text("Weight × reps, without warm-ups") }
        }
    }

    private func kilos(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(0))) }

    private func lastTime(_ last: Entry) -> some View {
        Section("Last time, \(dayText(last.performedOn))") {
            LazyVGrid(columns: SetCell.columns(last.sets.count), spacing: 6) {
                ForEach(Array(last.sets.enumerated()), id: \.offset) { index, set in
                    SetCell(weight: set.weightKg, reps: last.exercise.times(set.reps), isWarmup: set.isWarmup)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel((set.isWarmup ? String(localized: "Set \(index + 1), warm-up") : String(localized: "Set \(index + 1)")) + ": "
                            + (set.weightKg > 0 ? String(localized: "\(shown(set.weightKg)) kg times \(last.exercise.times(set.reps))") : last.exercise.times(set.reps)))
                }
            }
            .padding(.vertical, 4)
            if !last.notes.isEmpty { Text(last.notes).foregroundStyle(Color.quiet) }
        }
    }
}

/// The heaviest working set for each number of reps.
struct BestByRepsView: View {
    @Environment(AppModel.self) private var model
    let id: Int

    var body: some View {
        if let log = model.log, let exercise = log.exercise(id) {
            let bests = log.bests[id]?.repMaxes ?? []
            List {
                Section {
                    ForEach(bests, id: \.reps) { best in
                        HStack {
                            InfoRow(title: exercise.timed ? exercise.count(best.reps) : counted(best.reps, .rep), detail: dayText(best.performedOn) + (best.rpe.map { " · RPE \(shown($0))" } ?? ""))
                            PlateStack(exercise: exercise, weight: best.weightKg)
                            board("\(shown(best.weightKg)) kg")
                        }
                    }
                    if bests.isEmpty { Text("No weighted working sets yet").foregroundStyle(Color.quiet) }
                } header: {
                    Text(exercise.shownName)
                }
            }
            .navigationTitle("Best weight by \(exercise.countName)")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

/// Weights to train with: percentages of a weight you choose, your best single at first.
struct PercentagesView: View {
    @Environment(AppModel.self) private var model
    @AppStorage("bar") private var bar = 20.0
    @AppStorage("round") private var round = 1.0
    @State private var base = ""
    let id: Int

    var body: some View {
        if let log = model.log, let exercise = log.exercise(id) {
            List { percentages(exercise) }
                .navigationTitle("Percentages")
                .navigationBarTitleDisplayMode(.inline)
                .onAppear { if base.isEmpty, let single = log.bests[id]?.repMaxes.first(where: { $0.reps == 1 }) { base = plain(single.weightKg) } } // data
        }
    }

    private func percentages(_ exercise: Exercise) -> some View {
        Section(exercise.shownName) {
            LabeledContent("Base kg") { TextField("Weight", text: $base.number).keyboardType(.decimalPad).multilineTextAlignment(.trailing) }
            Picker("Round to", selection: $round) { ForEach([0.5, 1, 2.5], id: \.self) { Text("\(shown($0)) kg").tag($0) } }
            if let base = parseNumber(base), base > 0 {
                ForEach(Array(stride(from: 50, through: 105, by: 5)), id: \.self) { percent in
                    let weight = (base * Double(percent) / 100 / round).rounded() * round
                    HStack {
                        Text("\(percent)%").foregroundStyle(Color.quiet).frame(width: 52, alignment: .leading)
                        board("\(shown(weight)) kg")
                        Spacer()
                        if exercise.isBarbell { Text(load(weight)).font(.footnote).foregroundStyle(Color.quiet) }
                    }
                    .monospacedDigit()
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private func load(_ weight: Double) -> String {
        guard let load = PlateLoad(total: weight, bar: bar) else { return String(localized: "under the bar") }
        return (load.plates.isEmpty ? String(localized: "empty bar") : load.plates.map(shown).joined(separator: " · ")) + (load.left > 0 ? " +\(shown(load.left))" : "")
    }
}
