import KliftKit
import SwiftUI

/// Logs a new lift one set at a time (klift ADR 0031): one set fills the screen, then its rest, and after the last one the next lift of the plan
/// (klift ADR 0067). The main button never moves. More sets, notes and how the lift is done are under "All sets". The rules are in `LiftDraft` and `Flow.swift`.
struct SetFocus: View {
    @Environment(AppModel.self) private var model
    @AppStorage("bar") private var bar = 20.0
    @FocusState private var isTyping: Bool
    @State private var chosen: UUID?
    @State private var hidesRest = false
    @State private var nudges = 0
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.dynamicTypeSize) private var textSize
    @ScaledMetric(relativeTo: .largeTitle) private var nameSize = 40.0
    let draft: LiftDraft
    let exercise: Exercise
    let onChange: () -> Void

    private var clock: RestClock { .shared }
    /// The set you tapped, else the next one to do, else the last.
    private var set: DraftSet? { draft.sets.first { $0.id == chosen } ?? draft.next?.set ?? draft.sets.last }

    var body: some View {
        Group {
            if let timer = clock.timer, !timer.isOver, !hidesRest, let next = draft.next {
                RestFocus(draft: draft, exercise: exercise, timer: timer, next: next, onOpen: open) { hidesRest = true }
            } else if draft.next == nil, chosen == nil {
                LiftDone(draft: draft, exercise: exercise, onOpen: open)
            } else if let set {
                oneSet(set)
            }
        }
        .foregroundStyle(.white)
        .background(Color.rubber.ignoresSafeArea())
        .environment(\.colorScheme, .dark)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .navigationBarTitleDisplayMode(.inline)
        .disabled(model.isBusy)
        .onAppear {
            if let first = model.firstSet, draft.sets.indices.contains(first) { chosen = draft.sets[first].id }
            model.firstSet = nil
        }
        .sensoryFeedback(.impact(weight: .light), trigger: nudges) { _, _ in !reducesMotion }
        .sensoryFeedback(.impact(weight: .medium), trigger: draft.sets.count(where: \.isDone)) { $1 > $0 } // a set done: felt, also when you look at the bar
    }

    private func open(_ set: UUID) { (chosen, hidesRest) = (set, true) }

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
                    SessionMarks(draft: draft, current: set.id, onOpen: open)
                    heading(set, number, isShort: isShort)
                    Spacer(minLength: 0)
                    weight(set, number, size: isShort ? (textSize.isAccessibilitySize ? 74 : 88) : space.size.height < 560 + 40 ? 104 : 128, width: space.size.width - 40)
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

    private func heading(_ set: DraftSet, _ number: Int, isShort: Bool) -> some View {
        Button(action: onChange) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(exercise.name).font(.system(size: isShort ? nameSize * 0.75 : nameSize, weight: .semibold).width(.condensed)).lineLimit(1).minimumScaleFactor(0.5)
                    Image(systemName: "chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(Color.quiet)
                }
                // One line: a second one pushes the row above the main button under it
                Text("Set \(number) of \(draft.sets.count)\(set.isWarmup ? ", warm-up" : ""). \(lastTime)").font(.subheadline).foregroundStyle(Color.quiet).lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Changes the exercise")
    }

    private var lastTime: String {
        guard let log = model.log, let session = log.session(draft.sessionId), let last = log.source(of: draft, before: session) else {
            return "Nothing logged before this"
        }
        return "\(dayText(last.performedOn)): \(last.summary)"
    }

    private func weight(_ set: DraftSet, _ number: Int, size: Double, width: Double) -> some View {
        let step = exercise.step ?? 2.5, text = set.weight.isEmpty ? "0" : set.weight
        let fitting = Self.size(of: text, upTo: size, width: width - 2 * (Self.round + 8))
        return VStack(spacing: 0) {
            HStack(spacing: 8) {
                round("minus", "\(plain(step)) kg less") { nudge(set, by: -step) }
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
                .frame(maxWidth: .infinity)
                round("plus", "\(plain(step)) kg more") { nudge(set, by: step) }
            }
            HStack(spacing: 10) { // always here, so nothing under it moves
                Text("kg").foregroundStyle(Color.quiet)
                if let step = draft.stepToShow, draft.hasStep(set) { StepNote(step: step) }
            }
            .font(.subheadline).lineLimit(1).minimumScaleFactor(0.7).fixedSize(horizontal: false, vertical: true).dynamicTypeSize(...DynamicTypeSize.xxxLarge) // smaller only when it is too wide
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
        let count = draft.countToSave, isLooking = draft.next == nil // every set is done, and you opened one again
        return MainButton(set.isDone ? "Set \(number) not done" : "Set \(number) done", isRed: !set.isDone) {
            model.toggleDone(set, number: number)
            chosen = nil
            hidesRest = false
        } under: {
            if isLooking { Button("Leave it as it is") { chosen = nil } } else if count > 0 { Button("Stop here and save \(counted(count, "set"))") { Task { await model.saveLift() } } }
        }
    }
}

