import KliftKit
import SwiftUI

extension Color {
    /// Competition colours, as on the web.
    static func plate(_ kg: Double) -> Color {
        switch kg {
        case 25, 2.5: .kliftRed
        case 20, 2: Color(red: 0.141, green: 0.325, blue: 0.788)
        case 15, 1.5: Color(red: 0.949, green: 0.761, blue: 0)
        case 10, 1: Color(red: 0.118, green: 0.604, blue: 0.29)
        case 1.25: Color(red: 0.784, green: 0.8, blue: 0.824)
        default: Color(white: 0.957)
        }
    }
}

/// Red has two meanings (klift ADR 0037): what to do now, and work done on the body. Everything else you can tap has the
/// accent colour, which is black in light mode and white in dark mode. The plate colours are only for weights.
extension View {
    /// The one main action of a screen, in red: glass from iOS 26, filled before.
    @ViewBuilder func mainAction() -> some View {
        let red = foregroundStyle(.white).tint(.kliftRed).controlSize(.large)
        if #available(iOS 26, *) { red.buttonStyle(.glassProminent) } else { red.buttonStyle(.borderedProminent) }
    }

    /// A filled button that isn't the main action. The accent colour is white in dark mode, so its text can't be white too.
    func filledAction() -> some View { modifier(FilledAction()) }
}

private struct FilledAction: ViewModifier {
    @Environment(\.isEnabled) private var isEnabled
    func body(content: Content) -> some View {
        content.foregroundStyle(isEnabled ? AnyShapeStyle(Color.onAccent) : AnyShapeStyle(Color.quiet)).buttonStyle(.borderedProminent)
    }
}

extension Color {
    /// Text that matters less. The system's `.secondary` is about 3.4:1 on white, under Apple's own minimum of 4.5:1. This is 5.9:1 there, 5.2:1 on the
    /// grey behind the cards, and 6.7:1 on a dark card. `LookTests` keeps `.secondary` out of the screens.
    static let quiet = Color(light: 0x646469, dark: 0xa3a3ab, lightHigh: 0x3c3c43, darkHigh: 0xd1d1d6)
    /// Text on the accent colour.
    static let onAccent = Color(light: 0xffffff, dark: 0x16181c)
}

extension Font {
    /// The numbers of the scoreboard. They grow with the text size.
    static func board(_ style: Font.TextStyle) -> Font { .system(style, weight: .semibold).width(.condensed) }
}

/// "115 kg × 5" as on the scoreboard: the numbers large, the units small. It is one text, so VoiceOver reads it as one.
func board(_ value: String, _ style: Font.TextStyle = .title3) -> Text {
    boardParts(value).reduce(Text(verbatim: "")) { text, piece in
        let part = Text(verbatim: piece.text).font(piece.isNumber ? .board(style) : .subheadline)
        return Text("\(text)\(piece.isNumber ? part : part.foregroundStyle(Color.quiet))")
    }
    .monospacedDigit()
}

/// A note under a list, in the quiet colour. The app makes headings as dark as the rows (`KliftApp`), and without this the notes would be too.
struct Note<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View { Group { content }.foregroundStyle(Color.quiet) }
}

/// Something went wrong. A symbol says so too, not only the colour.
struct Problem: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Label { Text(text) } icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red).accessibilityLabel("Problem") }
    }
}

/// "Today", "Yesterday", "Sat 19 Dec", with the year when it is another one.
func dayText(_ day: String) -> String {
    guard let date = calendarDate(day) else { return day }
    if day == calendarDay(.now) { return String(localized: "Today") }
    if day == calendarDay(.now, addingDays: -1) { return String(localized: "Yesterday") }
    let style = Date.FormatStyle.dateTime.weekday(.abbreviated).day().month(.abbreviated)
    return date.formatted(day.prefix(4) == calendarDay(.now).prefix(4) ? style : style.year())
}

func shortDay(_ day: String) -> String { calendarDate(day)?.formatted(.dateTime.day().month(.abbreviated)) ?? day }

func clockTime(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }

func duration(_ minutes: Int) -> String {
    minutes < 60 ? "\(minutes) min" : "\(minutes / 60) h" + (minutes % 60 > 0 ? " \(minutes % 60) min" : "")
}

extension TrainingSession {
    /// "Sat 19 Dec · 17:30–18:44 · 1 h 14 min"
    var when: String {
        var parts = [dayText(performedOn)]
        if let startedAt, let endedAt, let minutes { parts += ["\(clockTime(startedAt))–\(clockTime(endedAt))", duration(minutes)] }
        else if let startedAt { parts.append(String(localized: "Started \(clockTime(startedAt))")) }
        return parts.joined(separator: " · ")
    }
}

extension Binding where Value == String {
    /// For a field with decimals: in Spanish it shows a comma, and what is kept always has a point (`plain`). In English it changes nothing.
    var number: Binding<String> {
        guard Language.current == .spanish else { return self }
        return Binding { wrappedValue.replacingOccurrences(of: ".", with: ",") } set: { wrappedValue = $0.replacingOccurrences(of: ",", with: ".") }
    }
}

/// A title with a line of detail under it, and a value on the right.
struct InfoRow: View {
    let title: String
    var detail = ""
    var value = ""

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if !detail.isEmpty { Text(detail).font(.subheadline).foregroundStyle(Color.quiet) }
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            if !value.isEmpty { board(value) }
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

/// Rows of two, of the same width.
struct TwoColumns: Layout {
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 320, rows = heights(width, subviews)
        return CGSize(width: width, height: rows.reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let column = (bounds.width - spacing) / 2
        var y = bounds.minY
        for (row, height) in heights(bounds.width, subviews).enumerated() {
            for (index, view) in subviews.dropFirst(row * 2).prefix(2).enumerated() {
                view.place(at: CGPoint(x: bounds.minX + CGFloat(index) * (column + spacing), y: y), proposal: ProposedViewSize(width: column, height: height))
            }
            y += height + spacing
        }
    }

    private func heights(_ width: CGFloat, _ subviews: Subviews) -> [CGFloat] {
        stride(from: 0, to: subviews.count, by: 2).map { first in
            subviews.dropFirst(first).prefix(2).map { $0.sizeThatFits(ProposedViewSize(width: (width - spacing) / 2, height: nil)).height }.max() ?? 0
        }
    }
}

/// Three numbers side by side.
struct Figures: View {
    @Environment(\.dynamicTypeSize) private var textSize
    let items: [(String, String)]

    var body: some View {
        // With the largest text sizes two next to each other: four would break the words
        let layout = textSize.isAccessibilitySize ? AnyLayout(TwoColumns(spacing: 12)) : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
        layout {
            ForEach(items, id: \.0) { name, value in
                VStack(alignment: .leading, spacing: 4) {
                    Text(name).font(.footnote).foregroundStyle(Color.quiet)
                    board(value, .title2).minimumScaleFactor(0.7).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
            }
        }
    }
}
