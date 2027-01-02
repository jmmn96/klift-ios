import AudioToolbox
import KliftKit
import SwiftUI

/// A stretching session, one hold at a time (klift ADR 0068). The time comes from the clock of the model, never from counting. In the background it pauses.
struct StretchPlayer: View {
    /// Where the clock is, without the seconds: a change of it is a new hold, or its end.
    private enum Moment: Equatable { case ready(Int), hold(Int), done }

    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scene
    @State private var isEnding = false
    /// Grows when a hold starts or ends: felt and heard.
    @State private var beats = 0

    var body: some View {
        NavigationStack {
            if let clock = model.stretchClock {
                TimelineView(.periodic(from: .now, by: 0.2)) { time in
                    let phase = clock.phase(at: time.date)
                    content(clock, phase, at: time.date)
                        .onChange(of: moment(phase), initial: true) { old, new in changed(clock.session, from: old, to: new) }
                }
                .toolbar {
                    if clock.phase(at: .now) != .done {
                        ToolbarItem(placement: .topBarLeading) { Button("End") { ask() } }
                    }
                }
                .background(Color.rubber.ignoresSafeArea())
                .navigationTitle(clock.session.name)
                .navigationBarTitleDisplayMode(.inline)
                .toolbarColorScheme(.dark, for: .navigationBar)
                .toolbarBackground(Color.rubber, for: .navigationBar) // solid: large text scrolls under it
                .toolbarBackgroundVisibility(.visible, for: .navigationBar)
                .onChange(of: !clock.isPaused && clock.phase(at: .now) != .done, initial: true) { _, isRunning in UIApplication.shared.isIdleTimerDisabled = isRunning }
                // Here and not on a button: an alert shows all its choices
                .alert("Stop here?", isPresented: $isEnding) {
                    if clock.held(at: .now) > 0 { Button("Save what you did") { Task { await model.finishStretching(feel: nil) } } }
                    Button("Throw away", role: .destructive) { model.stretchClock = nil }
                    Button("Go on", role: .cancel) { model.stretchClock?.resume(at: .now) }
                }
            }
        }
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .sensoryFeedback(.success, trigger: beats)
        .onChange(of: scene) { if scene == .background { model.stretchClock?.pause(at: .now) } }
        .onAppear { model.problem = nil }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }

    @ViewBuilder private func content(_ clock: StretchClock, _ phase: StretchClock.Phase, at now: Date) -> some View {
        // One view for "get ready" and the hold, so that nothing is made again between them
        if let at = place(phase) { StretchHold(clock: clock, index: at.index, left: at.left, isReady: at.isReady, part: clock.part(at: now)) }
        else { StretchDonePage(clock: clock) }
    }

    private func place(_ phase: StretchClock.Phase) -> (index: Int, left: Int, isReady: Bool)? {
        switch phase {
        case .ready(let i, let left): (i, left, true)
        case .hold(let i, let left): (i, left, false)
        case .done: nil
        }
    }

    private func ask() {
        model.stretchClock?.pause(at: .now)
        isEnding = true
    }

    private func moment(_ phase: StretchClock.Phase) -> Moment {
        switch phase {
        case .ready(let i, _): .ready(i)
        case .hold(let i, _): .hold(i)
        case .done: .done
        }
    }

    private func changed(_ session: StretchSession, from old: Moment, to new: Moment) {
        switch (old, new) {
        case (.ready(let i), .hold(let j)) where i == j: beat()
        case (.hold(let i), .ready(let j)) where j == i + 1: beat()
        case (.hold, .done): beat()
        default: break
        }
        if old != new { model.stretchClock?.keep(at: .now) } // also when iOS closes the app
        switch new {
        case .ready(let i):
            let hold = session.holds[i], stretch = Stretch.of(hold.stretch)
            AccessibilityNotification.Announcement([stretch.name, stretch.text(of: hold.side)].compactMap(\.self).joined(separator: ", ")).post()
        case .done: model.stretchClock?.pause(at: .now) // kept as done
        case .hold: break
        }
    }

    private func beat() {
        beats += 1
        AudioServicesPlaySystemSound(1007) // the sound of a notification, as at the end of a rest. The silent switch mutes it
    }
}

