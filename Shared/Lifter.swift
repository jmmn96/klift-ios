import SwiftUI

/// Where the lifter is with the bar. It says something: on the floor is still to do, standing is done.
enum LifterPose: CaseIterable {
    case floor, pull, stand, low, split, hang

    fileprivate var data: String {
        switch self {
        case .floor: LifterData.floor
        case .pull: LifterData.pull
        case .stand: LifterData.stand
        case .low: LifterData.low
        case .split: LifterData.split
        case .hang: LifterData.hang
        }
    }

    /// The part of the drawing with the lifter in it. The floor is at 0, and up is negative.
    fileprivate var box: CGRect {
        switch self {
        case .floor: CGRect(x: -38, y: -119, width: 73, height: 121)
        case .pull: CGRect(x: -52, y: -145, width: 88, height: 147)
        case .stand: CGRect(x: -17, y: -181, width: 53, height: 183)
        case .low: CGRect(x: -27, y: -160, width: 56, height: 162)
        case .split: CGRect(x: -56, y: -169, width: 90, height: 171)
        case .hang: CGRect(x: -42, y: -240, width: 98, height: 242)
        }
    }

    /// The middle of the bar. Nil without one.
    fileprivate var bar: CGPoint? {
        switch self {
        case .floor: CGPoint(x: 10.2, y: -22.5)
        case .pull: CGPoint(x: 9.7, y: -45.7)
        case .stand: CGPoint(x: 11.4, y: -83.7)
        case .low: CGPoint(x: 5.8, y: -135.4)
        case .split: CGPoint(x: 8.8, y: -144.3)
        case .hang: nil
        }
    }

    /// Width over height.
    var ratio: CGFloat { box.width / box.height }
}

/// Klift's lifter, drawn by the app: in your colour, at any size, and without a connection. It has no words, so it is hidden from VoiceOver: what it
/// says is in the text next to it.
struct Lifter: View {
    let pose: LifterPose
    var suit: Color = .blue
    var plate: Color = .kliftRed
    /// For a tinted Home Screen, where iOS keeps only how see-through things are.
    var isFlat = false

    var body: some View {
        let drawing = LifterDrawing.of(pose), box = pose.box
        Canvas { context, size in
            // Mirrored: the lifter looks at the numbers, which are on the left
            context.concatenate(CGAffineTransform(a: -size.width / box.width, b: 0, c: 0, d: size.height / box.height, tx: size.width * (1 + box.minX / box.width), ty: -box.minY * size.height / box.height))
            let ink = LifterInk(suit: suit, isFlat: isFlat)
            for layer in drawing { ink.draw(layer, in: context) }
            if let bar = pose.bar { disc(at: bar, in: context) }
        }
        .aspectRatio(pose.ratio, contentMode: .fit)
        .accessibilityHidden(true)
    }

    private func disc(at bar: CGPoint, in context: GraphicsContext) {
        func circle(_ radius: CGFloat) -> Path { Path(ellipseIn: CGRect(x: bar.x - radius, y: bar.y - radius, width: radius * 2, height: radius * 2)) }
        if isFlat {
            var cut = context
            cut.blendMode = .clear
            cut.fill(circle(23.4), with: .color(.black))
            context.fill(circle(21.6), with: .color(.white.opacity(0.8)))
            cut.fill(circle(5), with: .color(.black))
            return
        }
        context.fill(circle(22.5), with: .color(.lifterLine))
        context.fill(circle(20.7), with: .color(plate))
        context.stroke(circle(16), with: .color(.white.opacity(0.3)), lineWidth: 1.1)
        context.fill(circle(7.4), with: .color(.black.opacity(0.24)))
        context.fill(circle(3.6), with: .color(.lifterLine))
        context.fill(circle(2.4), with: .color(.lifterSkin))
    }
}

/// How a drawing is coloured: the lifter's on Today, and those of the stretches.
struct LifterInk {
    let suit: Color
    /// For a tinted Home Screen, where iOS keeps only how see-through things are.
    var isFlat = false

