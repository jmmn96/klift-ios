import SwiftUI

/// The look of Today and Run on the other screens (klift ADR 0067, klift-ios #156): a `Page` is what you read, a `CardList` or `CardForm` is what asks
/// you something. All stay a native list inside, so swipes, links, search and refresh work as before.

extension EnvironmentValues {
    /// On the light sheet of a `Page`, where a heading has a line under it.
    @Entry var isOnSheet = false
}

extension View {
    /// The bar is dark, as the top under it.
    func darkBar() -> some View { modifier(DarkBar()) }
}

private struct DarkBar: ViewModifier {
    /// iOS ignores the colour of the bar for the clock and the battery when it is set before the page shows.
    @State private var isShown = false

    func body(content: Content) -> some View {
        content
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Color.rubber, for: .navigationBar)
            .toolbarBackgroundVisibility(.visible, for: .navigationBar)
            .toolbarColorScheme(isShown ? .dark : nil, for: .navigationBar)
            .onAppear { isShown = true }
            .onDisappear { isShown = false }
    }
}

/// A screen you read: the one thing of it on a dark top, and under it the light sheet, rows between thin lines and no cards. A row that wants a ground
/// of its own sets `listRowBackground`. A top with more than one button needs `.buttonStyle(.plain)` or `.borderless`, or a tap presses all of them.
struct Page<Content: View, Top: View>: View {
    @ViewBuilder let content: Content
    @ViewBuilder let top: Top
    /// The top says the name of the screen in large letters, so the bar says it only once that has scrolled away.
    let isTitleInTop: Bool
    @State private var isPastTitle = false

    init(isTitleInTop: Bool = false, @ViewBuilder content: () -> Content, @ViewBuilder top: () -> Top) { (self.isTitleInTop, self.content, self.top) = (isTitleInTop, content(), top()) }

    var body: some View {
        List {
            Section {
                VStack(spacing: 0) {
                    // Nothing of it, not the space either, when there is no top
                    top
                        .padding(.horizontal, 20).padding(.top, 4).padding(.bottom, 20)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .foregroundStyle(.white)
                        .environment(\.colorScheme, .dark)
                    UnevenRoundedRectangle(topLeadingRadius: 28, topTrailingRadius: 28).fill(Color.chalk).frame(height: 28)
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.rubber)
                .listRowSeparator(.hidden)
            }
            .listSectionSeparator(.hidden)
            .listSectionSpacing(0) // the round edge is the space above what follows
            Group { content }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 12, leading: 20, bottom: 12, trailing: 20))
                .listRowSeparatorTint(Color.primary.opacity(0.16))
                .alignmentGuide(.listRowSeparatorTrailing) { $0[.trailing] } // where the line under a heading ends, not nearer the edge
                .listSectionSeparator(.hidden)
                .environment(\.isOnSheet, true)
        }
        .listStyle(.grouped)
        .listSectionSpacing(24)
        .contentMargins(.top, 0, for: .scrollContent)
        .environment(\.defaultMinListRowHeight, 28) // or the round edge would be as high as a row
        .modifier(SheetGround())
        .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top > 48 } action: { _, isPast in isPastTitle = isPast }
        .toolbar {
            if isTitleInTop, !isPastTitle { ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1).accessibilityHidden(true) } }
        }
        .darkBar()
    }
}

extension Page where Top == EmptyView {
    /// Without a top: the dark bar and the round edge of the sheet.
    init(@ViewBuilder content: () -> Content) { self.init(content: content) { EmptyView() } }
}

/// A list of cards on the sheet.
struct CardList<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        List { Group { content }.listRowBackground(Color.card) }.listStyle(.insetGrouped).modifier(CardGround())
    }
}

/// A form of cards on the sheet.
struct CardForm<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        Form { Group { content }.listRowBackground(Color.card) }.modifier(CardGround())
    }
}

private struct CardGround: ViewModifier {
    func body(content: Content) -> some View {
        content.modifier(SheetGround(isRounded: true)).darkBar()
    }
}

/// Chalk behind a list, and dark behind the bar and above a list that is pulled down. The glass buttons of iOS 26 take their look from what is
/// behind them: over chalk they turn grey, and their white symbols can't be read.
private struct SheetGround: ViewModifier {
    /// A `Page` has its round edge in the list, so that it scrolls away with the top. Cards have it here, under the bar.
    var isRounded = false
    @State private var dark: CGFloat = 0
    @State private var isScrolled = false

    func body(content: Content) -> some View {
        content
            .modifier(HardTopEdge(isOn: isScrolled))
            .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top > 1 } action: { _, isNow in isScrolled = isNow }
            .scrollContentBackground(.hidden)
            .onScrollGeometryChange(for: CGFloat.self) { max($0.contentInsets.top, -$0.contentOffset.y) } action: { _, height in dark = height }
            .background {
                let radius: CGFloat = isRounded ? 28 : 0
                VStack(spacing: 0) {
                    Color.rubber.frame(height: dark)
                    UnevenRoundedRectangle(topLeadingRadius: radius, topTrailingRadius: radius).fill(Color.chalk).background(Color.rubber)
                }
                .ignoresSafeArea()
            }
    }
}

/// Rows that slide under the bar would turn its buttons grey too. Only then: at rest a hard edge does the same.
private struct HardTopEdge: ViewModifier {
    let isOn: Bool

    func body(content: Content) -> some View {
        if #available(iOS 26, *) { content.scrollEdgeEffectStyle(isOn ? .hard : .automatic, for: .top) } else { content }
    }
}

/// The heading of a part of the screen, with what is counted for it next to it. In a `Page` it has the heavy line of `HomeSection` under it.
struct Heading<Content: View>: View {
    @Environment(\.isOnSheet) private var isOnSheet
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            content.font(.homeTitle).foregroundStyle(Color.primary)
            if isOnSheet { Rectangle().fill(Color.primary).frame(height: 2) }
        }
        .textCase(nil)
        .listRowInsets(isOnSheet ? EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 20) : nil)
    }
}

struct HeadingText: View {
    let title, detail: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(title).accessibilityAddTraits(.isHeader)
            if !detail.isEmpty {
                Spacer(minLength: 0)
                Text(detail).font(.subheadline).foregroundStyle(Color.quiet).multilineTextAlignment(.trailing)
            }
        }
    }
}

extension Heading where Content == HeadingText {
    init(_ title: String, detail: String = "") { self.init { HeadingText(title: title, detail: detail) } }
}

extension Section where Parent == Heading<HeadingText>, Content: View, Footer == EmptyView {
    /// A section with a `Heading`. With a footer, write `header: { Heading(…) }`.
    init(titled title: String, detail: String = "", @ViewBuilder content: () -> Content) {
        self.init(content: content) { Heading(title, detail: detail) }
    }
}
