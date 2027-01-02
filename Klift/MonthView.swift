import KliftKit
import SwiftUI

/// A month to look back on, and to share (klift ADR 0067): how often you trained, a plate for every day, and what it added up to.
struct MonthView: View {
    @Environment(AppModel.self) private var model
    @State private var image: Image?
    @State private var isShown = false
    let number: Int

    var body: some View {
        if let log = model.log {
            let review = MonthReview(log, month: number, now: model.now)
            ScrollView {
                MonthSheet(review: review, me: model.me).padding(.horizontal, 20).padding(.bottom, 20)
            }
            .scrollBounceBehavior(.basedOnSize)
            .safeAreaInset(edge: .bottom) {
                Group {
                    if let image { ShareLink(item: image, preview: SharePreview(review.title, image: image)) { share } } else { Button {} label: { share }.disabled(true) }
                }
                .buttonStyle(.plain).accessibilityLabel("Share \(review.title)")
                .padding(.horizontal, 20).padding(.vertical, 8)
                .background(Color.rubber)
            }
            .task(id: model.me) { image = picture(of: MonthPoster(review: review, me: model.me)) }
            .background(Color.rubber.ignoresSafeArea())
            .environment(\.colorScheme, .dark)
            .toolbarColorScheme(isShown ? .dark : nil, for: .navigationBar)
            .toolbar(.hidden, for: .tabBar)
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                isShown = true
                if number == -1 { UserDefaults.standard.set(review.month, forKey: "sawMonth") }
            }
        }
    }

    private var share: some View {
        Text("Share").font(.title3.weight(.semibold)).foregroundStyle(Color.rubber).frame(maxWidth: .infinity, minHeight: 60).background(.white, in: .capsule).contentShape(.capsule)
    }
}

extension MonthReview {
    var name: String { calendarDate(month + "-01")?.formatted(.dateTime.month(.wide)) ?? month }
    var title: String { String(localized: "Your \(name)") }

    /// "days trained, 3 more than November"
    fileprivate var comparison: String {
        let one = trainedDays == 1
        guard isOver else { return one ? String(localized: "day trained so far") : String(localized: "days trained so far") }
        let days = one ? String(localized: "day trained") : String(localized: "days trained")
        guard let before, let last = calendarDate(month + "-01").flatMap({ Calendar.current.date(byAdding: .month, value: -1, to: $0) })?.formatted(.dateTime.month(.wide)) else { return days }
        let more = trainedDays - before
        if more == 0 { return one ? String(localized: "day trained, as many as in \(last)") : String(localized: "days trained, as many as in \(last)") }
        if more > 0 { return one ? String(localized: "day trained, \(more) more than \(last)") : String(localized: "days trained, \(more) more than \(last)") }
        return one ? String(localized: "day trained, \(-more) fewer than \(last)") : String(localized: "days trained, \(-more) fewer than \(last)")
    }

    /// What it added up to. Nothing that is zero.
    fileprivate var facts: [(number: String, name: String)] {
        var facts: [(String, String)] = []
        if minutes > 0 { facts.append((minutes < 60 ? "\(minutes) min" : String(format: "%d h %02d", minutes / 60, minutes % 60), String(localized: "trained"))) }
        if kilos > 0 { facts.append((kilos < 1000 ? "\(shown(kilos.rounded())) kg" : "\(shown((kilos / 100).rounded() / 10)) t", String(localized: "lifted, weight × reps"))) }
        if runM > 0 { facts.append(("\(shown((Double(runM) / 1000).rounded())) km", String(localized: "month.kmRun", defaultValue: "run"))) }
        if records > 0 { facts.append((String(records), records > 1 ? String(localized: "records, ringed above") : String(localized: "record, ringed above"))) }
        return facts
    }
}

/// The same on the screen and in the picture to share.
private struct MonthSheet: View {
    @Environment(\.dynamicTypeSize) private var textSize
    let review: MonthReview
    let me: Me

