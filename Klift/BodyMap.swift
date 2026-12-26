import KliftKit
import SwiftUI

/// The muscle map of the web app (`web/body.js` in klift, ADR 0014): Klift's own drawing. The left half
/// is drawn in a 200 × 440 box and mirrored. Change it there first, then here.
struct BodyMap: View {
    let isMale: Bool
    let isFront: Bool
    let work: MuscleWork
    var selected: Muscle?
    let onTap: (Muscle) -> Void

    var body: some View {
        ZStack {
            Skin(isMale: isMale).fill(Color(light: 0xeceef2, dark: 0x262a31))
            ForEach(Array((isFront ? Self.front(isMale) : Self.back).enumerated()), id: \.offset) { _, region in
                let (muscle, path) = region, shape = Region(path: path, isMale: isMale, isUpper: Self.upper.contains(muscle))
                let sets = work.sets[muscle] ?? 0
                shape.fill(Color.heat(sets / work.target))
                    .overlay { shape.stroke(selected == muscle ? Color.primary : Color(light: 0x8b9199, dark: 0x6b7380), lineWidth: selected == muscle ? 2.5 : 0.8) }
                    .contentShape(shape)
                    .onTapGesture { onTap(muscle) }
                    .accessibilityElement()
                    .accessibilityLabel(muscle.name)
                    .accessibilityValue("\(plain(sets)) sets")
                    .accessibilityAddTraits(selected == muscle ? [.isButton, .isSelected] : .isButton)
                    .accessibilityAction { onTap(muscle) }
            }
        }
        .aspectRatio(200 / 440, contentMode: .fit)
    }

    private static let upper: Set<Muscle> = [.traps, .sideDelts, .frontDelts, .rearDelts, .chest, .biceps, .triceps, .forearms,
                                             .obliques, .abs, .upperBack, .lats, .lowerBack]

    private static func front(_ male: Bool) -> [(Muscle, String)] { [
        (.traps, "M93 54 Q82 62 66 68 L76 71 Q88 68 95 62 Z"),
        (.sideDelts, "M64 69 Q48 70 41 86 Q39 104 46 122 Q47 100 52 86 Q56 74 64 69 Z"),
        (.frontDelts, "M64 69 Q74 70 77 78 Q67 90 62 104 Q54 112 46 122 Q47 100 52 86 Q56 74 64 69 Z"),
        (.chest, male ? "M77 78 Q88 75 98 78 L98 116 Q86 124 72 118 Q64 112 62 104 Q67 90 77 78 Z" : "M77 78 Q88 75 98 80 L98 112 Q92 128 80 126 Q66 122 62 104 Q67 90 77 78 Z"),
        (.biceps, "M46 124 Q54 114 61 108 Q63 130 58 152 Q54 166 48 168 Q42 160 42 146 Q42 132 46 124 Z"),
        (.forearms, "M40 170 Q50 165 58 170 Q60 192 52 228 L43 229 Q34 200 40 170 Z"),
        (.obliques, "M72 122 Q80 126 85 130 L85 196 Q77 200 69 204 Q68 172 66 150 Q66 132 72 122 Z"),
        (.abs, "M87 124 Q92 122 98 122 L98 202 Q92 204 87 199 Z"),
        (.quads, "M68 212 Q78 218 87 226 Q91 262 86 300 Q83 316 76 320 Q67 316 63 300 Q58 262 62 232 Q63 220 68 212 Z"),
        (.adductors, "M89 228 Q95 229 98 233 Q96 262 88 292 Q91 262 89 228 Z"),
        (.calves, "M80 340 Q89 356 85 382 Q83 360 79 342 Z"),
        (.calves, "M70 342 Q63 360 67 382 Q69 360 72 344 Z"),
    ] }

    private static let back: [(Muscle, String)] = [
        (.traps, "M95 46 Q93 60 64 69 Q72 72 75 80 Q84 100 93 140 L98 140 L98 46 Z"),
        (.sideDelts, "M64 69 Q48 70 41 86 Q39 104 46 122 Q47 100 52 86 Q56 74 64 69 Z"),
        (.rearDelts, "M64 69 Q72 72 75 80 Q66 92 60 108 Q54 116 46 122 Q47 100 52 86 Q56 74 64 69 Z"),
        (.upperBack, "M75 80 Q84 100 91 130 Q81 131 72 125 Q66 118 60 108 Q66 92 75 80 Z"),
        (.lats, "M60 110 Q66 119 72 126 Q82 132 91 132 Q90 152 88 170 Q84 186 74 199 Q66 174 64 150 Q62 128 60 110 Z"),
        (.lowerBack, "M98 142 L98 210 Q88 210 80 205 Q86 190 90 172 Q93 156 94 142 Z"),
        (.triceps, "M46 124 Q54 114 61 108 Q63 130 58 152 Q54 166 48 168 Q42 160 42 146 Q42 132 46 124 Z"),
        (.forearms, "M40 170 Q50 165 58 170 Q60 192 52 228 L43 229 Q34 200 40 170 Z"),
        (.glutes, "M68 207 Q84 206 98 212 L98 250 Q88 262 74 258 Q62 250 61 232 Q62 216 68 207 Z"),
        (.hamstrings, "M62 258 Q72 263 86 261 Q90 290 86 314 L80 320 Q70 320 66 310 Q59 288 62 258 Z"),
        (.adductors, "M89 260 Q94 256 98 254 Q96 280 88 300 Q91 280 89 260 Z"),
        (.calves, "M66 338 Q61 356 68 380 Q73 390 77 384 Q74 360 76 338 Z"),
        (.calves, "M78 338 Q89 352 86 378 Q82 390 78 384 Q80 360 78 338 Z"),
    ]
}

