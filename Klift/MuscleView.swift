import Charts
import KliftKit
import SwiftUI

/// One muscle: its work this week and before, what worked it, and exercises for it.
struct MuscleView: View {
    private static let onBack: Set<Muscle> = [.rearDelts, .traps, .lats, .upperBack, .lowerBack, .triceps, .glutes, .hamstrings, .calves]

    @Environment(AppModel.self) private var model
    let muscle: Muscle

    var body: some View {
        if let log = model.log {
            let work = MuscleWork(log, days: 7, until: .now), sets = work.sets[muscle] ?? 0, weeks = log.weeks(of: muscle, now: .now)
            List {
                Section {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(setCount(sets)).font(.system(size: 64, weight: .semibold).width(.condensed)).monospacedDigit()
                            Text("of \(Int(work.target)) sets in the last 7 days").foregroundStyle(Color.quiet)
                        }
                        .accessibilityElement(children: .combine)
                        Spacer()
                        BodyMap(isMale: log.settings.bodyType != "female", isFront: !Self.onBack.contains(muscle), work: work, selected: muscle) { _ in }
                            .frame(height: 200).allowsHitTesting(false).accessibilityHidden(true)
                    }
                }
                Section("Sets a week") {
                    Chart(Array(weeks.enumerated()), id: \.offset) { index, week in
                        BarMark(x: .value("Week", shortDay(week.end)), y: .value("Sets", week.sets))
                            .foregroundStyle(index == weeks.count - 1 ? Color.kliftRed : Color(.systemGray3))
                    }
                    .chartXAxis { AxisMarks(values: [weeks.first, weeks.last].compactMap { $0.map { shortDay($0.end) } }) { AxisValueLabel() } }
                    .frame(height: 150)
                    .padding(.vertical, 8)
                }
                Section("What worked it") {
                    ForEach(work.sources[muscle] ?? []) { SourceRow(source: $0, detail: [$0.kind.label, $0.isPrimary ? nil : String(localized: "Counted half")].compactMap(\.self).joined(separator: " · ")) }
                    if work.sources[muscle] == nil { Text("Nothing in the last 7 days").foregroundStyle(Color.quiet) }
                }
                Section("Exercises for it") {
                    ForEach(log.exercises(for: muscle).prefix(12)) { exercise in
                        NavigationLink(value: Route.exercise(exercise.id)) {
                            InfoRow(title: exercise.shownName, value: log.bests[exercise.id]?.heaviest.map { exercise.text($0.weightKg, $0.reps) } ?? "")
                        }
                    }
                }
            }
            .navigationTitle(muscle.name)
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

/// A lift, WOD or run that worked a muscle, with its sets. A lift opens its exercise; a WOD or a run has no page.
struct SourceRow: View {
    let source: MuscleWork.Source
    let detail: String

    var body: some View {
        if let id = source.exerciseId {
            NavigationLink(value: Route.exercise(id)) { row }
        } else {
            row
        }
    }

    private var row: InfoRow { InfoRow(title: source.name, detail: detail, value: setCount(source.sets)) }
}

/// Sets with one decimal at most.
func setCount(_ value: Double) -> String { shown((value * 10).rounded() / 10) }
