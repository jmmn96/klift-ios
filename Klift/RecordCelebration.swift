import KliftKit
import SwiftUI

/// Shows a new record when the screen it was saved from has closed. One saved from the lock screen waits for the app.
struct Celebrations: ViewModifier {
    @Environment(AppModel.self) private var model
    @State private var shown: Celebration?

    func body(content: Content) -> some View {
        content
            .task(id: model.celebration) {
                guard let new = model.celebration else { return }
                try? await Task.sleep(for: .seconds(0.7)) // the editor slides away first
                guard !Task.isCancelled else { return }
                (shown, model.celebration) = (new, nil)
            }
            .sheet(item: $shown) { RecordView(record: $0) }
    }
}

private struct RecordView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @AppStorage("bar") private var bar = 20.0
    @State private var loaded = 0
    @State private var isCounted = false
    let record: Celebration

    var body: some View {
        VStack(spacing: 20) {
            HStack {
                Spacer()
                if let image = recordPicture(record, bar: bar) {
                    ShareLink(item: image, preview: SharePreview("\(record.title): \(record.big) \(record.unit)", image: image)) {
                        Image(systemName: "square.and.arrow.up").font(.title3).frame(width: 44, height: 44).background(.white.opacity(0.16), in: .circle)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Share image")
                }
            }
            Spacer(minLength: 0)
            RecordCard(record: record, bar: bar, loaded: loaded, isCounted: isCounted)
            Spacer(minLength: 0)
            Button { dismiss() } label: { Text("Done").font(.title3.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 40) }.mainAction()
        }
        .padding(24)
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.rubber.ignoresSafeArea())
        .environment(\.colorScheme, .dark)
        .sensoryFeedback(.success, trigger: isCounted) { _, isDone in isDone }
        .task { await load() }
    }

    /// Plate by plate, then the number goes from the old best to the new one. Once, and not with Reduce Motion.
    private func load() async {
        let pairs = record.barWeight.flatMap { PlateLoad(total: $0, bar: bar) }?.plates.count ?? 0
        guard !reducesMotion else { return (loaded, isCounted) = (pairs, true) }
        try? await Task.sleep(for: .seconds(0.35)) // the sheet comes up first
        for pair in 0..<pairs {
            withAnimation(.spring(duration: 0.3, bounce: 0.1)) { loaded = pair + 1 }
            try? await Task.sleep(for: .seconds(0.14))
        }
        withAnimation(.snappy(duration: 0.5)) { isCounted = true }
    }
}

/// Drawn on the phone. It holds what the record card shows, and leaves the phone only through the share sheet.
func recordPicture(_ record: Celebration, bar: Double) -> Image? {
    let card = RecordCard(record: record, bar: bar).padding(40).frame(width: 360, height: 450).background(Color.rubber).foregroundStyle(.white).environment(\.colorScheme, .dark)
    let renderer = ImageRenderer(content: card)
    renderer.scale = 3
    return renderer.uiImage.map(Image.init(uiImage:))
}

private struct RecordCard: View {
    let record: Celebration
    let bar: Double
    /// The picture to share is always the finished one.
    var loaded: Int?
    var isCounted = true

    var body: some View {
        VStack(spacing: 10) {
            Text("New record").font(.headline).foregroundStyle(.white.opacity(0.7))
            Text(record.title).font(.title.weight(.semibold)).multilineTextAlignment(.center)
            if let weight = record.barWeight, let load = PlateLoad(total: weight, bar: bar) { BarView(plates: load.plates, loaded: loaded) }
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(isCounted ? record.big : record.from.map(plain) ?? record.big).contentTransition(.numericText(value: isCounted ? 1 : 0)).accessibilityLabel(record.big).font(.system(size: 88, weight: .semibold).width(.condensed)).monospacedDigit().minimumScaleFactor(0.5).lineLimit(1)
                if !record.unit.isEmpty { Text(record.unit).font(.title2.weight(.medium)).foregroundStyle(.white.opacity(0.7)) }
            }
            if !record.gain.isEmpty { Text(record.gain).font(.title2.weight(.semibold)) }
            Text("Old best: \(record.old)\(record.oldDay.map { ", \(fullDay($0))" } ?? "")").font(.subheadline).foregroundStyle(.white.opacity(0.7)).multilineTextAlignment(.center)
            Text(fullDay(record.day)).font(.subheadline).foregroundStyle(.white.opacity(0.7))
        }
        .accessibilityElement(children: .combine)
    }
}

/// "22 December 2026"
func fullDay(_ day: String) -> String { calendarDate(day)?.formatted(.dateTime.day().month(.wide).year()) ?? day }
