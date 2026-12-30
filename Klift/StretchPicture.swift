import KliftKit
import SwiftUI

/// A stretch as a drawing, in your colour (klift ADR 0068). It shows the side you are on: `side` turns it around. What it says is in the text next to it,
/// so VoiceOver skips it.
struct StretchPicture: View {
    let id: String
    var side: Side?
    var suit: Color

    init(_ id: String, side: Side? = nil, suit: Color) { (self.id, self.side, self.suit) = (id, side, suit) }

    var body: some View {
        if let drawing = Self.drawing(id) {
            let box = drawing.box, isTurned = side == (StretchData.left.contains(id) ? .right : .left)
            Canvas { context, size in
                let scale = size.width / box.width
                context.concatenate(CGAffineTransform(a: isTurned ? -scale : scale, b: 0, c: 0, d: scale, tx: isTurned ? box.maxX * scale : -box.minX * scale, ty: -box.minY * scale))
                let ink = LifterInk(suit: suit)
                for layer in drawing.layers { ink.draw(layer, in: context) }
            }
            .aspectRatio(box.width / box.height, contentMode: .fit)
            .accessibilityHidden(true)
        }
    }

    private struct Drawing { let box: CGRect; let layers: [LifterDrawing.Layer] }
    /// Reading the text takes a moment, so it is done once.
    private static var known: [String: Drawing] = [:]

    private static func drawing(_ id: String) -> Drawing? {
        if let drawing = known[id] { return drawing }
        guard let data = StretchData.drawings[id], let box = StretchData.boxes[id], box.count == 4 else { return nil }
        let drawing = Drawing(box: CGRect(x: box[0], y: box[1], width: box[2], height: box[3]), layers: LifterDrawing.read(data))
        known[id] = drawing
        return drawing
    }
}