    func draw(_ layer: LifterDrawing.Layer, in context: GraphicsContext) {
        var ink = context
        if isFlat { ink.blendMode = .clear }
        for path in layer.paths { ink.stroke(path, with: .color(.lifterLine), style: StrokeStyle(lineWidth: layer.width, lineCap: .round, lineJoin: .round)) }
        guard let color = color(layer.kind) else { return }
        let isLine = layer.kind == .rack || layer.kind == .strap
        for path in layer.paths {
            if isLine { context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: layer.width - 2.4, lineCap: .round, lineJoin: .round)) } else { context.fill(path, with: .color(color)) }
        }
    }

    private func color(_ kind: LifterDrawing.Kind) -> Color? {
        if isFlat { return kind == .line ? nil : .white.opacity(kind == .suit || kind == .farSuit ? 0.55 : [.rack, .strap, .prop].contains(kind) ? 0.4 : 1) }
        return switch kind {
        case .skin, .grip: .lifterSkin
        case .farSkin: .lifterSkin.mix(with: .lifterLine, by: 0.18, in: .device)
        case .suit: suit
        case .farSuit: suit.mix(with: .lifterLine, by: 0.3, in: .device)
        case .shoe: Color(red: 0.353, green: 0.388, blue: 0.447)
        case .farShoe: Color(red: 0.278, green: 0.31, blue: 0.361)
        case .rack, .strap, .prop: Color(red: 0.42, green: 0.46, blue: 0.52)
        case .line: nil
        }
    }
}

extension Color {
    fileprivate static let lifterSkin = Color(red: 0.906, green: 0.914, blue: 0.933) // #e7e9ee
    fileprivate static let lifterLine = Color(red: 0.11, green: 0.125, blue: 0.153) // #1c2027
}

/// A pose as shapes. Reading the text takes a moment, so it is done once.
struct LifterDrawing {
    enum Kind: String { case skin, suit, shoe, line, rack, grip, prop, strap, farSkin = "farskin", farSuit = "farsuit", farShoe = "farshoe" }
    struct Layer { let kind: Kind; let width: CGFloat; let paths: [Path] }

    private static var known: [LifterPose: [Layer]] = [:]

    static func of(_ pose: LifterPose) -> [Layer] {
        if let drawing = known[pose] { return drawing }
        let drawing = read(pose.data)
        known[pose] = drawing
        return drawing
    }

    static func read(_ data: String) -> [Layer] {
        data.split(separator: "\n").compactMap { line -> Layer? in
            let parts = line.split(separator: "|"), head = parts[0].split(separator: " ")
            guard let kind = Kind(rawValue: String(head[0])) else { return nil }
            let width = head.count > 1 ? Double(head[1]) ?? 1 : 3.4
            if kind == .grip { // the end of a pull-up bar: a point and how large it is
                let at = Path(svg: String(parts[1])).currentPoint ?? .zero
                return Layer(kind: kind, width: 1.6, paths: [Path(ellipseIn: CGRect(x: at.x - width, y: at.y - width, width: width * 2, height: width * 2))])
            }
            return Layer(kind: kind, width: kind == .rack || kind == .strap ? width + 2.4 : width, paths: parts.dropFirst().map { Path(svg: String($0)) })
        }
    }
}

nonisolated extension Path {
    /// The absolute M, L, Q, C and Z commands that Klift's drawings use.
    init(svg: String) {
        self.init()
        let scanner = Scanner(string: svg)
        func point() -> CGPoint { CGPoint(x: scanner.scanDouble() ?? 0, y: scanner.scanDouble() ?? 0) }
        while let command = scanner.scanCharacter() {
            switch command {
            case "M": move(to: point())
            case "L": addLine(to: point())
            case "Q":
                let control = point()
                addQuadCurve(to: point(), control: control)
            case "C":
                let first = point(), second = point()
                addCurve(to: point(), control1: first, control2: second)
            case "Z": closeSubpath()
            default: assertionFailure("unknown path command \(command)")
            }
        }
    }
}
