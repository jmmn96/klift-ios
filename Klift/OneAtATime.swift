import KliftKit
import SwiftUI

/// The open session one set at a time (klift ADR 0072): one set fills the screen, then its rest, and after the last one comes the next lift with its drawing.
///
/// It is a second view of the list, and nothing more: it reads `SessionSheet` and changes it through the same calls of `AppModel`. It saves nothing
/// itself and waits for nothing. A view of one set that saved and waited is what froze the app before (klift ADR 0069).
struct OneAtATime: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.dynamicTypeSize) private var textSize
    @AppStorage("bar") private var bar = 20.0
    @ScaledMetric(relativeTo: .largeTitle) private var nameSize = 40.0
    @FocusState private var isTyping: Bool
    /// The lift on screen: it stays, also when it gets done, until you go on.
    @State private var held: UUID?
    /// The set you opened. Without one it is the next to do.
    @State private var chosen: UUID?
    /// The set ticked last on this screen: the rest asks how hard it was.
    @State private var ticked: UUID?
    /// The set that was asked to be done and still misses a number.
    @State private var asked: UUID?
    @State private var hidesRest = false
    @State private var nudges = 0
    /// When the screen last turned into another one.
    @State private var turnedAt = Date.distantPast
    @State private var extra: LiftExtra?
    @State private var isRemoving = false
    /// How high the rest of a finished lift is: the next drawing gets what is left.
    @State private var above = 0.0
    @State private var noted = 0.0
    /// How high the next one's name and details are beside its drawing.
    @State private var worded = 0.0
    let session: TrainingSession
    let log: Log
    let sheet: SessionSheet
    @Binding var isAdding: Bool
    let onFinish: (Date) -> Void

    private var clock: RestClock { .shared }
    private var lift: SessionSheet.Lift? { sheet.shown(held) }
    private var doneCount: Int { sheet.lifts.reduce(0) { $0 + $1.draft.sets.count(where: \.isDone) } }

    private enum Screen: Hashable {
        case rest, set(UUID, isDone: Bool), finished, noLift
    }

    private struct Turn: Hashable {
        let lift: UUID?
        let screen: Screen
    }

    private var screen: Screen {
        guard let lift else { return .noLift }
        let draft = lift.draft
        if let timer = clock.timer, !timer.isOver, !hidesRest, draft.next != nil { return .rest }
        if draft.next == nil, chosen == nil { return .finished }
        guard let set = set(of: draft) else { return .noLift }
        return .set(set.id, isDone: set.isDone)
    }

    /// The one you opened, else the next to do, else the last.
    private func set(of draft: LiftDraft) -> DraftSet? { draft.sets.first { $0.id == chosen } ?? draft.next?.set ?? draft.sets.last }

    private var wods: [Plan.Step] { model.steps(of: session.id).filter { if case .wod = $0.item { true } else { false } } }

    var body: some View {
        content
            .foregroundStyle(.white)
            .background(Color.rubber.ignoresSafeArea())
            .environment(\.colorScheme, .dark)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar(.hidden, for: .tabBar)
            .onAppear { if held == nil { held = sheet.opening } }
            // Ticked or typed elsewhere, as on the lock screen: the view follows
            .onChange(of: sheet.touchedAt) { if let touched = sheet.touched, touched != lift?.id { (held, chosen) = (touched, nil) } }
            .onChange(of: doneCount) { old, new in if new > old { (chosen, hidesRest) = (nil, false) } }
            .onChange(of: model.flagged, initial: true) { _, flagged in if let flagged { (held, chosen, hidesRest) = (flagged, nil, true) } }
            .onChange(of: Turn(lift: lift?.id, screen: screen)) { turnedAt = .now }
            .sensoryFeedback(.impact(weight: .light), trigger: nudges) { _, _ in !reducesMotion }
            .sensoryFeedback(.impact(weight: .medium), trigger: doneCount) { $1 > $0 } // a set done: felt, also when you look at the bar
            // Outside the dark: a sheet takes over the look of where it is opened
            .modifier(LiftSheets(lift: lift, session: session.id, set: chosen, extra: $extra, isRemoving: $isRemoving))
            .sheet(isPresented: $isAdding) {
                ExerciseChoice { exercise in
                    if let id = model.addLift(exercise) { (held, chosen, hidesRest) = (id, nil, true) }
                }
            }
    }

    @ViewBuilder private var content: some View {
        if let lift, let exercise = lift.draft.exercise {
            switch screen {
            case .rest:
                if let timer = clock.timer, let next = lift.draft.next { rest(lift, exercise, timer, next) }
            case .set:
                if let set = set(of: lift.draft) { oneSet(lift, exercise, set) }
            case .finished:
                finished(lift, exercise)
            case .noLift:
                noLift
            }
        } else {
            noLift
        }
    }

    /// Every tap on the main button goes through here: a double tap must not do the step after the one you meant.
    private func press(_ action: () -> Void) {
        if Date.now.timeIntervalSince(turnedAt) > 0.8 { action() }
    }

    private var problem: String? {
        if let problem = model.problem, model.draft == nil { return problem }
        guard let lift, case .set(let id, _) = screen else { return lift?.draft.sets.contains(where: \.isDone) == true ? lift?.draft.problem : nil }
        if asked == id, let missing = lift.draft.missing(id) { return missing }
        return lift.draft.sets.contains(where: \.isDone) ? lift.draft.problem : nil
    }

    private func mainButton<Under: View>(_ title: String, style: MainButton<Under>.Style = .red, action: @escaping () -> Void, @ViewBuilder under: () -> Under) -> some View {
        MainButton(title: title, style: style, problem: problem, action: { press(action) }, under: under)
    }

    private func marks(current set: UUID?) -> some View {
        let done = log.results(in: session.id).map(\.title)
        let planned = wods.compactMap { step in if case .wod(let id) = step.item { log.wod(id)?.name } else { nil } }
        return SessionMarks(marks: sheet.marks(results: done, wods: planned), lift: lift?.id, set: set) { id, set in
            isTyping = false
            (held, chosen, hidesRest) = (id, set, true)
        }
    }

    /// Only changes what is on screen. A rest that runs goes on in the bar over the button.
    private func open(_ step: SessionStep, from lift: UUID) {
        switch step {
        case .set(let set, _): (held, chosen, hidesRest) = (lift, set, true)
        case .lift(let id, _): (held, chosen, hidesRest) = (id, nil, true)
        }
    }

    // MARK: One set

    private func oneSet(_ lift: SessionSheet.Lift, _ exercise: Exercise, _ set: DraftSet) -> some View {
        let draft = lift.draft, number = (draft.sets.firstIndex { $0.id == set.id } ?? 0) + 1
        return GeometryReader { space in
            // A short screen (iPhone SE) or large text: what you need for every set must fit without scrolling.
            // The plates to tap are behind the line under the bar then.
            let isShort = space.size.height < 560
            ScrollView {
                VStack(spacing: isShort ? 8 : 12) {
                    marks(current: set.id)
                    heading(lift, exercise, set.isWarmup ? String(localized: "Set \(number) of \(draft.sets.count), warm-up. \(lastTime(draft))")
                                : String(localized: "Set \(number) of \(draft.sets.count). \(lastTime(draft))"), size: isShort ? nameSize * 0.75 : nameSize)
                    Spacer(minLength: 0)
                    weight(lift, exercise, set, size: isShort ? (textSize.isAccessibilitySize ? 74 : 88) : space.size.height < 600 ? 104 : 128, width: space.size.width - 40)
                    if !isTyping {
                        load(lift, exercise, set, isShort: isShort)
                        Spacer(minLength: 0)
                        repsAndMarks(lift, exercise, set)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 8)
                .frame(minHeight: space.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .safeAreaInset(edge: .bottom) {
            if !isTyping {
                mainButton(set.isDone ? String(localized: "Set \(number) not done") : String(localized: "Set \(number) done"), style: set.isDone ? .quiet : .red) {
                    toggle(set, number: number, of: lift)
                } under: {
                    StepRow(back: sheet.back(from: set.id, of: lift.id), forward: sheet.forward(from: set.id, of: lift.id), onOpen: { open($0, from: lift.id) }) {
                        if draft.next == nil { Button("Leave it as it is") { chosen = nil } } // every set is done, and you opened one again
                    }
                }
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { isTyping = false }
            }
        }
    }

    private func toggle(_ set: DraftSet, number: Int, of lift: SessionSheet.Lift) {
        if !set.isDone, lift.draft.missing(set.id) != nil {
            asked = set.id
            return
        }
        (held, ticked) = (lift.id, set.id)
        model.toggleDone(set, number: number, of: lift.id)
        (chosen, hidesRest) = (nil, false)
    }

    /// The name, which shows how it is done, and the same "…" as in the list.
    private func heading(_ lift: SessionSheet.Lift, _ exercise: Exercise, _ line: String, size: Double, lines: Int = 1) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Button {
                isTyping = false
                extra = .details
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(exercise.shownName).font(.system(size: size, weight: .semibold).width(.condensed)).lineLimit(1).minimumScaleFactor(0.5)
                        Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Color.quietOnDark)
                    }
                    // One line on a set: a second one pushes the row above the main button under it
                    Text(line).font(.subheadline).foregroundStyle(Color.quietOnDark).lineLimit(lines).minimumScaleFactor(0.7)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(exercise.shownName)
            .accessibilityValue(line)
            .accessibilityHint("Shows how it's done")
            .accessibilityAddTraits(.isHeader)
            LiftMenu(lift: lift, extra: $extra, isRemoving: $isRemoving)
        }
    }

    private func lastTime(_ draft: LiftDraft) -> String {
        guard let last = log.source(of: draft, before: session) else { return String(localized: "Nothing logged before this") }
        return "\(dayText(last.performedOn)): \(last.summary)"
    }

    private func nudge(_ lift: UUID, _ set: DraftSet, by kilos: Double) {
        model.edit(lift) { $0.nudge(set.id, by: kilos, bar: bar) }
        nudges += 1
    }

    private func weight(_ lift: SessionSheet.Lift, _ exercise: Exercise, _ set: DraftSet, size: Double, width: Double) -> some View {
        let step = exercise.step ?? 2.5, text = set.weight.isEmpty ? "0" : Binding.constant(set.weight).number.wrappedValue
        let fitting = Self.size(of: text, upTo: size, width: width - 2 * (Self.round + 8))
        let id = lift.id
        return VStack(spacing: 0) {
            HStack(spacing: 8) {
                round("minus", String(localized: "\(shown(step)) kg less")) { nudge(id, set, by: -step) }
                TextField("0", text: Binding { model.sheet?.lift(id)?.draft.sets.first { $0.id == set.id }?.weight ?? "" } set: { text in model.edit(id) { $0.type(text, in: .weight, of: set.id) } }.number)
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
                                .foregroundStyle(set.weight.isEmpty ? Color.quietOnDark : .white)
                                .contentTransition(reducesMotion ? .identity : .numericText(value: parseNumber(set.weight) ?? 0))
                                .animation(reducesMotion ? nil : .snappy(duration: 0.25), value: set.weight)
                                .allowsHitTesting(false).accessibilityHidden(true)
                        }
                    }
                    .frame(maxWidth: .infinity)
                round("plus", String(localized: "\(shown(step)) kg more")) { nudge(id, set, by: step) }
            }
            HStack(spacing: 10) { // always here, so nothing under it moves
                Text("kg").foregroundStyle(Color.quietOnDark)
                if let step = lift.draft.stepToShow, lift.draft.hasStep(set) { StepNote(step: step) { model.edit(id) { $0.useLastTime() } } }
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

    @ViewBuilder private func load(_ lift: SessionSheet.Lift, _ exercise: Exercise, _ set: DraftSet, isShort: Bool) -> some View {
        if exercise.isBarbell {
            let weight = parseNumber(set.weight), plates = weight.flatMap { PlateLoad(total: $0, bar: bar) }
            VStack(spacing: 10) {
                BarView(plates: plates?.plates ?? []) { nudge(lift.id, set, by: -2 * $0) }.opacity(plates == nil ? 0.45 : 1)
                if !isShort || !textSize.isAccessibilitySize { // or the row under it doesn't fit
                    Button { (chosen, extra) = (set.id, .plates) } label: {
                        Text(plateLine(weight, bar: bar)).font(.subheadline).foregroundStyle(Color.quietOnDark).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Shows the bar, to change the weight by plates")
                }
                if !isShort { PlatePills { nudge(lift.id, set, by: 2 * $0) } }
            }
        } else {
            if !isShort { MoveView(exercise: exercise, height: 170).id(exercise.id) }
            if let caption = ["dumbbell": String(localized: "Weight per hand"), "kettlebell": String(localized: "Weight per bell"),
                              "bodyweight": String(localized: "Add kg only if you load it")][exercise.equipment] {
                Text(caption).font(.subheadline).foregroundStyle(Color.quietOnDark)
            }
        }
    }

    /// One row under the weight. Its text stops growing at some point: a second row would be under the main button on a small screen.
    private func repsAndMarks(_ lift: SessionSheet.Lift, _ exercise: Exercise, _ set: DraftSet) -> some View {
        let id = lift.id
        return HStack(spacing: 8) {
            RepsStepper(text: set.reps.isEmpty ? exercise.countName.capitalized : "\(set.reps) \(exercise.timed ? "s" : set.reps == "1" ? String(localized: "rep") : String(localized: "reps"))",
                        less: exercise.timed ? String(localized: "\(LiftDraft.secondsStep) seconds less") : String(localized: "One rep less"),
                        more: exercise.timed ? String(localized: "\(LiftDraft.secondsStep) seconds more") : String(localized: "One rep more")) { steps in
                model.edit(id) { $0.nudgeReps(set.id, by: steps) }
            }
            mark(String(localized: "Warm-up"), isOn: set.isWarmup) { model.edit(id) { $0.toggleWarmup(set.id) } }
            if exercise.unilateral {
                mark(set.side == .left ? String(localized: "Left") : set.side == .right ? String(localized: "Right") : String(localized: "Both"), isOn: set.side != nil) { model.edit(id) { $0.nextSide(set.id) } }
                    .accessibilityLabel(set.side == .left ? "Left side" : set.side == .right ? "Right side" : "Both sides")
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private func mark(_ text: String, isOn: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(text).font(.subheadline.weight(.medium)).foregroundStyle(isOn ? Color.rubber : .white).padding(.horizontal, 14).lineLimit(1).minimumScaleFactor(0.8).frame(minHeight: 58)
                .background(isOn ? Color.white : .white.opacity(0.08), in: .capsule)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    // MARK: The rest

    /// The rest fills the screen and drains away. Over it three white lights when the set was a record; under it how hard it was, and what comes next.
    private func rest(_ lift: SessionSheet.Lift, _ exercise: Exercise, _ timer: RestTimer, _ next: (number: Int, set: DraftSet)) -> some View {
        let last = lift.draft.sets.first { $0.id == ticked && $0.isDone } ?? lift.draft.sets.last(where: \.isDone)
        return GeometryReader { space in
            let isShort = space.size.height < 560
            ScrollView {
                VStack(spacing: isShort ? 10 : 16) {
                    marks(current: next.set.id)
                    if let record = lift.record, record == last?.id { GoodLift(size: isShort ? 22 : 38) }
                    Spacer(minLength: 0)
                    VStack(spacing: isShort ? 0 : 4) {
                        if timer.isPaused { Text("Paused").font(.headline).foregroundStyle(.white.opacity(0.8)) }
                        RestTime(timer: timer)
                            .font(.system(size: isShort ? 84 : space.size.height < 640 ? 124 : 148, weight: .semibold).width(.condensed))
                            .minimumScaleFactor(0.5).lineLimit(1).multilineTextAlignment(.center)
                        Text("of \(clockText(timer.total))").foregroundStyle(.white.opacity(0.8))
                    }
                    Spacer(minLength: 0)
                    if let last { effort(lift.id, last) }
                    HStack(spacing: 10) {
                        control("−15 s", String(localized: "15 seconds less")) { clock.add(-15) }
                        control("+15 s", String(localized: "15 seconds more")) { clock.add(15) }.accessibilityIdentifier("rest-more")
                        control(timer.isPaused ? String(localized: "Resume") : String(localized: "Pause"), timer.isPaused ? String(localized: "Resume") : String(localized: "Pause")) { clock.togglePause() }
                    }
                    nextSet(lift, exercise, next, after: last)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 8)
                .frame(minHeight: space.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .safeAreaInset(edge: .bottom) {
            // In the place of "Set done", so it has the same guard: a double tap there must not skip the rest
            mainButton(String(localized: "Skip the rest"), style: .white) { clock.stop() } under: {
                // To the set just done, to put it right. What comes next is the line over the buttons
                StepRow(back: sheet.back(from: next.set.id, of: lift.id), onOpen: { open($0, from: lift.id) }) { EmptyView() }
            }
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

    private func effort(_ lift: UUID, _ set: DraftSet) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("How hard was it? RPE").font(.subheadline)
            HStack(spacing: 6) {
                ForEach([7, 7.5, 8, 8.5, 9, 9.5, 10], id: \.self) { rpe in
                    let isOn = parseNumber(set.rpe) == rpe
                    Button { model.edit(lift) { $0.rate(set.id, rpe: rpe) } } label: {
                        Text(shown(rpe)).font(.subheadline.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                            .foregroundStyle(isOn ? Color.rubber : .white)
                            .frame(maxWidth: .infinity).frame(height: 44)
                            .background(isOn ? Color.white : .white.opacity(0.1), in: .capsule)
                    }
                    .accessibilityLabel("RPE \(shown(rpe))")
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }
            .buttonStyle(.plain)
        }
    }

    /// "Next: set 2 of 3", and what goes on the bar when that changes. A tap opens it, so you can change it now.
    private func nextSet(_ lift: SessionSheet.Lift, _ exercise: Exercise, _ next: (number: Int, set: DraftSet), after last: DraftSet?) -> some View {
        let weight = parseNumber(next.set.weight) ?? 0, before = last.flatMap { parseNumber($0.weight) }
        return Button { hidesRest = true } label: {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Next: set \(next.number) of \(lift.draft.sets.count)").foregroundStyle(.white.opacity(0.8))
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

    // MARK: After the last set

    /// Every set is done: what you did, and what comes next with its own drawing.
    private func finished(_ lift: SessionSheet.Lift, _ exercise: Exercise) -> some View {
        let after = sheet.next(after: lift.id, wods: wodIds)
        return GeometryReader { space in
            let isShort = space.size.height < 560, isRecord = lift.record != nil
            ScrollView {
                let gap = isShort ? 8.0 : 12
                // What is free under the sets: the next drawing is that high at most, so it is seen whole
                let room = space.size.height - above - noted - 3 * gap - 20
                VStack(alignment: .leading, spacing: gap) {
                  VStack(alignment: .leading, spacing: gap) {
                    marks(current: nil)
                    heading(lift, exercise, String(localized: "All sets done. Tap a set to change it"), size: nameSize * 0.75, lines: 2) // two at large text
                    LazyVGrid(columns: SetCell.columns(lift.draft.sets.count), spacing: 6) {
                        ForEach(Array(lift.draft.sets.enumerated()), id: \.element.id) { index, set in
                            let weight = parseNumber(set.weight) ?? 0, reps = Int(parseNumber(set.reps) ?? 0)
                            Button { chosen = set.id } label: { SetCell(weight: weight, reps: exercise.times(reps), isWarmup: set.isWarmup) }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Change set \(index + 1), \(exercise.text(weight, reps))")
                        }
                    }
                    // In one row on a short screen: what comes next needs the height
                    if isRecord { GoodLift(size: isShort ? 22 : 30, isRow: isShort).frame(maxWidth: .infinity).padding(.top, isShort ? 2 : 10) }
                  }
                  .onGeometryChange(for: Double.self) { $0.size.height } action: { above = $0 }
                    Spacer(minLength: 0)
                    next(after, height: min(room, space.size.height * 0.4), width: space.size.width - 40, nameSize: isShort ? nameSize * 0.8 : nameSize * 1.25)
                    unsent // not on the screen of a set: there it has no room
                        .onGeometryChange(for: Double.self) { $0.size.height } action: { noted = $0 }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 8)
                .frame(minHeight: space.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .safeAreaInset(edge: .bottom) { goOn(after, from: lift.id) }
    }

    /// The note comes a moment after the last set: its line is there before it, so nothing moves.
    private var unsent: some View {
        HStack(spacing: 12) { // as the note is laid out
            ProgressView()
            Text("\(counted(2, .lift)) not sent yet. Klift keeps trying.")
        }
        .hidden()
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .topLeading) { VStack(alignment: .leading) { UnsentNote(session: session.id) } }
        .font(.footnote)
    }

    private var wodIds: [Int] { wods.compactMap { if case .wod(let id) = $0.item { id } else { nil } } }

    /// The next exercise or WOD. Its drawing stands beside the words, and is left out before it would be cut.
    @ViewBuilder private func next(_ after: NextUp, height: CGFloat, width: CGFloat, nameSize: CGFloat) -> some View {
        switch after {
        case .lift(let id):
            if let lift = sheet.lift(id), let exercise = lift.draft.exercise {
                // Left out when it would be cut: too little room for it or for the words beside it, or large text
                let isDrawn = !textSize.isAccessibilitySize && !exercise.custom && height >= max(90, worded)
                let drawing = width * 0.4, lines = details(lift, exercise)
                HStack(alignment: .bottom, spacing: 12) {
                    nextName(exercise.shownName, lines, size: nameSize, lines: isDrawn ? 4 : 2)
                    // Its own drawing, moving: a new one for each exercise
                    if isDrawn { MoveView(exercise: exercise, height: height).id(exercise.id).frame(width: drawing) }
                }
                // Measured apart, as they are beside a drawing: or leaving it out would make room for it again
                .background(alignment: .topLeading) {
                    nextName(exercise.shownName, lines, size: nameSize, lines: 4).frame(width: max(0, width - drawing - 12)).fixedSize(horizontal: false, vertical: true)
                        .onGeometryChange(for: Double.self) { $0.size.height } action: { worded = $0 }
                        .hidden()
                }
            }
        case .wod(let id):
            if let wod = log.wod(id) { nextName(wod.name, [Detail(text: firstLines(wod.description))], size: nameSize) }
        case .finish:
            Text("Every set is done.").foregroundStyle(Color.quietOnDark)
        }
    }

    /// A line about what comes next. Last time is quiet.
    private struct Detail { let text: String; var isQuiet = false }

    private func nextName(_ name: String, _ details: [Detail], size: CGFloat, lines: Int = 2) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(String(localized: "oneSet.next", defaultValue: "Next")).foregroundStyle(Color.quietOnDark)
            Text(name).font(.system(size: size, weight: .semibold).width(.condensed)).lineLimit(2).minimumScaleFactor(0.4)
            ForEach(details, id: \.text) { Text($0.text).foregroundStyle($0.isQuiet ? Color.quietOnDark : .white).lineLimit(lines).fixedSize(horizontal: false, vertical: true) } // never cut to make room
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    /// "3 sets of 8" and "Last time Mon 21 Dec: 8, 8, 7"
    private func details(_ lift: SessionSheet.Lift, _ exercise: Exercise) -> [Detail] {
        let work = lift.draft.numbers.filter { !$0.isWarmup }, last = log.source(of: lift.draft, before: session)
        let top = work.max { ($0.weight, $0.reps) < ($1.weight, $1.reps) }
        return [top.map { Detail(text: String(localized: "\(counted(work.count, .set)) of \($0.weight > 0 ? exercise.text($0.weight, $0.reps) : exercise.times($0.reps))")) },
                last.map { Detail(text: String(localized: "Last time \(dayText($0.performedOn)): \($0.summary)"), isQuiet: true) }].compactMap(\.self)
    }

    /// The button that goes on. It only changes what is on screen: the lift is on its way already.
    private func goOn(_ after: NextUp, from lift: UUID?) -> some View {
        let title = switch after {
        case .lift(let id): String(localized: "Next: \(sheet.lift(id)?.draft.exercise?.shownName ?? "")")
        case .wod: String(localized: "Log WOD")
        case .finish: String(localized: "Finish session")
        }
        return mainButton(title) {
            switch after {
            case .lift(let id): (held, chosen, hidesRest) = (id, nil, true) // a rest that still runs is the bar over the button
            case .wod(let id): if let wod = log.wod(id) { model.wodDraft = WodDraft(session: session, today: calendarDay(.now), wod: wod) }
            case .finish: onFinish(.now)
            }
        } under: {
            if let lift {
                // The sets of this lift are on the screen: back is the lift before
                StepRow(back: sheet.back(from: nil, of: lift), onOpen: { open($0, from: lift) }) {
                    Button("One more set") { model.addSet(to: lift) }
                } trailing: {
                    Menu("Add") { adding }
                }
            } else {
                adding
            }
        }
    }

    @ViewBuilder private var adding: some View {
        Button("Add lift") { isAdding = true }
        addingWod
    }

    private var addingWod: some View { Button("Add WOD") { model.wodDraft = WodDraft(session: session, today: calendarDay(.now)) }.disabled(model.isBusy) }

    // MARK: No lift

    /// Nothing to lift here: a WOD of the plan, or a session that has nothing yet.
    private var noLift: some View {
        let results = log.results(in: session.id), after = sheet.next(after: nil, wods: wodIds), isEmpty = results.isEmpty && after == .finish
        return ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                marks(current: nil)
                ForEach(results) { result in
                    Button { model.wodDraft = WodDraft(editing: result) } label: { ResultRow(result: result) }
                        .buttonStyle(.plain)
                        .accessibilityHint("Opens the result to change it")
                }
                if isEmpty { Text("Nothing in this session yet.").foregroundStyle(Color.quietOnDark) } else { next(after, height: 0, width: 0, nameSize: nameSize * 1.25) }
                UnsentNote(session: session.id).font(.footnote) // last: nothing moves when it comes
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 8)
        }
        .safeAreaInset(edge: .bottom) {
            if isEmpty { mainButton(String(localized: "Add lift"), style: .quiet) { isAdding = true } under: { addingWod } } else { goOn(after, from: nil) }
        }
    }
}

/// The one button at the bottom, always at the same height: with a line under it, also when that is empty.
private struct MainButton<Under: View>: View {
    enum Style { case red, quiet, white }

    let title: String
    let style: Style
    let problem: String?
    let action: () -> Void
    @ViewBuilder let under: Under

    var body: some View {
        VStack(spacing: 8) {
            if let problem { Problem(problem).font(.callout) }
            if style != .white, RestClock.shared.timer?.isOver == false { RestBar().background(.white.opacity(0.12), in: .capsule) } // the full rest screen has its own
            Button(action: action) {
                Text(title).lineLimit(1).minimumScaleFactor(0.6).padding(.horizontal, 16)
                    .font(.title2.weight(.semibold)).foregroundStyle(style == .white ? Color.rubber : .white)
                    .frame(maxWidth: .infinity, minHeight: 76)
                    .background(style == .red ? AnyShapeStyle(Color.kliftRed) : style == .white ? AnyShapeStyle(.white) : AnyShapeStyle(.white.opacity(0.16)), in: .capsule)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier(style == .white ? "skip-rest" : title)
            HStack(spacing: 24) { under }
                .font(.subheadline.weight(.medium)).buttonStyle(.plain).lineLimit(1).minimumScaleFactor(0.7).dynamicTypeSize(...DynamicTypeSize.xxLarge)
                .frame(height: 32)
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 4)
        .background(style == .white ? Color.clear : Color.rubber) // under a rest the screen drains behind it
    }
}

/// The line under the main button: one step back at the left and one step on at the right, each with the name of where it leads.
private struct StepRow<Middle: View, Trailing: View>: View {
    let back: SessionStep?
    var forward: SessionStep?
    let onOpen: (SessionStep) -> Void
    @ViewBuilder let middle: Middle
    @ViewBuilder let trailing: Trailing

    var body: some View {
        HStack(spacing: 12) {
            Group { if let back { step(back, isBack: true) } else { Color.clear } }.frame(maxWidth: .infinity, alignment: .leading)
            middle.layoutPriority(1)
            Group { if let forward { step(forward, isBack: false) } else { trailing } }.frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    private func step(_ step: SessionStep, isBack: Bool) -> some View {
        let name = switch step {
        case .set(_, let number): String(localized: "Set \(number)")
        case .lift(_, let name): name
        }
        return Button { onOpen(step) } label: {
            HStack(spacing: 5) {
                if isBack { Image(systemName: "chevron.left").imageScale(.small) }
                Text(name)
                if !isBack { Image(systemName: "chevron.right").imageScale(.small) }
            }
            .frame(minWidth: 44, minHeight: 32, alignment: isBack ? .leading : .trailing)
            .contentShape(.rect)
        }
        .accessibilityLabel(isBack ? "Back to \(name)" : "On to \(name)")
    }
}

extension StepRow where Trailing == EmptyView {
    init(back: SessionStep?, forward: SessionStep? = nil, onOpen: @escaping (SessionStep) -> Void, @ViewBuilder middle: () -> Middle) {
        self.init(back: back, forward: forward, onOpen: onOpen, middle: middle, trailing: { EmptyView() })
    }
}

/// The whole session at the top: a line for each set, white when it is done, red for the one in hand. A tap opens that lift, or that set of the lift on screen.
private struct SessionMarks: View {
    let marks: [SessionMark]
    let lift: UUID?
    let set: UUID?
    let onOpen: (UUID, UUID?) -> Void
    @Environment(AppModel.self) private var model

    var body: some View {
        let gap = marks.count > 4 ? 8.0 : 14
        GeometryReader { space in
            let all = space.size.width - gap * Double(max(0, marks.count - 1)), even = all / Double(max(1, marks.count))
            let sets = model.sheet?.lifts.first { $0.id == lift }?.draft.sets ?? []
            let isHere = marks.contains { $0.lift == lift && lift != nil }
            // The sets of this lift are buttons: they get room to be hit
            let mine = marks.count < 2 ? all : min(all * 0.6, max(even, Double(sets.count) * 32))
            let other = !isHere ? even : marks.count < 2 ? 0 : (all - mine) / Double(marks.count - 1)
            HStack(spacing: gap) {
                ForEach(marks) { mark in
                    let isCurrent = mark.lift != nil && mark.lift == lift
                    let name = Text(mark.name).font(.footnote.weight(isCurrent ? .semibold : .regular)).foregroundStyle(isCurrent ? Color.white : Color.quietOnDark).lineLimit(1)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).allowsHitTesting(false)
                    if isCurrent, let lift {
                        HStack(spacing: 4) {
                            ForEach(Array(sets.enumerated()), id: \.element.id) { index, one in
                                Button { onOpen(lift, one.id) } label: { bar(one.isDone ? .white : one.id == set ? .kliftRed : .white.opacity(0.26)).contentShape(.rect) }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("Show set \(index + 1)")
                                    .accessibilityValue(one.isDone ? "done" : "not done")
                                    .accessibilityAddTraits(one.id == set ? .isSelected : [])
                            }
                        }
                        .background { if other >= 52 { name.accessibilityHidden(true) } } // alone, or with too many to read: the lift's name is the title under it
                        .frame(width: mine)
                    } else {
                        let lines = HStack(spacing: 4) { ForEach(Array(mark.sets.prefix(12).enumerated()), id: \.offset) { bar($0.element ? .white : .white.opacity(0.26)) } }
                            .background { if other >= 52 { name } }
                            .frame(width: other)
                        let label = String(localized: "\(mark.name), \(mark.sets.count(where: \.self)) of \(counted(mark.sets.count, .set)) done")
                        if let opens = mark.lift {
                            Button { onOpen(opens, nil) } label: { lines.contentShape(.rect) }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Show \(label)")
                        } else {
                            lines.accessibilityElement(children: .ignore).accessibilityLabel(label)
                        }
                    }
                }
            }
        }
        .frame(height: 44)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    private func bar(_ colour: Color) -> some View { Capsule().fill(colour).frame(height: 6).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom).padding(.bottom, 8) }
}

/// "Good lift. A new best": three white lights, as on a platform. Only for a real record (klift ADR 0067).
private struct GoodLift: View {
    @State private var isFelt = false
    let size: CGFloat
    /// The words beside the lights instead of under them.
    var isRow = false

    var body: some View {
        let layout = isRow ? AnyLayout(HStackLayout(spacing: 10)) : AnyLayout(VStackLayout(spacing: size * 0.35))
        layout {
            ThreeLights(size: size)
            Text("Good lift. A new best").font(.system(size: max(20, size * 0.8), weight: .semibold).width(.condensed))
        }
        .accessibilityElement(children: .combine)
        .sensoryFeedback(.success, trigger: isFelt)
        .task {
            try? await Task.sleep(for: .seconds(0.6))
            isFelt = true
        }
    }
}
