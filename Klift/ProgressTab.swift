import Charts
import KliftKit
import SwiftUI

/// "Am I getting better?" on one screen (klift ADR 0037 and 0044). Each part opens its own screen.
struct ProgressTab: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let hasTotal = model.log?.olympic.contains { $0.best != nil } == true
        Page(isTitleInTop: !hasTotal) {
            if let log = model.log {
                if log.bests.isEmpty, log.results.isEmpty, log.runs.isEmpty, log.bodyweight.isEmpty, stretchGoal(log) == nil {
                    ContentUnavailableView("Nothing to compare yet", systemImage: "chart.line.uptrend.xyaxis", description: Text("Log a lift on Today. Your records show up here."))
                }
                lifts(log)
                muscles(log)
                stretching(log)
                weight(log)
                if log.showsRuns { running(log) }
            }
        } top: {
            if hasTotal, let log = model.log { TotalBoard(lifts: log.olympic) } else { Text("Progress").font(.system(.largeTitle, weight: .bold).width(.condensed)).accessibilityAddTraits(.isHeader) }
        }
        .navigationTitle("Progress")
    }

    @ViewBuilder private func lifts(_ log: Log) -> some View {
        let all = log.otherLifts
        if !log.bests.isEmpty || !log.results.isEmpty {
            Section {
                ForEach(all.prefix(5)) { LiftProgressRow(exercise: $0, log: log) }
                NavigationLink(value: Route.allRecords) { Text(all.count > 5 ? "All \(all.count) lifts, and WODs" : "All records, and WODs") }
            } header: {
                Heading(String(localized: "Records"))
            }
        }
    }

    private func muscles(_ log: Log) -> some View {
        let work = MuscleWork(log, days: 7, until: .now), worked = work.sets.count { $0.value > 0 }
        return Section(titled: String(localized: "Muscles")) {
            NavigationLink(value: Route.muscles) {
                let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(spacing: 20))
                layout {
                    if let type = log.settings.bodyType {
                        HStack(spacing: 10) {
                            ForEach([true, false], id: \.self) { BodyMap(isMale: type == "male", isFront: $0, work: work) { _ in }.allowsHitTesting(false) }
                        }
                        .frame(height: 150).accessibilityHidden(true)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(worked) of \(Muscle.allCases.count) worked").font(.headline)
                        Text("in the last 7 days").font(.subheadline).foregroundStyle(Color.quiet)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    /// The goal of the plan, or the one that was measured last.
    private func stretchGoal(_ log: Log) -> StretchGoal? { log.stretchPlan?.goal ?? log.stretching?.checks.last?.goal }

    @ViewBuilder private func stretching(_ log: Log) -> some View {
        if let goal = stretchGoal(log) {
            let progress = StretchProgress(log, goal: goal, now: model.now)
            Section(titled: String(localized: "Stretching")) {
                NavigationLink(value: Route.stretching) {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            if progress.toGo.isEmpty { Text(goal.name); Text("Not measured yet").font(.subheadline).foregroundStyle(Color.quiet) }
                            else {
                                board(ToGo.spoken(progress.toGo), .title)
                                Text([goal.name, progress.closerText ?? ""].filter { !$0.isEmpty }.joined(separator: ". ")).font(.subheadline).foregroundStyle(Color.quiet)
                            }
                        }
                        Spacer(minLength: 0)
                        Trend(values: progress.points.suffix(30).map(\.cm)).frame(width: 96, height: 40)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private func weight(_ log: Log) -> some View {
        let trend = WeightTrend(log.bodyweight)
        return Section(titled: String(localized: "Body weight")) {
            NavigationLink(value: Route.weight) {
                if let last = trend.points.last {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            board("\(oneDecimal(last.average)) kg", .title)
                            Text(trend.fourWeekChange.map { String(localized: "\(signed($0)) kg in 4 weeks") } ?? String(localized: "Average of 7 days")).font(.subheadline).foregroundStyle(Color.quiet)
                        }
                        Spacer(minLength: 0)
                        Trend(values: trend.points.suffix(30).map(\.average)).frame(width: 96, height: 40)
                    }
                    .accessibilityElement(children: .combine)
                } else {
                    Text("Weigh in")
                }
            }
        }
    }

    /// The weeks are the same as in the Calendar. This week is quieter, because it is still going.
    private func running(_ log: Log) -> some View {
        let weeks = log.runWeeks(now: .now), last = weeks.count - 1
        return Section {
            if weeks.allSatisfy({ $0.metres == 0 }) {
                Text("No runs in the last \(weeks.count) weeks").foregroundStyle(Color.quiet)
            } else {
                Chart(Array(weeks.enumerated()), id: \.offset) { index, week in
                    BarMark(x: .value("Week", shortDay(week.monday)), y: .value("km", Double(week.metres) / 1000), width: .ratio(0.7))
                        .foregroundStyle(index == last ? Color.quiet : Color.accentColor).cornerRadius(5)
                        .annotation(position: .top) { if week.metres > 0 { Text(shown((Double(week.metres) / 1000).rounded())).font(.footnote).monospacedDigit().foregroundStyle(Color.quiet) } }
                        .accessibilityLabel("Week of \(shortDay(week.monday))").accessibilityValue(kilometres(week.metres))
                }
                .chartYAxis(.hidden)
                .chartXAxis(.hidden)
                .frame(height: 140)
                .padding(.top, 8)
                .listRowSeparator(.hidden, edges: .bottom)
                HStack { // not on the axis: a bar is too narrow for a date
                    Text(shortDay(weeks[0].monday))
                    Spacer()
                    Text("This week")
                }
                .font(.footnote).foregroundStyle(Color.quiet).accessibilityHidden(true)
            }
        } header: {
            Heading(String(localized: "Running, km a week"))
        }
    }
}

/// The best total: the real snatch and clean & jerk added up (klift ADR 0022).
struct TotalBoard: View {
    @Environment(\.dynamicTypeSize) private var textSize
    @ScaledMetric(relativeTo: .largeTitle) private var bigSize = 72.0
    let lifts: [(exercise: Exercise, best: RepMax?)]

    var body: some View {
        let both = lifts.compactMap(\.best)
        VStack(alignment: .leading, spacing: 12) {
            if both.count == 2 {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(shown(both.reduce(0) { $0 + $1.weightKg })).font(.system(size: bigSize, weight: .semibold).width(.condensed)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
                    Text("kg total").font(.title3).foregroundStyle(Color.quiet)
                }
                .accessibilityElement(children: .combine)
            }
            let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(alignment: .top, spacing: 16))
            layout {
                ForEach(lifts, id: \.exercise.id) { lift in
                    NavigationLink(value: Route.records(lift.exercise.id)) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(lift.exercise.shownName).font(.subheadline).foregroundStyle(Color.quiet)
                            HStack(spacing: 10) {
                                Text(lift.best.map { shown($0.weightKg) } ?? "–").font(.board(.largeTitle)).monospacedDigit()
                                if let best = lift.best { PlateStack(exercise: lift.exercise, weight: best.weightKg) }
                            }
                            Text(lift.best.map { dayText($0.performedOn) } ?? String(localized: "Not logged yet")).font(.footnote).foregroundStyle(Color.quiet)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(.rect)
                        .accessibilityElement(children: .combine)
                    }
                    .disabled(lift.best == nil)
                }
            }
            .buttonStyle(.plain)
            .navigationLinkIndicatorVisibility(.hidden)
        }
        .padding(.top, 8)
    }
}

/// A lift with its record, and how that moved.
struct LiftProgressRow: View {
    @Environment(\.dynamicTypeSize) private var textSize
    let exercise: Exercise
    let log: Log

    var body: some View {
        let bests = log.bests[exercise.id], top = bests?.heaviest
        // The weight goes under the name with large text, or it is cut off
        let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 12))
        NavigationLink(value: Route.records(exercise.id)) {
            layout {
                VStack(alignment: .leading, spacing: 2) {
                    Text(exercise.shownName)
                    Text(log.recordChange(of: exercise.id, now: .now)?.text ?? top.map { dayText($0.performedOn) } ?? String(localized: "Bodyweight")).font(.subheadline).monospacedDigit().foregroundStyle(Color.quiet)
                }
                if !textSize.isAccessibilitySize {
                    Spacer(minLength: 0)
                    Trend(values: Array(log.topWeights(exercise.id).suffix(12))).frame(width: 64, height: 30)
                }
                board(top.map { exercise.text($0.weightKg, $0.reps) } ?? exercise.count(bests?.bestRepsBodyweight ?? 0)).lineLimit(1)
            }
            .accessibilityElement(children: .combine)
        }
    }
}