/// The one button at the bottom of logging, always at the same height: with a line under it, also when that is empty.
private struct MainButton<Under: View>: View {
    @Environment(AppModel.self) private var model
    let title: String
    let isRed: Bool
    let action: () -> Void
    let under: Under

    init(_ title: String, isRed: Bool = true, action: @escaping () -> Void, @ViewBuilder under: () -> Under) { (self.title, self.isRed, self.action, self.under) = (title, isRed, action, under()) }

    var body: some View {
        VStack(spacing: 8) {
            if let problem = model.problem { Problem(problem).font(.callout) }
            if RestClock.shared.timer?.isOver == false { RestBar().background(.white.opacity(0.12), in: .capsule) } // when it is over, this screen says so
            Button(action: action) {
                Group { if model.isBusy { ProgressView() } else { Text(title).lineLimit(1).minimumScaleFactor(0.6).padding(.horizontal, 16) } }
                    .font(.title2.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 76)
                    .background(isRed ? AnyShapeStyle(Color.kliftRed) : AnyShapeStyle(.white.opacity(0.16)), in: .capsule)
            }
            .buttonStyle(.plain)
            HStack(spacing: 28) { under }.font(.subheadline.weight(.medium)).buttonStyle(.plain).frame(height: 32)
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 4)
        .background(Color.rubber)
    }
}

/// The whole session at the top: a mark for each set, white when it is done, red for the one in hand. The marks of this lift open its sets.
private struct SessionMarks: View {
    @Environment(AppModel.self) private var model
    let draft: LiftDraft
    let current: UUID?
    let onOpen: (UUID) -> Void

    var body: some View {
        let marks = model.marks, gap = marks.count > 4 ? 8.0 : 14
        GeometryReader { space in
            let all = space.size.width - gap * Double(max(0, marks.count - 1)), even = all / Double(max(1, marks.count))
            // The sets of this lift are buttons: they get room to be hit
            let mine = marks.count < 2 ? all : min(all * 0.6, max(even, Double(draft.sets.count) * 32)), other = marks.count < 2 ? 0 : (all - mine) / Double(marks.count - 1)
            HStack(spacing: gap) {
                ForEach(marks) { mark in
                    let name = Text(mark.name).font(.footnote.weight(mark.isCurrent ? .semibold : .regular)).foregroundStyle(mark.isCurrent ? Color.white : Color.quiet).lineLimit(1)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).allowsHitTesting(false)
                    if mark.isCurrent {
                        HStack(spacing: 4) {
                            ForEach(Array(draft.sets.enumerated()), id: \.element.id) { index, set in
                                Button { onOpen(set.id) } label: { bar(set.isDone ? .white : set.id == current ? .kliftRed : .white.opacity(0.26)).contentShape(.rect) }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("Show set \(index + 1)")
                                    .accessibilityValue(set.isDone ? "done" : "not done")
                                    .accessibilityAddTraits(set.id == current ? .isSelected : [])
                            }
                        }
                        .background { if other >= 52 { name.accessibilityHidden(true) } } // alone, or with too many to read: the lift's name is the title under it
                        .frame(width: mine)
                    } else {
                        HStack(spacing: 4) { ForEach(0..<min(mark.total, 12), id: \.self) { bar($0 < mark.done ? .white : .white.opacity(0.26)) } }
                            .background { if other >= 52 { name } }
                            .frame(width: other)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("\(mark.name), \(mark.done) of \(counted(mark.total, "set")) done")
                    }
                }
            }
        }
        .frame(height: 40)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    private func bar(_ colour: Color) -> some View { Capsule().fill(colour).frame(height: 6).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom).padding(.bottom, 8) }
}

