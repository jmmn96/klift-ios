import KliftKit
import SwiftUI

/// Logs a new lift one set at a time (klift ADR 0031): one set fills the screen, then its rest. The main button
/// never moves. More sets, notes and how the lift is done are under "All sets". The rules are in `LiftDraft`.
struct SetFocus: View {
    @Environment(AppModel.self) private var model
    @AppStorage("bar") private var bar = 20.0
    @FocusState private var isTyping: Bool
    @State private var chosen: UUID?
    @State private var hidesRest = false
    @State private var nudges = 0
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.dynamicTypeSize) private var textSize
    @ScaledMetric(relativeTo: .title) private var unitWidth = 40.0
    let draft: LiftDraft
    let exercise: Exercise
    let onChange: () -> Void

    private var clock: RestClock { .shared }
    /// The set you tapped, else the next one to do, else the last.
    private var set: DraftSet? { draft.sets.first { $0.id == chosen } ?? draft.next?.set ?? draft.sets.last }

    var body: some View {
        Group {
            if let timer = clock.timer, !timer.isOver, !hidesRest, let next = draft.next {
                RestFocus(draft: draft, exercise: exercise, timer: timer, next: next) { hidesRest = true }
            } else if let set {
                oneSet(set)
            }
        }
        .foregroundStyle(.white)
        .background(Color.rubber.ignoresSafeArea())
        .environment(\.colorScheme, .dark)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .disabled(model.isBusy)
        .onAppear {
            if let first = model.firstSet, draft.sets.indices.contains(first) { chosen = draft.sets[first].id }
            model.firstSet = nil
        }
        .sensoryFeedback(.impact(weight: .light), trigger: nudges) { _, _ in !reducesMotion }
    }

    private func nudge(_ set: DraftSet, by kilos: Double) {
        model.draft?.nudge(set.id, by: kilos, bar: bar)
        nudges += 1
    }

    private func oneSet(_ set: DraftSet) -> some View {
        let number = (draft.sets.firstIndex { $0.id == set.id } ?? 0) + 1
        return GeometryReader { space in
            // A short screen (iPhone SE) or large text: what you need for every set must fit without scrolling.
            // The plates to tap are under "All sets" then.
            let isShort = space.size.height < 560
            ScrollView {
                VStack(spacing: isShort ? 8 : 12) {
                    heading.lineLimit(isShort ? 1 : 2)
                    progress(current: set, isShort: isShort)
                    Spacer(minLength: 0)
                    weight(set, number, size: isShort ? (textSize.isAccessibilitySize ? 74 : 88) : space.size.height < 640 ? 100 : 116, width: space.size.width - 40)
                    if !isTyping {
                        load(set, isShort: isShort)
                        Spacer(minLength: 0)
                        repsAndMarks(set)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 8)
                .frame(minHeight: space.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .safeAreaInset(edge: .bottom) { if !isTyping { mainButton(set, number) } }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { isTyping = false }
            }
        }
    }

    private var heading: some View {
        Button(action: onChange) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(exercise.name).font(.title2.weight(.semibold)).multilineTextAlignment(.leading)
                    Image(systemName: "chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(Color.quiet)
                }
                Text(lastTime).font(.subheadline).foregroundStyle(Color.quiet).lineLimit(1).minimumScaleFactor(0.8) // two lines push the row above the main button under it
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Changes the exercise")
    }

    private var lastTime: String {
        guard let log = model.log, let session = log.session(draft.sessionId), let last = log.lastTime(exercise.id, before: session) else {
            return "Nothing logged before this"
        }
        return "\(dayText(last.performedOn)): \(last.summary)"
    }

    /// The whole lift as cells, or as thin bars on a short screen. Tapping one opens it.
    @ViewBuilder private func progress(current: DraftSet, isShort: Bool) -> some View {
        let sets = Array(draft.sets.enumerated())
        if isShort || sets.count > 5 {
            HStack(spacing: 6) {
                ForEach(sets, id: \.element.id) { index, set in
                    cell(index, set) {
                        Capsule().fill(set.isDone ? .white : set.id == current.id ? Color.kliftRed : .white.opacity(0.22))
                            .frame(height: 6).frame(maxWidth: .infinity, minHeight: 28).contentShape(.rect)
                    }
                }
            }
        } else {
            LazyVGrid(columns: SetCell.columns(sets.count), spacing: 6) {
                ForEach(sets, id: \.element.id) { index, set in
                    cell(index, set) {
                        SetCell(weight: parseNumber(set.weight) ?? 0, reps: set.reps.isEmpty || !exercise.timed ? set.reps : "\(set.reps) s", isWarmup: set.isWarmup, state: set.isDone ? .done : set.id == current.id ? .current : .planned,
                                isMissing: set.weight.trimmingCharacters(in: .whitespaces).isEmpty && exercise.hasWeight, height: 48)
                    }
                }
            }
        }
    }

    private func cell(_ index: Int, _ set: DraftSet, @ViewBuilder _ look: () -> some View) -> some View {
        Button { chosen = set.id } label: { look() }
            .buttonStyle(.plain)
            .accessibilityLabel("Show set \(index + 1)")
            .accessibilityValue(set.isDone ? "done" : "not done")
    }

    private func weight(_ set: DraftSet, _ number: Int, size: Double, width: Double) -> some View {
        let step = exercise.step ?? 2.5, text = set.weight.isEmpty ? "0" : set.weight
        let fitting = Self.size(of: text, upTo: size, width: width - 2 * (Self.round + 8) - unitWidth - 8)
        return VStack(spacing: 0) {
            HStack(spacing: 10) { // one line: a second one pushes the row above the main button under it
                Text("Set \(number) of \(draft.sets.count)\(set.isWarmup ? " · warm-up" : "")").foregroundStyle(Color.quiet)
                if let step = draft.stepToShow, draft.hasStep(set) { StepNote(step: step) }
            }
            .font(.subheadline).lineLimit(1).minimumScaleFactor(0.7).fixedSize(horizontal: false, vertical: true).dynamicTypeSize(...DynamicTypeSize.xxxLarge) // smaller only when it is too wide
            HStack(spacing: 8) {
                round("minus", "\(plain(step)) kg less") { nudge(set, by: -step) }
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                TextField("0", text: Binding { model.draft?.sets.first { $0.id == set.id }?.weight ?? "" } set: { model.draft?.type($0, in: .weight, of: set.id) })
                    .font(.system(size: fitting, weight: .semibold).width(.condensed))
                    .monospacedDigit()
                    .multilineTextAlignment(.center)
                    .keyboardType(.decimalPad)
                    .focused($isTyping)
                    .fixedSize(horizontal: true, vertical: false)
                    .accessibilityLabel("Weight in kg")
                    .opacity(isTyping ? 1 : 0.02) // a field can't roll its number: the text over it does. At 0 it would take no taps
                    .overlay {
                        if !isTyping {
                            Text(text).font(.system(size: fitting, weight: .semibold).width(.condensed)).monospacedDigit().fixedSize()
                                .foregroundStyle(set.weight.isEmpty ? AnyShapeStyle(Color.quiet) : AnyShapeStyle(.white))
                                .contentTransition(reducesMotion ? .identity : .numericText(value: parseNumber(set.weight) ?? 0))
                                .animation(reducesMotion ? nil : .snappy(duration: 0.25), value: set.weight)
                                .allowsHitTesting(false).accessibilityHidden(true)
                        }
                    }
                Text("kg").font(.title.weight(.medium)).foregroundStyle(Color.quiet)
                }
                .frame(maxWidth: .infinity)
                round("plus", "\(plain(step)) kg more") { nudge(set, by: step) }
            }
        }
    }

    private static let round = 56.0

    /// −, and + on the other side of the weight. Gone while you type, but they keep their place.
    private func round(_ symbol: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).font(.title3.weight(.semibold)).frame(width: Self.round, height: Self.round).background(.white.opacity(0.14), in: .circle).contentShape(.circle) }
            .buttonStyle(.plain)
            .accessibilityLabel(label)
            .opacity(isTyping ? 0 : 1).disabled(isTyping)
    }

    /// "102.5" is too wide for a small screen at the size of "100".
    private static func size(of text: String, upTo size: Double, width: Double) -> Double {
        let font = UIFont.monospacedDigitSystemFont(ofSize: 100, weight: .semibold), narrow = UIFont.systemFont(ofSize: 100, weight: .semibold, width: .condensed)
        let wide = min((text as NSString).size(withAttributes: [.font: font]).width, (text as NSString).size(withAttributes: [.font: narrow]).width * 1.06)
        return min(size, 100 * width / max(1, wide))
    }

    @ViewBuilder private func load(_ set: DraftSet, isShort: Bool) -> some View {
        if exercise.isBarbell {
            let plates = parseNumber(set.weight).flatMap { PlateLoad(total: $0, bar: bar) }
            VStack(spacing: 10) {
                BarView(plates: plates?.plates ?? []) { nudge(set, by: -2 * $0) }.opacity(plates == nil ? 0.45 : 1)
                if !isShort || !textSize.isAccessibilitySize { // or the row under it doesn't fit: "All sets" has it too
                Text(plates.map { $0.plates.isEmpty ? "Empty \(plain(bar)) kg bar" : "\(plain(bar)) kg bar + \($0.plates.map(plain).joined(separator: " · ")) each side" } ?? "Tap a plate, or type a weight")
                    .font(.subheadline).foregroundStyle(Color.quiet)
                }
                if !isShort {
                    HStack(spacing: 8) {
                        ForEach([25, 20, 15, 10, 5, 2.5], id: \.self) { plate in
                            Button { nudge(set, by: 2 * plate) } label: {
                                Text(plain(plate)).font(.subheadline.weight(.semibold)).minimumScaleFactor(0.7).lineLimit(1)
                                    .foregroundStyle(plate == 15 || plate == 5 ? Color.rubber : .white)
                                    .frame(maxWidth: .infinity).frame(height: 44)
                                    .background(Color.plate(plate), in: .capsule)
                            }
                            .accessibilityLabel("Add a pair of \(plain(plate)) kg plates")
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        } else {
            if !isShort { MoveView(exercise: exercise, height: 170) }
            if let caption = ["dumbbell": "Weight per hand", "kettlebell": "Weight per bell", "bodyweight": "Add kg only if you load it"][exercise.equipment] {
                Text(caption).font(.subheadline).foregroundStyle(Color.quiet)
            }
        }
    }

    /// One row under the weight. Its text stops growing at some point: a second row would be under the main button on a small screen.
    private func repsAndMarks(_ set: DraftSet) -> some View {
        HStack(spacing: 8) {
            stepper(set.reps.isEmpty ? exercise.countName.capitalized : "\(set.reps) \(exercise.timed ? "s" : set.reps == "1" ? "rep" : "reps")", less: exercise.timed ? "\(LiftDraft.secondsStep) seconds less" : "One rep less", more: exercise.timed ? "\(LiftDraft.secondsStep) seconds more" : "One rep more") { model.draft?.nudgeReps(set.id, by: $0) }
            mark("Warm-up", isOn: set.isWarmup) { model.draft?.toggleWarmup(set.id) }
            if exercise.unilateral {
                mark(set.side == .left ? "Left" : set.side == .right ? "Right" : "Both", isOn: set.side != nil) { model.draft?.nextSide(set.id) }
                    .accessibilityLabel(set.side == .left ? "Left side" : set.side == .right ? "Right side" : "Both sides")
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private func stepper(_ text: String, less: String, more: String, _ change: @escaping (Int) -> Void) -> some View {
        HStack(spacing: 0) {
            Button { change(-1) } label: { Image(systemName: "minus").frame(width: 48, height: 48).background(.white.opacity(0.14), in: .circle) }.accessibilityLabel(less)
            Text(text).font(.headline).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity)
            Button { change(1) } label: { Image(systemName: "plus").frame(width: 48, height: 48).background(.white.opacity(0.14), in: .circle) }.accessibilityLabel(more)
        }
        .font(.headline)
        .buttonStyle(.plain)
        .padding(5)
        .background(.white.opacity(0.08), in: .capsule)
    }

    private func mark(_ text: String, isOn: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(text).font(.subheadline.weight(.medium)).foregroundStyle(isOn ? Color.rubber : .white).padding(.horizontal, 14).lineLimit(1).minimumScaleFactor(0.8).frame(minHeight: 58)
                .background(isOn ? Color.white : .white.opacity(0.08), in: .capsule)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func mainButton(_ set: DraftSet, _ number: Int) -> some View {
        let count = draft.countToSave, isFinished = draft.next == nil && chosen == nil
        return VStack(spacing: 8) {
            if let problem = model.problem { Problem(problem).font(.callout) }
            if clock.timer?.isOver == false { RestBar().background(.white.opacity(0.12), in: .capsule) } // when it is over, this screen says so
            Button {
                if isFinished { return save() }
                model.toggleDone(set, number: number)
                chosen = nil
                hidesRest = false
            } label: {
                Group {
                    if model.isBusy { ProgressView() } else {
                        Text(isFinished ? "Save \(counted(count, "set"))" : set.isDone ? "Set \(number) not done" : "Set \(number) done")
                    }
                }
                .font(.title2.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 76)
                .background(set.isDone && !isFinished ? AnyShapeStyle(.white.opacity(0.16)) : AnyShapeStyle(Color.kliftRed), in: .capsule)
            }
            .buttonStyle(.plain)
            // Always here, so the main button doesn't move when it appears
            Button("Stop here and save \(counted(count, "set"))", action: save)
                .font(.subheadline.weight(.medium))
                .frame(minHeight: 32)
                .opacity(count > 0 && !isFinished ? 1 : 0)
                .disabled(count == 0 || isFinished)
                .accessibilityHidden(count == 0 || isFinished)
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 4)
        .background(Color.rubber)
    }

    private func save() { Task { await model.saveLift() } }
}

/// "+2.5 kg", and the way back to last time's numbers (klift ADR 0058).
struct StepNote: View {
    @Environment(AppModel.self) private var model
    let step: NextStep

    var body: some View {
        HStack(spacing: 10) {
            Text("\(Image(systemName: step.isUp ? "arrow.up" : "arrow.down")) \(step.text)").fontWeight(.semibold)
                .accessibilityLabel("\(step.text) from last time")
            Button { model.draft?.useLastTime() } label: { Text("Same as last time").underline().contentShape(.rect.inset(by: -13)) }.buttonStyle(.plain) // easier to hit than it is high
        }
        .lineLimit(1).minimumScaleFactor(0.7)
    }
}

/// The rest fills the screen and drains away. Under it: how hard the set was, and what comes next.
private struct RestFocus: View {
    @Environment(AppModel.self) private var model
    let draft: LiftDraft
    let exercise: Exercise
    let timer: RestTimer
    let next: (number: Int, set: DraftSet)
    let onShowSet: () -> Void

    @AppStorage("bar") private var bar = 20.0
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var appeared = Date.now
    private var clock: RestClock { .shared }

    var body: some View {
        GeometryReader { space in
            let isShort = space.size.height < 560
            ScrollView {
                VStack(spacing: isShort ? 10 : 16) {
                    Spacer(minLength: 0)
                    VStack(spacing: isShort ? 0 : 4) {
                        Text(timer.isPaused ? "Paused" : "Rest").font(.headline).foregroundStyle(.white.opacity(0.8))
                        RestTime(timer: timer)
                            .font(.system(size: isShort ? 84 : space.size.height < 640 ? 108 : 132, weight: .semibold).width(.condensed))
                            .minimumScaleFactor(0.5).lineLimit(1).multilineTextAlignment(.center)
                        Text("of \(clockText(timer.total))").foregroundStyle(.white.opacity(0.8))
                    }
                    Spacer(minLength: 0)
                    if let last = draft.sets.last(where: \.isDone) { effort(last) }
                    nextSet(showsBar: !isShort && !textSize.isAccessibilitySize)
                    HStack(spacing: 10) {
                        control("−15 s", "15 seconds less") { clock.add(-15) }
                        control("+15 s", "15 seconds more") { clock.add(15) }.accessibilityIdentifier("rest-more")
                        control(timer.isPaused ? "Resume" : "Pause", timer.isPaused ? "Resume" : "Pause") { clock.togglePause() }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 8)
                .frame(minHeight: space.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 8) {
                // In the place of "Set done": a double tap there must not skip the rest
                Button { if Date.now.timeIntervalSince(appeared) > 0.8 { clock.stop() } } label: {
                    Text("Skip the rest").font(.title2.weight(.semibold)).foregroundStyle(Color.rubber).frame(maxWidth: .infinity, minHeight: 76).background(.white, in: .capsule)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("skip-rest") // the timer above the tab bar, behind this screen, has the same label
                Color.clear.frame(height: 32) // as high as "Stop here and save": the button stays where "Set done" was
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 4)
        }
        .background(alignment: .bottom) {
            TimelineView(.animation(minimumInterval: 0.25, paused: timer.isPaused)) { context in
                GeometryReader { space in
                    (timer.isEnding(at: context.date) ? Color(red: 0.5, green: 0.09, blue: 0.075) : Color(red: 0.137, green: 0.149, blue: 0.173))
                        .frame(height: (space.size.height + 80) * timer.level(at: context.date))
                        .frame(maxHeight: .infinity, alignment: .bottom)
                }
            }
            .ignoresSafeArea()
            .accessibilityHidden(true)
        }
    }

    private func effort(_ set: DraftSet) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("How hard was that? RPE").font(.subheadline)
            HStack(spacing: 6) {
                ForEach([7, 7.5, 8, 8.5, 9, 9.5, 10], id: \.self) { rpe in
                    let isOn = parseNumber(set.rpe) == rpe
                    Button { model.draft?.rate(set.id, rpe: rpe) } label: {
                        Text(plain(rpe)).font(.subheadline.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                            .foregroundStyle(isOn ? Color.rubber : .white)
                            .frame(maxWidth: .infinity).frame(height: 44)
                            .background(isOn ? Color.white : .white.opacity(0.1), in: .capsule)
                    }
                    .accessibilityLabel("RPE \(plain(rpe))")
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }
            .buttonStyle(.plain)
        }
    }

    private func nextSet(showsBar: Bool) -> some View {
        let load = showsBar && exercise.isBarbell ? parseNumber(next.set.weight).flatMap { PlateLoad(total: $0, bar: bar) } : nil
        let weight = parseNumber(next.set.weight) ?? 0, before = draft.sets.last(where: \.isDone).flatMap { parseNumber($0.weight) }
        return Button(action: onShowSet) {
            VStack(spacing: 10) {
              HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Next: set \(next.number) of \(draft.sets.count)").font(.subheadline).foregroundStyle(.white.opacity(0.75))
                    Text(exercise.text(weight, Int(parseNumber(next.set.reps) ?? 0))).font(.board(.title)).monospacedDigit()
                    if weight > 0, let before { Text(weightChange(from: before, to: weight, isBarbell: exercise.isBarbell)).font(.subheadline) }
                }
                Spacer()
                if load == nil { PlateStack(exercise: exercise, weight: weight) }
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.white.opacity(0.6))
              }
              if let load { BarView(plates: load.plates) }
            }
            .padding(16)
            .background(.white.opacity(0.08), in: .rect(cornerRadius: 24))
        }
        .buttonStyle(.plain)
        .accessibilityHint("Shows the set, so you can change it")
    }

    private func control(_ text: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(text).font(.headline).frame(maxWidth: .infinity, minHeight: 52).background(.white.opacity(0.1), in: .capsule) }
            .buttonStyle(.plain)
            .accessibilityLabel(label)
    }
}
