import KliftKit
import SwiftUI

/// What you did, right after you finish (klift ADR 0037).
struct SummaryView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var textSize
    @AppStorage("bar") private var bar = 20.0
    let summary: SessionSummary
    /// Opens the routine editor once this screen is gone.
    let onRoutine: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(summary.session.name) done").font(.largeTitle.weight(.bold)).accessibilityAddTraits(.isHeader)
                    Text(summary.session.when).foregroundStyle(Color.quiet)
                    if model.isWaiting { Text("Not saved yet. Klift keeps trying.").foregroundStyle(Color.quiet) }
                }
                figures
                ForEach(Array(summary.records.enumerated()), id: \.element.id) { index, record in
                    RecordBlock(record: record, bar: bar, showsBar: index == 0)
                }
                worked
            }
            .padding(.horizontal, 20)
            .padding(.top, 32)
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
        .sensoryFeedback(.success, trigger: summary.id, condition: { _, _ in true })
    }

    private var figures: some View {
        let items = [(summary.session.minutes.map(duration), "time"), (summary.sets > 0 ? "\(summary.sets)" : nil, summary.sets == 1 ? "working set" : "working sets"),
                     (summary.lifts > 0 ? "\(summary.lifts)" : nil, summary.lifts == 1 ? "lift" : "lifts"), (summary.wods > 0 ? "\(summary.wods)" : nil, summary.wods == 1 ? "WOD" : "WODs")]
        let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
        return layout {
            ForEach(items.filter { $0.0 != nil }, id: \.1) { value, name in
                VStack(alignment: .leading, spacing: 0) {
                    board(value ?? "", .largeTitle).lineLimit(1).minimumScaleFactor(0.6)
                    Text(name).font(.subheadline).foregroundStyle(Color.quiet)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
            }
        }
    }

    @ViewBuilder private var worked: some View {
        let names = summary.groups.map { $0.name.lowercased() }.formatted(.list(type: .and)), day = "Training day \(summary.dayOfWeek) this week"
        let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 16)) : AnyLayout(HStackLayout(spacing: 20))
        layout {
            if let type = model.log?.settings.bodyType, !summary.groups.isEmpty {
                HStack(spacing: 10) { ForEach([true, false], id: \.self) { BodyMap(isMale: type == "male", isFront: $0, work: summary.work) { _ in } } }
                    .frame(height: 170).allowsHitTesting(false).accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 4) {
                if !names.isEmpty { Text(names.prefix(1).uppercased() + names.dropFirst()).font(.headline) }
                Text(day).font(.subheadline).foregroundStyle(Color.quiet)
            }
        }
    }
}

private struct RecordBlock: View {
    let record: Celebration
    let bar: Double
    let showsBar: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("New record: \(record.title)").font(.headline)
                Spacer(minLength: 8)
                if !record.gain.isEmpty { board(record.gain) }
            }
            if showsBar, let weight = record.barWeight, let load = PlateLoad(total: weight, bar: bar) { BarView(plates: load.plates) }
            HStack {
                board("\(record.big) \(record.unit)".trimmingCharacters(in: .whitespaces), .largeTitle)
                Spacer(minLength: 8)
                if let image = recordPicture(record, bar: bar) {
                    ShareLink(item: image, preview: SharePreview("\(record.title): \(record.big) \(record.unit)", image: image)) {
                        Image(systemName: "square.and.arrow.up").font(.headline).foregroundStyle(.white).frame(width: 48, height: 48).background(.white.opacity(0.14), in: .circle)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Share \(record.title)")
                }
            }
        }
        .padding(20)
        .background(.white.opacity(0.08), in: .rect(cornerRadius: 28))
    }
}
