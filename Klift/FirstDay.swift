import KliftKit
import SwiftUI

/// The first time someone opens Klift: what they train, a set they really did, and their colour and name (klift ADR 0067). Each step can be skipped, and
/// nothing is saved before the end.
struct FirstDayView: View {
    private enum Step { case train, best, colour }
    private enum Lift: String, CaseIterable, Identifiable {
        case squat = "Back squat", bench = "Bench press", deadlift = "Deadlift"
        var id: String { rawValue }
        var short: String { switch self { case .squat: String(localized: "Squat"); case .bench: String(localized: "Bench"); case .deadlift: String(localized: "Deadlift") } }
        var question: String { switch self { case .squat: String(localized: "What can you squat?"); case .bench: String(localized: "What can you bench?"); case .deadlift: String(localized: "What can you deadlift?") } }
    }
    private static var days: [(Int, String)] { [(0, String(localized: "Today")), (1, String(localized: "Yesterday")), (7, String(localized: "Last week")), (30, String(localized: "Last month"))] }

    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var textSize
    @ScaledMetric(relativeTo: .largeTitle) private var titleSize = 44.0
    @State private var step = Step.train
    @State private var lifts = true
    @State private var wods = false
    @State private var runs = false
    @State private var level: HelpLevel?
    @State private var lift = Lift.squat
    @State private var weight = 20.0
    @State private var reps = 5
    @State private var daysAgo = 7
    @State private var set: FirstSet?
    @State private var isShort = false
    @FocusState private var isTyping: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                progress.padding(.horizontal, 20).padding(.top, isShort ? 10 : 16)
                switch step {
                case .train: train
                case .best: best
                case .colour: colour
                }
            }
            .padding(.bottom, 12)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) { bottom }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.rubber.ignoresSafeArea())
        .environment(\.colorScheme, .dark)
        .onGeometryChange(for: Bool.self) { $0.size.height < 700 } action: { isShort = $0 }
        .animation(.snappy(duration: 0.3), value: step)
        .preferredColorScheme(.dark) // the clock and the battery too
    }

    // MARK: Steps

    private var steps: [Step] { lifts || wods ? [.train, .best, .colour] : [.train, .colour] }

    /// Each step puts a plate on the bar.
    private var progress: some View {
        let at = (steps.firstIndex(of: step) ?? 0) + 1
        return ZStack(alignment: .leading) {
            Capsule().fill(Color(hex: 0x6b7078)).frame(height: 6)
            HStack(spacing: 5) {
                ForEach(1...steps.count, id: \.self) { n in
                    RoundedRectangle(cornerRadius: 4).fill(n <= at ? Color.white : .rubber).strokeBorder(n <= at ? Color.white : Color(hex: 0x6b7078), lineWidth: 2).frame(width: 16, height: 34)
                }
            }
            .padding(.leading, 26)
        }
        .accessibilityElement()
        .accessibilityLabel("Step \(at) of \(steps.count)")
    }

    private func heading(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: isShort ? titleSize * 0.85 : titleSize, weight: .semibold).width(.condensed)).lineLimit(2).minimumScaleFactor(0.6).accessibilityAddTraits(.isHeader)
            Text(detail).foregroundStyle(Color.quietOnDark).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 20).padding(.top, isShort ? 14 : 26)
    }

    private var train: some View {
        VStack(alignment: .leading, spacing: 0) {
            heading(String(localized: "What do you train?"), String(localized: "Pick all that fit. It decides which tabs and questions you get."))
            VStack(spacing: 10) {
                card(String(localized: "Lifting"), String(localized: "Sets, plates, records"), $lifts) { Lifter(pose: .floor, suit: .steel).frame(height: isShort ? 88 : 122) }
                card(String(localized: "WODs"), String(localized: "Workouts and their scores"), $wods) { Lifter(pose: .hang, suit: .steel).frame(height: isShort ? 96 : 134) }
                card(String(localized: "Running"), String(localized: "Around your lifts"), $runs) { bars.foregroundStyle(runs ? Color.rubber : Color(hex: 0x6b7078)) }
            }
            .padding(.horizontal, 20).padding(.top, isShort ? 14 : 22)
        }
    }

    private var bars: some View {
        HStack(alignment: .bottom, spacing: 4) {
            ForEach(Array([(40.0, 0.48), (18, 1), (12, 0.48), (18, 1), (30, 0.48)].enumerated()), id: \.offset) { UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 4).frame(width: $0.element.0, height: 84 * $0.element.1) }
        }
    }

    private func card(_ title: String, _ detail: String, _ isOn: Binding<Bool>, @ViewBuilder _ picture: () -> some View) -> some View {
        Button { isOn.wrappedValue.toggle() } label: {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 3) {
                    Image(systemName: isOn.wrappedValue ? "checkmark.circle.fill" : "circle").font(.title2).foregroundStyle(isOn.wrappedValue ? Color.rubber : Color(hex: 0x8a8f98))
                    Spacer(minLength: 0)
                    Text(title).font(.system(.title, weight: .semibold).width(.condensed))
                    Text(detail).font(.subheadline).foregroundStyle(isOn.wrappedValue ? Color(hex: 0x5c5d63) : .quietOnDark)
                }
                .padding(.vertical, isShort ? 12 : 16)
                Spacer(minLength: 0)
                if !textSize.isAccessibilitySize { picture() }
            }
            .padding(.horizontal, 20)
            .frame(maxWidth: .infinity, minHeight: isShort ? 108 : 138)
            .foregroundStyle(isOn.wrappedValue ? Color.rubber : .white)
            .background(isOn.wrappedValue ? Color.white : .mat)
            .clipShape(.rect(cornerRadius: 22))
            .contentShape(.rect(cornerRadius: 22))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title): \(detail)")
        .accessibilityAddTraits(isOn.wrappedValue ? [.isButton, .isSelected] : .isButton)
    }

    private var best: some View {
        VStack(alignment: .leading, spacing: isShort ? 12 : 20) {
            heading(lift.question, String(localized: "A set you really did. Klift starts from it."))
            Picker("Lift", selection: $lift) { ForEach(Lift.allCases) { Text($0.short).tag($0) } }.pickerStyle(.segmented).padding(.horizontal, 20)
            HStack {
                round("minus", String(localized: "2.5 kg less")) { change(-2.5) }
                BigNumber(shown(weight), size: isShort ? 96 : 132).frame(maxWidth: .infinity).contentTransition(.numericText(value: weight)).accessibilityLabel("\(shown(weight)) kg")
                round("plus", String(localized: "2.5 kg more")) { change(2.5) }
            }
            .padding(.horizontal, 20).padding(.top, isShort ? 0 : 12)
            VStack(spacing: isShort ? 10 : 16) {
                Text("kg").foregroundStyle(Color.quietOnDark)
                BarView(plates: PlateLoad(total: weight, bar: 20)?.plates ?? []) { change(-2 * $0) }
                PlatePills { change(2 * $0) }
                HStack(spacing: 8) {
                    RepsStepper(text: counted(reps, .rep), less: String(localized: "One rep less"), more: String(localized: "One rep more")) { reps = min(30, max(1, reps + $0)) }
                    Menu {
                        Picker("Day", selection: $daysAgo) { ForEach(Self.days, id: \.0) { Text($0.1).tag($0.0) } }
                    } label: {
                        Label(Self.days.first { $0.0 == daysAgo }?.1 ?? "", systemImage: "calendar").font(.headline).lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal, 16).frame(minHeight: 58).background(.white.opacity(0.08), in: .capsule).contentShape(.capsule)
                    }
                    .menuStyle(.button).buttonStyle(.plain)
                    .accessibilityLabel("When: \(Self.days.first { $0.0 == daysAgo }?.1 ?? "")")
                }
            }
            .padding(.horizontal, 20)
        }
    }

    private func change(_ kilos: Double) { withAnimation(.snappy(duration: 0.25)) { weight = min(500, max(20, weight + kilos)) } }

    private func round(_ symbol: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).font(.title3.weight(.semibold)).frame(width: 56, height: 56).background(.white.opacity(0.14), in: .circle).contentShape(.circle) }.buttonStyle(.plain).accessibilityLabel(label)
    }

    private var colour: some View {
        VStack(alignment: .leading, spacing: 0) {
            heading(String(localized: "Pick your colour"), String(localized: "Your lifter wears it, and your days get it."))
            if !isTyping, !textSize.isAccessibilitySize {
                Lifter(pose: .low, suit: model.me.colour.color).frame(height: isShort ? 180 : 276).frame(maxWidth: .infinity).padding(.top, 10)
                Floor()
            }
            VStack(alignment: .leading, spacing: 24) {
                YourColours()
                YourName(isTyping: $isTyping)
            }
            .padding(.horizontal, 20).padding(.top, 24)
        }
    }

    // MARK: Buttons

    private var bottom: some View {
        VStack(spacing: 2) {
            if step == .colour, let problem = model.problem { Problem(problem).font(.callout).padding(.bottom, 8) }
            Button { next(isSkipped: false) } label: {
                Group { if model.isBusy { ProgressView() } else { Text(step == .colour ? String(localized: "Go to today") : String(localized: "firstDay.next", defaultValue: "Next")) } }.font(.title3.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 64).background(Color.kliftRed.opacity(canGoOn ? 1 : 0.35), in: .capsule).contentShape(.capsule)
            }
            .buttonStyle(.plain)
            .disabled(!canGoOn || model.isBusy)
            // The last step has nothing to skip, unless its answers can't be saved now: it never keeps you here
            let hasFailed = step == .colour && model.problem != nil
            Button(hasFailed ? "Go to today without saving" : "Skip") { hasFailed ? model.leaveFirstDay() : next(isSkipped: true) }
                .font(.headline).buttonStyle(.plain).frame(height: 44)
                .opacity(step != .colour || hasFailed ? 1 : 0).disabled(step == .colour && !hasFailed || model.isBusy).accessibilityHidden(step == .colour && !hasFailed)
        }
        .padding(.horizontal, 20).padding(.top, 8)
        .background(Color.rubber)
    }

    /// An empty bar isn't an answer: nobody should save it by tapping Next.
    private var canGoOn: Bool { step == .train ? lifts || wods || runs : step == .best ? weight > 20 : true }

    private func next(isSkipped: Bool) {
        switch step {
        case .train:
            level = isSkipped ? nil : runs ? .journal : .lifts
            step = steps[1]
        case .best:
            set = isSkipped ? nil : model.log?.exercises.first { $0.name == lift.rawValue }.map { // data
                FirstSet($0, weightKg: weight, reps: reps, day: calendarDay(Calendar.current.date(byAdding: .day, value: -daysAgo, to: .now) ?? .now))
            }
            step = .colour
        case .colour:
            isTyping = false
            Task { await model.finishFirstDay(level: level, set: set) }
        }
    }
}

