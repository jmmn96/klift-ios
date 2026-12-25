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
                            Text(plain((sets * 10).rounded() / 10)).font(.system(size: 64, weight: .semibold).width(.condensed)).monospacedDigit()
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
                    ForEach(work.sources[muscle] ?? []) { InfoRow(title: $0.name, detail: [$0.isWod ? "WOD" : nil, $0.isPrimary ? nil : "Counted half"].compactMap(\.self).joined(separator: " · "), value: plain(($0.sets * 10).rounded() / 10)) }
                    if work.sources[muscle] == nil { Text("Nothing in the last 7 days").foregroundStyle(Color.quiet) }
                }
                Section("Exercises for it") {
                    ForEach(log.exercises(for: muscle).prefix(12)) { exercise in
                        NavigationLink(value: Route.exercise(exercise.id)) {
                            InfoRow(title: exercise.name, value: log.bests[exercise.id]?.heaviest.map { "\(plain($0.weightKg)) kg × \($0.reps)" } ?? "")
                        }
                    }
                }
            }
            .navigationTitle(muscle.name)
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