/// Women get narrower shoulders and arms, and wider hips.
nonisolated private func fit(isMale: Bool, isUpper: Bool) -> CGAffineTransform {
    if isMale { return .identity }
    return isUpper ? CGAffineTransform(a: 0.88, b: 0, c: 0, d: 1, tx: 12, ty: 0) : CGAffineTransform(a: 1.05, b: 0, c: 0, d: 1, tx: -5, ty: 0)
}

nonisolated private let mirror = CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: 200, ty: 0)

nonisolated private func bothSides(_ half: Path, _ fit: CGAffineTransform, in rect: CGRect) -> Path {
    var path = half
    path.addPath(half, transform: mirror)
    return path.applying(fit).applying(CGAffineTransform(scaleX: rect.width / 200, y: rect.height / 440))
}

nonisolated private struct Region: Shape {
    let path: String
    let isMale: Bool
    let isUpper: Bool

    func path(in rect: CGRect) -> Path { bothSides(Path(svg: path), fit(isMale: isMale, isUpper: isUpper), in: rect) }
}

nonisolated private struct Skin: Shape {
    let isMale: Bool

    func path(in rect: CGRect) -> Path {
        func limb(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double, _ width: Double) -> Path {
            Path { $0.move(to: CGPoint(x: x1, y: y1)); $0.addLine(to: CGPoint(x: x2, y: y2)) }
                .strokedPath(StrokeStyle(lineWidth: width, lineCap: .round))
        }
        func oval(_ x: Double, _ y: Double, _ rx: Double, _ ry: Double) -> Path { Path(ellipseIn: CGRect(x: x - rx, y: y - ry, width: rx * 2, height: ry * 2)) }
        var up = Path(svg: "M92 44 L92 60 Q76 64 62 67 Q44 70 41 86 Q40 100 44 118 L62 110 Q66 150 68 204 Q62 216 62 232 L98 234 L98 44 Z")
        for part in [limb(51, 96, 50, 164, 20), limb(49, 172, 47, 228, 15), oval(47, 241, 6, 11)] { up.addPath(part) }
        var low = limb(76, 226, 76, 318, 30)
        for part in [limb(76, 334, 76, 408, 19), oval(76, 326, 10, 9), oval(74, 419, 10, 6)] { low.addPath(part) }
        var head = oval(100, 28, 16, 20)
        head.addRoundedRect(in: CGRect(x: 92, y: 40, width: 16, height: 24), cornerSize: CGSize(width: 4, height: 4))
        var all = bothSides(up, fit(isMale: isMale, isUpper: true), in: rect)
        all.addPath(bothSides(low, fit(isMale: isMale, isUpper: false), in: rect))
        all.addPath(head.applying(CGAffineTransform(scaleX: rect.width / 200, y: rect.height / 440)))
        return all
    }
}

nonisolated extension Path {
    /// The absolute M, L, Q and Z commands that these drawings use.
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
            case "Z": closeSubpath()
            default: assertionFailure("unknown path command \(command)")
            }
        }
    }
}

extension Color {
    /// SwiftUI may work out a colour on any thread, so nothing here can belong to the main one: it would crash.
    /// The last two are for people who turn on Increase Contrast.
    nonisolated init(light: UInt32, dark: UInt32, lightHigh: UInt32? = nil, darkHigh: UInt32? = nil) {
        @Sendable nonisolated func color(_ hex: UInt32) -> UIColor {
            UIColor(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255, alpha: 1)
        }
        self.init(uiColor: UIColor { @Sendable traits in
            let isDark = traits.userInterfaceStyle == .dark, high = traits.accessibilityContrast == .high ? (isDark ? darkHigh : lightHigh) : nil
            return color(high ?? (isDark ? dark : light))
        })
    }

    /// From white (a quiet grey in dark mode) to red, as the work reaches the target.
    static func heat(_ share: Double) -> Color {
        Color(light: 0xffffff, dark: 0x333942).mix(with: .kliftRed, by: min(1, max(0, share)), in: .device)
    }
}
