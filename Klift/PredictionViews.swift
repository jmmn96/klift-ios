import Charts
import KliftKit
import SwiftUI

/// On the Run tab: what your runs point to, next to your goal (klift ADR 0074).
struct PredictionRows: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let found = model.predictions {
            let goal = found.goal?.timeS == nil || found.basedOn == nil ? nil : found.goal
            HomeSection(String(localized: "Race prediction"), detail: goal.map { [$0.race.name, $0.raceOn.map(shortDay)].compactMap(\.self).joined(separator: ", ") } ?? "") {
                if found.basedOn == nil { PredictionNeeds().padding(.vertical, 12).homeRow() } else {
                    if goal != nil { GoalTimes(found: found).padding(.vertical, 16).homeRow() }
                    else if let time = found.time(for: found.trendRace) { TimeRow(time: time).padding(.vertical, 8).homeRow() }
                    SheetLink(String(localized: "All distances"), to: .predictions)
                }
            }
        } else if let problem = model.predictionsProblem {
            HomeSection(String(localized: "Race prediction")) {
                Problem(problem).homeRow()
                Button("Try again", systemImage: "arrow.clockwise") { Task { await model.loadPredictions() } }.buttonStyle(.plain).homeRow()
            }
        }
    }
}

/// Your goal and what your runs point to, large, next to each other.
struct GoalTimes: View {
    @Environment(\.dynamicTypeSize) private var textSize
    let found: RacePredictions

    var body: some View {
        if let goal = found.goal, let chosen = goal.timeS, let pace = goal.paceS, let predicted = found.time(for: goal.race) {
            let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
            VStack(alignment: .leading, spacing: 14) {
                layout {
                    time(String(localized: "Your goal"), clock(chosen), "\(clock(pace)) /km")
                    time(String(localized: "Predicted"), clock(predicted.timeS), predicted.pace)
                }
                if let text = found.comparison { Text(text).font(.subheadline) }
            }
        }
    }

    private func time(_ title: String, _ time: String, _ pace: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.footnote).foregroundStyle(Color.quiet)
            Text(time).font(.board(.largeTitle)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
            Text(pace).font(.subheadline).monospacedDigit().foregroundStyle(Color.quiet)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

private struct PredictionNeeds: View {
    var body: some View { Text("Needs a race, or three easy runs of 3 km or more, in the last six weeks.").foregroundStyle(Color.quiet) }
}

private struct TimeRow: View {
    let time: RacePredictions.Time
    var body: some View { InfoRow(title: time.race.name, detail: "\(time.pace) · \(time.range)", value: clock(time.timeS)) }
}

/// The time and the pace you chose next to the ones your runs point to.
private struct GoalComparison: View {
    let found: RacePredictions

    var body: some View {
        if let goal = found.goal, let chosen = goal.timeS, let pace = goal.paceS, let predicted = found.time(for: goal.race) {
            VStack(alignment: .leading, spacing: 12) {
                Text([goal.race.name, goal.raceOn.map(shortDay)].compactMap(\.self).joined(separator: ", ")).font(.headline)
                Figures(items: [(String(localized: "Your goal"), clock(chosen)), (String(localized: "Predicted"), clock(predicted.timeS))])
                Figures(items: [(String(localized: "Goal pace"), "\(clock(pace)) /km"), (String(localized: "Predicted pace"), predicted.pace)])
                if let text = found.comparison {
                    Label(text, systemImage: goal.verdict == "ahead" ? "checkmark.circle" : goal.verdict == "too_fast" ? "exclamationmark.triangle" : "arrow.up.right").font(.subheadline)
                }
            }
            .padding(.vertical, 4)
        }
    }
}

/// Every distance, what the times come from, and how the prediction moved.
struct PredictionsView: View {
    @Environment(AppModel.self) private var model
    @State private var isChangingGoal = false

    var body: some View {
        List {
            if let found = model.predictions, found.basedOn != nil {
                if found.goal?.timeS != nil { Section { GoalComparison(found: found) } }
                Section {
                    ForEach(found.races) { TimeRow(time: $0) }
                } header: {
                    Text("All distances")
                } footer: {
                    Note { Text("\(source(found)) A half or full marathon only goes like this if you train for the distance.") }
                }
                if found.points.count > 1 {
                    Section { TrendChart(points: found.points) } header: { Text("\(found.trendRace.name), last 12 weeks") } footer: { Note { Text("Lower is faster.") } }
                }
            } else if let problem = model.predictionsProblem {
                Problem(problem)
                Button("Try again", systemImage: "arrow.clockwise") { Task { await model.loadPredictions() } }
            } else { PredictionNeeds() }
            if model.log?.plansRuns == true {
                Section { Button(model.predictions?.goal?.timeS == nil ? "Set a goal time" : "Change goal", systemImage: "flag.checkered") { isChangingGoal = true } }
            }
        }
        .navigationTitle("Race prediction")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: model.predictionBasis) { await model.loadPredictions() }
        .sheet(isPresented: $isChangingGoal) { HelpForm(model.log?.profile) }
    }

    private func source(_ found: RacePredictions) -> String {
        if let race = found.raceId.flatMap({ model.log?.run($0) }) { return String(localized: "From your race of \(shortDay(race.performedOn)), \(kilometres(race.distanceM)) in \(clock(race.durationS)).") }
        return String(localized: "From \(counted(found.runs, .easyRun)) in the last six weeks. A race makes it more exact.")
    }
}

private struct TrendChart: View {
    let points: [RacePredictions.Point]