extension RecordChange {
    /// "+5 kg in 10 weeks"
    var text: String {
        let weeks = Log.progressWeeks, amount = shown(gain)
        if gain == 0 { return String(localized: "Same as \(weeks) weeks ago") }
        if isSeconds { return String(localized: "+\(amount) s in \(weeks) weeks") }
        if !isReps { return String(localized: "+\(amount) kg in \(weeks) weeks") }
        return gain > 1 ? String(localized: "+\(amount) reps in \(weeks) weeks") : String(localized: "+1 rep in \(weeks) weeks")
    }
}

/// A quiet line that ends in a dot: now. With fewer than four values it would only say up or down, and the row says that already.
struct Trend: View {
    let values: [Double]

    var body: some View {
        if values.count > 3 {
            Chart(Array(values.enumerated()), id: \.offset) { index, value in
                LineMark(x: .value("Day", index), y: .value("kg", value)).foregroundStyle(Color.quiet).lineStyle(.init(lineWidth: 2, lineCap: .round))
                if index == values.count - 1 { PointMark(x: .value("Day", index), y: .value("kg", value)).foregroundStyle(Color.accentColor).symbolSize(36) }
            }
            .chartXAxis(.hidden).chartYAxis(.hidden)
            .chartYScale(domain: .automatic(includesZero: false))
            .accessibilityHidden(true)
        }
    }
}

func oneDecimal(_ value: Double) -> String {
    let text = String(format: "%.1f", value)
    return Language.current == .spanish ? text.replacingOccurrences(of: ".", with: ",") : text
}
/// "+0.4", "−1.2" or "±0.0"
func signed(_ value: Double) -> String { "\(value > 0 ? "+" : value < 0 ? "−" : "±")\(oneDecimal(abs(value)))" }
