import KliftKit
import SwiftUI

/// Klift's mark: two plates and a K, as in the app icon.
struct KliftMark: View {
    /// The colours of its plates. Without them they have the colour of the K.
    var first: Color?
    var second: Color?

    var body: some View {
        Canvas { context, size in
            context.concatenate(CGAffineTransform(a: size.width / 320, b: 0, c: 0, d: size.height / 344, tx: -96 * size.width / 320, ty: -84 * size.height / 344))
            context.fill(Path(roundedRect: CGRect(x: 109, y: 96, width: 60, height: 320), cornerRadius: 10), with: first.map { .color($0) } ?? .style(.foreground))
            context.fill(Path(roundedRect: CGRect(x: 181, y: 136, width: 36, height: 240), cornerRadius: 9), with: second.map { .color($0) } ?? .style(.foreground))
            context.fill(Path(svg: "M235 256L335 136L403 136L303 256L403 376L335 376Z"), with: .style(.foreground))
        }
        .aspectRatio(320 / 344, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

/// A record to share, in your colour (klift ADR 0067): always a real one. It holds what is on the screen, your name if you gave one, and nothing else.
struct RecordPoster: View {
    let record: Celebration
    let me: Me
    static let size = CGSize(width: 432, height: 540)

    var body: some View {
        // On a light colour the lights and the lifter's skin would not be seen: then the ground is dark, and your colour is what the lifter wears
        let isLight = me.colour.isLight
        VStack(spacing: 0) {
            ZStack(alignment: .topLeading) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .top, spacing: 16) {
                        Text(record.title).font(.system(size: 54, weight: .semibold).width(.condensed)).lineLimit(2).minimumScaleFactor(0.5)
                        Spacer(minLength: 0)
                        KliftMark().frame(height: 46)
                    }
                    BigNumber(record.big, size: 176).padding(.top, 20)
                    if !record.unit.isEmpty { Text(record.unit).font(.system(size: 48, weight: .semibold).width(.condensed)).padding(.top, 14) }
                    ThreeLights(size: 34, isLive: false).padding(.top, 14)
                    if !record.since.isEmpty { Text(record.since).font(.system(size: 18, weight: .semibold)).padding(.top, 16).frame(maxWidth: 200, alignment: .leading) }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 28).padding(.top, 24)
                Lifter(pose: .pull, suit: isLight ? me.colour.color : .rubber).frame(height: 222).padding(.trailing, 14).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(isLight ? Color.mat : me.colour.color)
            HStack {
                Text(me.name.trimmed).lineLimit(1)
                Spacer()
                Text(fullDay(record.day)).foregroundStyle(Color.quietOnDark)
            }
            .font(.system(size: 16, weight: .medium))
            .padding(.horizontal, 28).frame(height: 56).background(Color.rubber)
        }
        .foregroundStyle(.white)
        .frame(width: Self.size.width, height: Self.size.height)
        .dynamicTypeSize(.large) // a picture is the same for everyone who gets it
        .environment(\.colorScheme, .dark)
    }
}

/// Drawn on the phone. It leaves the phone only through the share sheet.
func picture(of view: some View) -> Image? {
    let renderer = ImageRenderer(content: view)
    renderer.scale = 3
    return renderer.uiImage.map(Image.init(uiImage:))
}

/// Opens the share sheet with the poster of a record.
struct ShareRecord<Label: View>: View {
    @Environment(AppModel.self) private var model
    @State private var image: Image?
    let record: Celebration
    @ViewBuilder let label: Label

    var body: some View {
        Group {
            if let image {
                ShareLink(item: image, preview: SharePreview("\(record.title): \(record.big) \(record.unit)", image: image)) { label }
            } else {
                Button {} label: { label }.disabled(true)
            }
        }
        .accessibilityLabel("Share \(record.title)")
        .task(id: model.me) { image = picture(of: RecordPoster(record: record, me: model.me)) }
    }
}
