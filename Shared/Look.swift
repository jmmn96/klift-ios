import KliftKit
import SwiftUI

/// The four grounds of the new look (klift ADR 0067), next to `rubber`: dark where you train, light where you read.
extension Color {
    static let mat = Color(red: 0.141, green: 0.153, blue: 0.176) // #24272d
    static let steel = Color(red: 0.769, green: 0.784, blue: 0.808) // #c4c8ce
    /// Text that matters less on rubber or mat, in any look.
    static let quietOnDark = Color(red: 0.639, green: 0.639, blue: 0.671) // #a3a3ab
    /// The line the lifter stands on.
    static let floor = Color(red: 0.18, green: 0.196, blue: 0.224) // #2e3239

    nonisolated init(hex: UInt32) { self.init(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255) }
}

extension YourColour {
    var color: Color { Color(hex: hex) }
    /// Text and symbols on it.
    var ink: Color { isLight ? .rubber : .white }
}

/// The number you came for, as large as the width allows. It takes the room of its digits and no more: a line of text has a lot of air around them.
struct BigNumber: View {
    let text: String
    let size: CGFloat
    init(_ text: String, size: CGFloat) { (self.text, self.size) = (text, size) }

    var body: some View {
        Text(verbatim: text).font(.system(size: size, weight: .semibold).width(.condensed)).monospacedDigit().tracking(-size * 0.01)
            .lineLimit(1).minimumScaleFactor(0.4)
            .fixedSize(horizontal: false, vertical: true)
            .frame(height: size * 0.73)
    }
}

/// A good lift, as the judges say it: only for a real record (klift ADR 0067).
struct ThreeLights: View {
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @State private var lit = 0
    var size: CGFloat = 34
    /// They come on one after the other. Not in a picture to share, which is drawn at once.
    var isLive = true

    var body: some View {
        HStack(spacing: size * 0.32) {
            ForEach(0..<3, id: \.self) { n in
                Circle().fill(.white).opacity(!isLive || lit > n ? 1 : 0).overlay { Circle().strokeBorder(Color.quietOnDark, lineWidth: 1.5).opacity(!isLive || lit > n ? 0 : 1) }.frame(width: size, height: size)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(Text("Three white lights", tableName: "Shared"))
        .task {
            guard isLive, lit == 0 else { return }
            if reducesMotion { lit = 3; return }
            for n in 1...3 {
                try? await Task.sleep(for: .milliseconds(n == 1 ? 250 : 170))
                withAnimation(.easeOut(duration: 0.12)) { lit = n }
            }
        }
    }
}

/// The week as a loaded bar: a plate for each day, in your colour when it is done, outlined when it is planned, with a red outline for today.
struct WeekBar: View {
    let plates: [WeekPlate]
    let today: String
    let yours: YourColour
    let isDark: Bool
    var height: CGFloat = 66
    var plateWidth: CGFloat = 24
    /// For a tinted Home Screen and the Lock Screen: only how see-through things are.
    var isFlat = false
    var hasLetters = true

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(plates) { plate in
                WeekPlateColumn(plate: plate, isToday: plate.day == today, yours: yours, isDark: isDark, height: height, width: plateWidth, isFlat: isFlat, hasLetters: hasLetters).frame(maxWidth: .infinity)
            }
        }
        .background(alignment: .top) { let line = min(6, height / 8); WeekBarLine(isDark: isDark, height: line).opacity(isFlat ? 0.5 : 1).padding(.top, (height - line) / 2) }
    }
}

struct WeekBarLine: View {
    let isDark: Bool
    var height: CGFloat = 6
    var body: some View { Capsule().fill(isDark ? Color.steel : Color(hex: 0x8c9097)).frame(height: height) }
}