/// The six colours. Red isn't one: it means "do this now".
struct YourColours: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 0) {
            ForEach(YourColour.allCases) { colour in
                let isOn = model.me.colour == colour
                Button { model.me.colour = colour } label: {
                    Circle().fill(colour.color).overlay { Circle().strokeBorder(Color.primary.opacity(0.18), lineWidth: 1) }.frame(width: 42, height: 42)
                        .padding(5).overlay { if isOn { Circle().strokeBorder(Color.primary, lineWidth: 3) } }.contentShape(.circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(colour.name)
                .accessibilityAddTraits(isOn ? .isSelected : [])
                if colour != YourColour.allCases.last { Spacer(minLength: 0) }
            }
        }
        .sensoryFeedback(.selection, trigger: model.me.colour)
    }
}

/// What Klift calls you, next to the plate it goes on. You can leave it empty.
struct YourName: View {
    @Environment(AppModel.self) private var model
    let isTyping: FocusState<Bool>.Binding

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("What should Klift call you?").font(.subheadline).foregroundStyle(Color.quiet)
            HStack(spacing: 10) {
                YourPlate(me: model.me, size: 56)
                TextField("Optional", text: Binding { model.me.name } set: { model.me.name = String($0.prefix(Me.longestName)) })
                    .font(.title3.weight(.medium)).textContentType(.givenName).submitLabel(.done).autocorrectionDisabled()
                    .focused(isTyping)
                    .padding(.horizontal, 20).frame(minHeight: 56).background(Color.primary.opacity(0.08), in: .capsule)
                    .accessibilityLabel("Your name")
            }
        }
    }
}