/// "Good lift. A new best": three white lights, as on a platform. Only for a real record (klift ADR 0067).
private struct GoodLift: View {
    @Environment(AppModel.self) private var model
    @State private var isFelt = false
    let size: CGFloat

    var body: some View {
        VStack(spacing: size * 0.35) {
            ThreeLights(size: size)
            Text("Good lift. A new best").font(.system(size: max(20, size * 0.8), weight: .semibold).width(.condensed))
        }
        .accessibilityElement(children: .combine)
        .sensoryFeedback(.success, trigger: isFelt)
        .task {
            model.draft?.sawLights = true
            try? await Task.sleep(for: .seconds(0.6))
            isFelt = true
        }
    }
}

/// Every set is done: what you did, and the next lift with its lifter waiting. One tap saves this one and opens that one.
private struct LiftDone: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var textSize
    @ScaledMetric(relativeTo: .largeTitle) private var nameSize = 60.0
    @State private var appeared = Date.now
    let draft: LiftDraft
    let exercise: Exercise
    let onOpen: (UUID) -> Void

    var body: some View {
        let after = model.afterLift
        GeometryReader { space in
            let isShort = space.size.height < 560, isRecord = model.log?.isRecord(draft) == true
            ScrollView {
                VStack(alignment: .leading, spacing: isShort ? 8 : 12) {
                    SessionMarks(draft: draft, current: nil, onOpen: onOpen)
                    Text("\(exercise.name) done").font(.system(.title, weight: .semibold).width(.condensed)).lineLimit(1).minimumScaleFactor(0.6).accessibilityAddTraits(.isHeader)
                    LazyVGrid(columns: SetCell.columns(draft.sets.count), spacing: 6) {
                        ForEach(Array(draft.sets.enumerated()), id: \.element.id) { index, set in
                            Button { onOpen(set.id) } label: {
                                SetCell(weight: parseNumber(set.weight) ?? 0, reps: exercise.timed ? "\(set.reps) s" : set.reps, isWarmup: set.isWarmup, state: .done, height: 48)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Change set \(index + 1), \(exercise.text(parseNumber(set.weight) ?? 0, Int(parseNumber(set.reps) ?? 0)))")
                        }
                    }
                    if isRecord { GoodLift(size: isShort ? 22 : 30).frame(maxWidth: .infinity).padding(.top, isShort ? 2 : 10) }
                    Spacer(minLength: 0)
                    next(after, height: space.size.height * (isShort ? 0.3 : isRecord ? 0.42 : 0.55))
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 8)
                .frame(minHeight: space.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .safeAreaInset(edge: .bottom) {
            MainButton(title(after)) {
                guard Date.now.timeIntervalSince(appeared) > 0.8 else { return } // a double tap on the last "Set done" must not save it
                Task { await model.saveLift(goesOn: true) }
            } under: {
                Button("One more set") { model.draft?.addSet() }
                if after == .finish { Button("Only save") { Task { await model.saveLift() } } }
            }
        }
    }

    private func title(_ after: AfterLift) -> String {
        switch after {
        case .next(let step): "Save, then \(name(step))"
        case .finish: "Save and finish"
        case .back: "Save \(counted(draft.countToSave, "set"))"
        }
    }

    private func name(_ step: Plan.Step) -> String {
        switch step.item {
        case .lift(let id, _): model.log?.exercise(id)?.name ?? ""
        case .wod(let id): model.log?.wod(id)?.name ?? ""
        }
    }

    private func next(_ after: AfterLift, height: CGFloat) -> some View {
        HStack(alignment: .bottom, spacing: 8) {
            if case .next(let step) = after {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Next").foregroundStyle(Color.quiet)
                    Text(name(step)).font(.system(size: nameSize, weight: .semibold).width(.condensed)).lineLimit(2).minimumScaleFactor(0.4)
                    ForEach(details(step), id: \.self) { Text($0).foregroundStyle($0.hasPrefix("Last") ? Color.quiet : .white).lineLimit(2) }
                }
                .padding(.bottom, 20)
            }
            Spacer(minLength: 0)
            if !textSize.isAccessibilitySize { Lifter(pose: pose(after), suit: model.me.colour.color).frame(height: height) }
        }
        .overlay(alignment: .bottom) { Floor().offset(y: 6) }
        .padding(.bottom, 6)
        .accessibilityElement(children: .combine)
    }

    private func pose(_ after: AfterLift) -> LifterPose {
        guard case .next(let step) = after else { return .stand }
        if case .lift(let id, _) = step.item { return LifterPose(toDo: model.log?.exercise(id)) }
        return .hang
    }

    /// "3 sets of 8" and "Last time Mon 21 Dec: 8, 8, 7"
    private func details(_ step: Plan.Step) -> [String] {
        guard let log = model.log, let session = log.session(draft.sessionId) else { return [] }
        guard let lift = model.lift(of: step, in: session), let exercise = lift.exercise else {
            if case .wod(let id) = step.item, let wod = log.wod(id) { return [firstLines(wod.description)] }
            return []
        }
        let work = lift.numbers.filter { !$0.isWarmup }, last = log.source(of: lift, before: session)
        let top = work.max { ($0.weight, $0.reps) < ($1.weight, $1.reps) }
        return [top.map { "\(counted(work.count, "set")) of \($0.weight > 0 ? exercise.text($0.weight, $0.reps) : exercise.times($0.reps))" } ?? "", last.map { "Last time \(dayText($0.performedOn)): \($0.summary)" } ?? ""].filter { !$0.isEmpty }
    }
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

/// The rest fills the screen and drains away. Over it three white lights when the set was a record; under it how hard it was, and what comes next.
private struct RestFocus: View {
    @Environment(AppModel.self) private var model
    let draft: LiftDraft
    let exercise: Exercise
    let timer: RestTimer
    let next: (number: Int, set: DraftSet)
    let onOpen: (UUID) -> Void
    let onShowSet: () -> Void

    @State private var appeared = Date.now
    private var clock: RestClock { .shared }

    var body: some View {
        GeometryReader { space in
            let isShort = space.size.height < 560
            ScrollView {
                VStack(spacing: isShort ? 10 : 16) {
                    SessionMarks(draft: draft, current: next.set.id, onOpen: onOpen)
                    if model.log?.isRecord(lastSetOf: draft) == true { GoodLift(size: isShort ? 22 : 38) }
                    Spacer(minLength: 0)
                    VStack(spacing: isShort ? 0 : 4) {
                        if timer.isPaused { Text("Paused").font(.headline).foregroundStyle(.white.opacity(0.8)) }
                        RestTime(timer: timer)
                            .font(.system(size: isShort ? 84 : space.size.height < 640 ? 124 : 148, weight: .semibold).width(.condensed))
                            .minimumScaleFactor(0.5).lineLimit(1).multilineTextAlignment(.center)
                        Text("of \(clockText(timer.total))").foregroundStyle(.white.opacity(0.8))
                    }
                    Spacer(minLength: 0)
                    if let last = draft.sets.last(where: \.isDone) { effort(last) }
                    HStack(spacing: 10) {
                        control("−15 s", "15 seconds less") { clock.add(-15) }
                        control("+15 s", "15 seconds more") { clock.add(15) }.accessibilityIdentifier("rest-more")
                        control(timer.isPaused ? "Resume" : "Pause", timer.isPaused ? "Resume" : "Pause") { clock.togglePause() }
                    }
                    nextSet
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
            Text("How hard was it? RPE").font(.subheadline)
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

    /// "Next: set 2 of 3", and what goes on the bar when that changes. A tap opens it, so you can change it now.
    private var nextSet: some View {
        let weight = parseNumber(next.set.weight) ?? 0, before = draft.sets.last(where: \.isDone).flatMap { parseNumber($0.weight) }
        return Button(action: onShowSet) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Next: set \(next.number) of \(draft.sets.count)").foregroundStyle(.white.opacity(0.8))
                    if weight > 0, let before, before != weight { Text(weightChange(from: before, to: weight, isBarbell: exercise.isBarbell)).font(.subheadline) }
                }
                Spacer(minLength: 8)
                Text(exercise.text(weight, Int(parseNumber(next.set.reps) ?? 0))).font(.board(.title2)).monospacedDigit()
            }
            .frame(minHeight: 44)
            .contentShape(.rect)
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