    var body: some View {
        let isLarge = textSize.isAccessibilitySize
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 20) {
                Text(review.title).font(.system(size: 40, weight: .semibold).width(.condensed)).accessibilityAddTraits(.isHeader)
                let layout = isLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14)) : AnyLayout(HStackLayout(alignment: .bottom, spacing: 14))
                layout {
                    BigNumber(String(review.trainedDays), size: 160).padding(.leading, -4).layoutPriority(1)
                    Text(review.comparison).font(.system(isLarge ? .title2 : .title, weight: .semibold).width(.condensed)).fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            }
            days
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), alignment: .topLeading), count: isLarge ? 1 : 2), alignment: .leading, spacing: 20) {
                ForEach(review.facts, id: \.name) { fact in
                    VStack(alignment: .leading, spacing: 6) {
                        BigNumber(fact.number, size: 54)
                        Text(fact.name).font(.subheadline).foregroundStyle(Color.quietOnDark)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The longer you trained, the larger the plate. A record has a ring.
    private var days: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 0) {
            ForEach(0..<review.blanks, id: \.self) { _ in Color.clear.frame(height: 48).accessibilityHidden(true) }
            ForEach(review.days) { day in
                ZStack {
                    if day.isTrained {
                        let size = 17 + Double(min(100, day.minutes)) * 0.26
                        Circle().fill(me.colour.color).frame(width: size, height: size)
                        Circle().fill(me.colour.ink).frame(width: 5, height: 5)
                        if day.hasRecord { Circle().strokeBorder(.white, lineWidth: 2.5).frame(width: size + 10, height: size + 10) }
                    } else { Circle().fill(Color(hex: 0x6b7078)).frame(width: 5, height: 5) }
                }
                .frame(maxWidth: .infinity).frame(height: 48)
                .accessibilityElement()
                .accessibilityLabel("\(calendarDate(day.day)?.formatted(.dateTime.day().month(.wide)) ?? day.day), \(duration(max(1, day.minutes)))\(day.hasRecord ? ", " + String(localized: "a record") : "")")
                .accessibilityHidden(!day.isTrained)
            }
        }
    }
}

/// The picture to share: what the screen shows, and your name if you gave one.
struct MonthPoster: View {
    let review: MonthReview
    let me: Me

    var body: some View {
        VStack(spacing: 0) {
            MonthSheet(review: review, me: me).padding(.horizontal, 28).padding(.top, 36)
                .overlay(alignment: .topTrailing) { KliftMark().foregroundStyle(.white).frame(height: 38).padding(.top, 38).padding(.trailing, 28) }
            Spacer(minLength: 0)
            HStack {
                Text(me.name.trimmed).lineLimit(1)
                Spacer()
                Text(calendarDate(review.month + "-01")?.formatted(.dateTime.month(.wide).year()) ?? "").foregroundStyle(Color.quietOnDark)
            }
            .font(.system(size: 16, weight: .medium)).foregroundStyle(.white).padding(.horizontal, 28).frame(height: 56).background(Color.mat)
        }
        .frame(width: 432, height: 768) // 9:16, as a story
        .background(Color.rubber)
        .dynamicTypeSize(.large)
        .environment(\.colorScheme, .dark)
    }
}

/// In the first days of a month: the month before. It goes away once you have looked.
struct MonthOffer: View {
    @Environment(AppModel.self) private var model
    @AppStorage("sawMonth") private var seen = ""
    let log: Log

    var body: some View {
        if let month = log.monthToOffer(now: model.now), month != seen {
            Button { model.todayPath.append(.month(-1)) } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        let review = MonthReview(log, month: -1, now: model.now)
                        Text(review.title).font(.headline)
                        Text(review.trainedDays == 1 ? String(localized: "1 day trained") : String(localized: "\(counted(review.trainedDays, .day)) trained")).font(.subheadline).foregroundStyle(Color.quiet)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Color.quiet).accessibilityHidden(true)
                }
                .frame(minHeight: 44).contentShape(.rect)
            }
            .buttonStyle(.plain)
            .sheetCard()
        }
    }
}
