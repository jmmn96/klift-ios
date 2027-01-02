import KliftKit
import SwiftUI

/// What you did, right after you finish (klift ADR 0037, 0067): the muscles light up, then the records, each with a poster to share.
struct SummaryView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @ScaledMetric(relativeTo: .largeTitle) private var titleSize = 50.0
    @State private var isLit = false
    @State private var isShort = false
    let summary: SessionSummary
    /// Opens the routine editor once this screen is gone.
    let onRoutine: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: isShort ? 14 : 20) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(summary.session.name) done").font(.system(size: isShort ? titleSize * 0.8 : titleSize, weight: .semibold).width(.condensed)).lineLimit(2).minimumScaleFactor(0.6).accessibilityAddTraits(.isHeader)
                    if !worked.isEmpty { Text(worked).foregroundStyle(Color.quiet) }
                    if model.isWaiting { Text("Not saved yet. Klift keeps trying.").foregroundStyle(Color.quiet) }
                }
                if let type = model.log?.settings.bodyType, !summary.groups.isEmpty, !textSize.isAccessibilitySize {
                    HStack(spacing: 28) { ForEach([true, false], id: \.self) { BodyMap(isMale: type == "male", isFront: $0, work: summary.work) { _ in } } }
                        .frame(height: isShort ? 190 : summary.records.count > 1 ? 230 : 290).frame(maxWidth: .infinity)
                        .saturation(isLit ? 1 : 0).opacity(isLit ? 1 : 0.6) // what was worked turns red
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
                figures
                ForEach(summary.records) { RecordRow(record: $0) }
            }
            .padding(.horizontal, 20)
            .padding(.top, isShort ? 16 : 28)
            .padding(.bottom, 16)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 10) {
                if model.log?.canBecomeRoutine(summary.id) == true {
                    Button("Save as routine", systemImage: "list.bullet.rectangle") { onRoutine(); dismiss() }.buttonStyle(QuietButton())
                }
                Button { dismiss() } label: {
                    Text("Done").font(.title3.weight(.semibold)).foregroundStyle(Color.rubber).frame(maxWidth: .infinity, minHeight: 60).background(.white, in: .capsule)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 20).padding(.vertical, 8)
            .background(Color.rubber)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.rubber.ignoresSafeArea())
        .environment(\.colorScheme, .dark)
        .onGeometryChange(for: Bool.self) { $0.size.height < 700 } action: { isShort = $0 }
        .sensoryFeedback(.success, trigger: isLit)
        .task {
            if !reducesMotion { try? await Task.sleep(for: .seconds(0.45)) } // the page comes up first
            withAnimation(reducesMotion ? nil : .easeOut(duration: 0.9)) { isLit = true }
        }
    }

    /// "Back, hamstrings and biceps"
    private var worked: String {
        let names = listed(summary.groups.map { $0.name.lowercased() })
        return names.prefix(1).uppercased() + names.dropFirst()
    }

    private var figures: some View {
        let day = NumberFormatter.localizedString(from: summary.dayOfWeek as NSNumber, number: .ordinal)
        let items = [(summary.session.minutes.map(duration), String(localized: "time")),
                     (summary.sets > 0 ? "\(summary.sets)" : nil, summary.sets == 1 ? String(localized: "set") : String(localized: "sets")),
                     (summary.wods > 0 ? "\(summary.wods)" : nil, summary.wods == 1 ? String(localized: "WOD") : String(localized: "WODs")),
                     (summary.dayOfWeek > 0 ? day : nil, String(localized: "day this week"))]
        let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
        return VStack(alignment: .leading, spacing: isShort ? 12 : 18) {
            layout {
                ForEach(items.filter { $0.0 != nil }, id: \.1) { value, name in
                    VStack(alignment: .leading, spacing: 0) {
                        Text(value ?? "").font(.system(size: isShort ? 36 : 46, weight: .semibold).width(.condensed)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
                        Text(name).font(.subheadline).foregroundStyle(Color.quiet)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                }
            }
            Rectangle().fill(.white).frame(height: 2)
        }
    }
}

private struct RecordRow: View {
    let record: Celebration

    var body: some View {
        HStack(alignment: .bottom, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                ThreeLights(size: 16)
                Text("\(record.title) \(record.big) \(record.unit)".trimmingCharacters(in: .whitespaces)).font(.system(.title, weight: .semibold).width(.condensed)).lineLimit(2).minimumScaleFactor(0.7)
                Text([String(localized: "A new best"), record.since].filter { !$0.isEmpty }.joined(separator: ". ")).font(.subheadline).foregroundStyle(Color.quiet)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("New record: \(record.title), \(record.big) \(record.unit)")
            ShareRecord(record: record) { Image(systemName: "square.and.arrow.up").font(.headline).foregroundStyle(.white).frame(width: 52, height: 52).background(.white.opacity(0.14), in: .circle) }.buttonStyle(.plain)
        }
    }
}