/// The picture, the side, the seconds and how. The buttons stay where they are all session.
private struct StretchHold: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var textSize
    let clock: StretchClock
    let index: Int
    let left: Int
    /// The time to get there.
    let isReady: Bool
    let part: Double

    var body: some View {
        let session = clock.session, hold = session.holds[index], stretch = Stretch.of(hold.stretch)
        let next = session.holds[index...].first { $0.stretch != hold.stretch }.map { Stretch.of($0.stretch).name }
        GeometryReader { space in
            ScrollView {
                VStack(spacing: 8) {
                    ProgressView(value: part).tint(.white).accessibilityLabel("Session")
                    Spacer(minLength: 0)
                    StretchPicture(stretch.id, side: hold.side, suit: model.me.colour.color, moves: true).frame(maxWidth: .infinity)
                        .frame(height: space.size.height * (textSize.isAccessibilitySize ? 0.28 : 0.42))
                    Text(stretch.name).font(.system(.largeTitle, weight: .semibold).width(.condensed)).multilineTextAlignment(.center)
                    // Always a line, so nothing under it moves
                    Text(stretch.text(of: hold.side) ?? " ").font(.title2.weight(.semibold))
                    VStack(spacing: 4) {
                        Text(clock.isPaused ? "Paused" : isReady ? "Get ready" : "Hold").font(.subheadline).foregroundStyle(Color.quietOnDark)
                        BigNumber(String(left), size: space.size.height < 520 ? 80 : 112).foregroundStyle(isReady ? Color.quietOnDark : .white).accessibilityLabel("\(left) seconds")
                    }
                    Text(stretch.how).font(.callout).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                    if let next { Text("Next: \(next)").font(.subheadline).multilineTextAlignment(.center).foregroundStyle(Color.quietOnDark) }
                    Spacer(minLength: 0)
                    if let problem = model.problem { Problem(problem) }
                }
                .padding(.horizontal, 20).padding(.vertical, 8)
                .frame(minHeight: space.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .safeAreaInset(edge: .bottom) { buttons }
    }

    private var buttons: some View {
        HStack(spacing: 10) {
            Button("Back") { model.stretchClock?.back(at: .now) }.buttonStyle(ChipButton())
            Button {
                if clock.isPaused { model.stretchClock?.resume(at: .now) } else { model.stretchClock?.pause(at: .now) }
            } label: {
                Text(clock.isPaused ? "Go on" : "Pause").font(.title3.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 44)
            }
            .filledAction().buttonBorderShape(.capsule)
            Button("Skip") { model.stretchClock?.skip(at: .now) }.buttonStyle(ChipButton())
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge) // one row, at every size
        .disabled(model.isBusy)
        .padding(.horizontal, 20).padding(.vertical, 10)
        .background(Color.rubber)
    }
}

/// How it felt: that decides the seconds of the next time.
private struct StretchDonePage: View {
    @Environment(AppModel.self) private var model
    @State private var feel: StretchFeel?
    let clock: StretchClock
    /// Everything was skipped: nothing to keep, and no answer that would make the next time longer.
    private var isEmpty: Bool { clock.held(at: .now) == 0 }

    var body: some View {
        if isEmpty { nothing } else { felt }
    }

    private var nothing: some View {
        VStack(spacing: 16) {
            Text("Nothing held").font(.system(.largeTitle, weight: .semibold).width(.condensed)).accessibilityAddTraits(.isHeader)
            Text("You skipped every stretch, so there is nothing to save.")
        }
        .multilineTextAlignment(.center)
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .safeAreaInset(edge: .bottom) {
            Button { model.stretchClock = nil } label: { Text("Close").font(.title3.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 44) }
                .filledAction().buttonBorderShape(.capsule)
                .padding(.horizontal, 20).padding(.vertical, 10)
        }
    }

    @ViewBuilder private var felt: some View {
        let session = clock.session, minutes = max(1, (clock.seconds(at: .now) + 59) / 60)
        ScrollView {
            VStack(spacing: 16) {
                Text("\(minutes) min of stretching").font(.system(.largeTitle, weight: .semibold).width(.condensed)).multilineTextAlignment(.center).accessibilityAddTraits(.isHeader)
                if session.goal != nil {
                    Text("How did it feel?").font(.title3)
                    ForEach(StretchFeel.allCases) { choice in
                        Button { feel = choice } label: {
                            HStack {
                                Text(choice.name)
                                if feel == choice { Image(systemName: "checkmark").accessibilityHidden(true) }
                            }
                        }
                        .buttonStyle(QuietButton(height: 60))
                        .overlay { if feel == choice { Capsule().strokeBorder(.white, lineWidth: 2) } }
                        .accessibilityAddTraits(feel == choice ? .isSelected : [])
                    }
                    if let text = nextTime { Text(text).font(.headline) }
                }
                Text("A stretch should pull, never hurt. Sharp pain: stop that one.").font(.subheadline).foregroundStyle(Color.quietOnDark).multilineTextAlignment(.center)
                if let problem = model.problem { Problem(problem) }
            }
            .padding(20)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom) { buttons }
    }

    private var nextTime: String? {
        guard let feel, let change = model.log?.holdChange(after: feel, in: clock.session, now: .now) else { return nil }
        if change == 0 { return String(localized: "Next time the same") }
        return change > 0 ? String(localized: "Next time \(change) s longer") : String(localized: "Next time \(-change) s shorter")
    }

    private var buttons: some View {
        VStack(spacing: 6) {
            Button { Task { await model.finishStretching(feel: feel) } } label: { Text("Save").font(.title3.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 44) }
                .mainAction().buttonBorderShape(.capsule)
                .disabled(clock.session.goal != nil && feel == nil)
            if clock.session.goal != nil {
                Button("Save without an answer") { Task { await model.finishStretching(feel: nil) } }.font(.subheadline.weight(.semibold)).frame(minHeight: 44)
            }
        }
        .buttonStyle(.plain)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1) // or the answers above don't fit
        .disabled(model.isBusy)
        .padding(.horizontal, 20).padding(.vertical, 10)
        .background(Color.rubber)
    }
}