/// One day of the bar, with its letter.
struct WeekPlateColumn: View {
    let plate: WeekPlate
    let isToday: Bool
    let yours: YourColour
    let isDark: Bool
    let height: CGFloat
    let width: CGFloat
    var isFlat = false
    var hasLetters = true

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                if plate.state != .rest {
                    let shape = RoundedRectangle(cornerRadius: min(5, width * 0.22))
                    if isFlat {
                        shape.fill(.white.opacity(plate.state == .done ? 1 : 0.25)).overlay { if plate.state == .planned { shape.strokeBorder(.white, lineWidth: isToday ? 2.5 : 1.5) } }
                            .frame(width: width, height: height * plate.size)
                    } else if plate.state == .done {
                        shape.fill(yours.color).overlay { if yours.isLight, !isDark { shape.strokeBorder(Color.rubber, lineWidth: 1.5) } }
                            .frame(width: width, height: height * plate.size)
                    } else {
                        // It hides the bar behind it, as a plate does
                        shape.fill(isDark ? Color.mat : Color(hex: 0xececE8)).overlay { shape.strokeBorder(isToday ? Color.kliftRed : isDark ? Color.quietOnDark : Color(hex: 0x5c5d63), lineWidth: isToday ? 3 : 2) }
                            .frame(width: width, height: height * plate.size)
                    }
                }
            }
            .frame(height: height)
            if hasLetters {
                Text((calendarDate(plate.day) ?? .now).formatted(.dateTime.weekday(.narrow))).font(.system(size: 13, weight: isToday ? .bold : .medium))
                    .foregroundStyle(isToday ? (isDark ? Color.white : .rubber) : isDark ? Color.quietOnDark : Color(hex: 0x5c5d63))
            }
        }
    }
}

/// Your letter on a plate in your colour. Without a name, a person.
struct YourPlate: View {
    let me: Me
    var size: CGFloat = 36

    var body: some View {
        Circle().fill(me.colour.color)
            .overlay { Circle().strokeBorder(me.colour.ink.opacity(0.5), lineWidth: max(1, size / 30)).padding(size * 0.08) }
            .overlay {
                if let letter = me.letter { Text(letter).font(.system(size: size * 0.5, weight: .semibold).width(.condensed)) } else { Image(systemName: "person.fill").font(.system(size: size * 0.4)) }
            }
            .foregroundStyle(me.colour.ink)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

extension LifterPose {
    init(_ figure: Glance.Figure) { self = switch figure { case .floor: .floor; case .hang: .hang; case .pull: .pull; case .stand: .stand } }
    /// Still to do: the bar is on the floor, and for a pull-up the lifter hangs.
    init(toDo exercise: Exercise?) { self = exercise?.hangs == true ? .hang : .floor }
}

/// A run as blocks on the floor: the longer the wider, the harder the higher.
struct RunParts: View {
    let parts: [RunPart]
    let height: CGFloat
    /// For a tinted Home Screen and the Lock Screen.
    var isFlat = false
    /// Between the parts. Nil is for the width of a card.
    var gap: Double?
    /// On the light sheet the hard parts are dark.
    var isOnDark = true

    var body: some View {
        let hard = isOnDark ? Color.steel : .rubber, easy = isOnDark ? Color(hex: 0x59606b) : Color(hex: 0xa9abb0)
        let total = max(1, parts.reduce(0) { $0 + $1.metres }), gap = gap ?? (parts.count > 14 ? 2 : 4)
        GeometryReader { space in
            let width = space.size.width - gap * Double(parts.count - 1)
            HStack(alignment: .bottom, spacing: gap) {
                ForEach(Array(parts.enumerated()), id: \.offset) { _, part in
                    UnevenRoundedRectangle(topLeadingRadius: 5, topTrailingRadius: 5).fill(isFlat ? .white.opacity(part.effort == .hard ? 1 : 0.5) : part.effort == .hard ? hard : easy)
                        .frame(width: max(2, width * Double(part.metres) / Double(total)), height: height * (part.effort == .hard ? 1 : part.effort == .easy ? 0.54 : 0.3))
                }
            }
            .frame(maxHeight: .infinity, alignment: .bottom)
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}