    var body: some View {
        Chart(points) { point in
            let day = calendarDate(point.day) ?? .now
            LineMark(x: .value("Day", day), y: .value("Time", point.timeS), series: .value("Part", point.part)).foregroundStyle(Color.accentColor)
            PointMark(x: .value("Day", day), y: .value("Time", point.timeS)).foregroundStyle(Color.accentColor).symbolSize(24)
                .accessibilityLabel(shortDay(point.day)).accessibilityValue(clock(point.timeS))
        }
        .chartYScale(domain: .automatic(includesZero: false))
        .chartYAxis {
            AxisMarks { mark in
                AxisGridLine()
                if let seconds = mark.as(Int.self) { AxisValueLabel { Text(clock(seconds)).monospacedDigit() } }
            }
        }
        .frame(height: 180)
        .padding(.vertical, 8)
    }
}

// MARK: How a run was

/// Asks about the newest run from your watch: how hard it was says if it was really easy. Gone once you answer, or after three days.
struct RunQuestion: View {
    @Environment(AppModel.self) private var model
    @AppStorage("skippedRun") private var skipped = ""

    var body: some View {
        if !model.isCopy, let log = model.log, log.showsRuns, let run = log.runToRate(now: model.now, skipped: skipped) {
            Section {
                VStack(alignment: .leading, spacing: 12) {
                    Text("How was your run?").font(.headline)
                    Text("\(run.name), \(kilometres(run.distanceM)) · \(dayText(run.performedOn))").foregroundStyle(Color.quiet)
                    HStack {
                        Button("Answer") { model.ratingRun = run }.filledAction()
                        Button("Not now") { withAnimation { skipped = run.id.uuidString } }.buttonStyle(.bordered)
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }
}

/// Two taps: how hard it was, and how you felt. One of them is enough.
struct RunRatingView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let run: Run
    @State private var rpe: Int?
    @State private var feel: RunFeel?

    var body: some View {
        NavigationStack {
            Form {
                if let problem = model.problem { Problem(problem) }
                Section { InfoRow(title: run.name, detail: "\(dayText(run.performedOn)) · \(clock(run.durationS)) · \(run.pace)", value: kilometres(run.distanceM)) }
                Section {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 5), spacing: 8) { ForEach(1...10, id: \.self, content: number) }
                        .buttonStyle(.plain)
                        .padding(.vertical, 4)
                } header: {
                    Text("How hard was it? RPE")
                } footer: {
                    Note { Text(rpe.map(effortText) ?? String(localized: "1 is very easy, 10 is all you had.")) } // one line both ways, so nothing moves on a tap
                }
                Section("How did you feel?") {
                    ForEach(RunFeel.allCases.reversed()) { choice in
                        Button { feel = feel == choice ? nil : choice } label: {
                            HStack {
                                Text(choice.name)
                                Spacer()
                                if feel == choice { Image(systemName: "checkmark").accessibilityHidden(true) }
                            }
                            .contentShape(.rect)
                        }
                        .tint(.primary)
                        .accessibilityAddTraits(feel == choice ? .isSelected : [])
                    }
                }
            }
            .disabled(model.isBusy)
            .navigationTitle("How was your run?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { Task { if await model.rate(run, rpe: rpe, feel: feel) { dismiss() } } }.disabled(model.isBusy || rpe == nil && feel == nil)
                }
            }
        }
        .interactiveDismissDisabled(model.isBusy)
        .onAppear { model.problem = nil }
    }

    private func number(_ value: Int) -> some View {
        let isOn = rpe == value
        return Button { rpe = isOn ? nil : value } label: {
            Text("\(value)").font(.headline).monospacedDigit()
                .foregroundStyle(isOn ? AnyShapeStyle(Color(.systemBackground)) : AnyShapeStyle(.primary))
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(isOn ? AnyShapeStyle(.primary) : AnyShapeStyle(Color.quiet.opacity(0.15)), in: .capsule)
                .contentShape(.capsule)
        }
        .accessibilityLabel("RPE \(value), \(effortText(value))")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
