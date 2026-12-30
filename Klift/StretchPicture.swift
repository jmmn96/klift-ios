import KliftKit
import SwiftUI

/// A stretch as a drawing, in your colour (klift ADR 0068). It shows the side you are on: `side` turns it around. What it says is in the text next to it,
/// so VoiceOver skips it. With `moves` it goes from where the stretch starts into the hold, again and again; else it shows the hold, and so it does with
/// Reduce Motion. While the app isn't in front it stands still.
struct StretchPicture: View {
    let id: String
    var side: Side?
    var suit: Color
    var moves = false
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    init(_ id: String, side: Side? = nil, suit: Color, moves: Bool = false) { (self.id, self.side, self.suit, self.moves) = (id, side, suit, moves) }

    var body: some View {
        if let drawing = Self.drawing(id) {
            let isTurned = side == (StretchData.left.contains(id) ? .right : .left)
            if moves, !reducesMotion {
                // Another stretch or side starts at its start
                MovingStretch(drawing: drawing, isTurned: isTurned, suit: suit).id("\(id) \(side?.rawValue ?? "")")
            } else {
                StretchCanvas(drawing: drawing, box: drawing.holdBox, depth: 1, isTurned: isTurned, suit: suit)
            }
        }
    }

    fileprivate struct Drawing {
        /// Around all frames, and around the hold.
        let box, holdBox: CGRect
        let frames: StretchFrames
    }
    /// Reading the text takes a moment, so it is done once.
    private static var known: [String: Drawing] = [:]

    private static func drawing(_ id: String) -> Drawing? {
        if let drawing = known[id] { return drawing }
        guard let data = StretchData.frames[id], let frames = StretchFrames(data), let box = rect(StretchData.boxes[id]), let hold = rect(StretchData.holdBoxes[id]) else { return nil }
        let drawing = Drawing(box: box, holdBox: hold, frames: frames)
        known[id] = drawing
        return drawing
    }

    private static func rect(_ box: [Double]?) -> CGRect? {
        guard let box, box.count == 4 else { return nil }
        return CGRect(x: box[0], y: box[1], width: box[2], height: box[3])
    }
}

private struct MovingStretch: View {
    @Environment(\.scenePhase) private var scene
    @State private var since = Date.now
    let drawing: StretchPicture.Drawing
    let isTurned: Bool
    let suit: Color

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: scene != .active)) { time in
            StretchCanvas(drawing: drawing, box: drawing.box, depth: StretchMotion.depth(after: time.date.timeIntervalSince(since)), isTurned: isTurned, suit: suit)
        }
    }
}

/// The drawing at one depth: 0 is where it starts, 1 is the hold.
private struct StretchCanvas: View {
    let drawing: StretchPicture.Drawing
    let box: CGRect
    let depth: Double
    let isTurned: Bool
    let suit: Color

    var body: some View {
        Canvas { context, size in
            let scale = size.width / box.width
            context.concatenate(CGAffineTransform(a: isTurned ? -scale : scale, b: 0, c: 0, d: scale, tx: isTurned ? box.maxX * scale : -box.minX * scale, ty: -box.minY * scale))
            let ink = LifterInk(suit: suit), numbers = drawing.frames.numbers(at: depth)
            var next = 0
            func point() -> CGPoint {
                defer { next += 2 }
                return CGPoint(x: numbers[next], y: numbers[next + 1])
            }
            for layer in drawing.frames.layers {
                let paths = layer.paths.map { commands in
                    var path = Path()
                    for command in commands {
                        switch command {
                        case "M": path.move(to: point())
                        case "L": path.addLine(to: point())
                        case "Q":
                            let control = point()
                            path.addQuadCurve(to: point(), control: control)
                        case "C":
                            let first = point(), second = point()
                            path.addCurve(to: point(), control1: first, control2: second)
                        default: path.closeSubpath()
                        }
                    }
                    return path
                }
                // A strap has its outline around the width in the text, as in `LifterDrawing.read`
                guard let kind = LifterDrawing.Kind(rawValue: layer.kind) else { continue }
                ink.draw(LifterDrawing.Layer(kind: kind, width: kind == .rack || kind == .strap ? layer.width + 2.4 : layer.width, paths: paths), in: context)
            }
        }
        .aspectRatio(box.width / box.height, contentMode: .fit)
        .accessibilityHidden(true)
    }
}
