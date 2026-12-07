import SwiftUI

/// The practice deck on its own (JUN-164): an instruction, four bundled photos that each go only the way
/// they ask, Undo, and the real action buttons, which give way to `finishedFooter` once it's done.
/// Onboarding's practice step wraps it, and JUN-168's "Replay tutorial" can show it alone.
///
/// It decides nothing. A swipe here only moves `PracticeDeck`, a plain value: nothing reaches the view
/// model's decisions, the pile, the free swipe count or the history. How far the user got goes out through
/// `onEvent`, for analytics that don't exist yet.
struct PracticeDeckView<Footer: View>: View {
    /// Practice was done before (coming back to the step), so it opens finished.
    private let startsFinished: Bool
    private let onEvent: (PracticeEvent) -> Void
    private let finishedFooter: Footer

    @State private var deck: PracticeDeck
    @State private var request: SwipeDirection?
    @State private var progress = 0.0
    /// Leaving has been reported and the user hasn't come back since, so a background then Back counts once.
    @State private var hasReportedLeaving = false
    @Environment(\.scenePhase) private var scenePhase

    init(
        photos: [ImageReference],
        startsFinished: Bool = false,
        onEvent: @escaping (PracticeEvent) -> Void = { _ in },
        @ViewBuilder finishedFooter: () -> Footer
    ) {
        self.startsFinished = startsFinished
        self.onEvent = onEvent
        self.finishedFooter = finishedFooter()
        _deck = State(initialValue: startsFinished ? .finished(photos: photos) : PracticeDeck(photos: photos))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            instruction
            undoButton
                .padding(.top, DS.Spacing.m)
            cards
                .padding(.top, DS.Spacing.m)
                .frame(maxHeight: .infinity)
                // Gives way first, so larger text wraps the instruction rather than clipping it.
                .layoutPriority(-1)
            ZStack {
                if deck.isFinished {
                    finishedFooter
                        .padding(.top, DS.Spacing.xl)
                        .transition(.opacity)
                } else {
                    ActionBar(onAction: buttonTapped)
                        .frame(maxWidth: .infinity)
                        .transition(.opacity)
                }
            }
            .animation(DS.Motion.calm, value: deck.isFinished)
        }
        .onAppear {
            if !startsFinished {
                onEvent(.started)
            }
        }
        .onDisappear(perform: noteLeft)
        .onChange(of: scenePhase) { _, phase in
            if phase == .background {
                noteLeft()
            }
            if phase == .active {
                hasReportedLeaving = false
            }
        }
    }

    // MARK: Pieces

    private var instruction: some View {
        Text(deck.instruction)
            .dsSerif(deck.isFinished ? 28 : 34, relativeTo: .title, weight: .medium)
            .foregroundStyle(DS.Palette.ink)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            // The page can't scroll (swiping up is one of the moves), so past this the deck would have no room.
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
            .contentTransition(.opacity)
            .animation(DS.Motion.calm, value: deck.step)
            .modifier(Nudge(count: deck.nudges))
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("onboarding.practice.instruction")
            .onChange(of: deck.step) {
                AccessibilityNotification.Announcement(deck.instruction).post()
            }
    }

    /// Undo where the feed has it, at the top left. It reads as live only when it's what's being asked for;
    /// before that a tap nudges, as a wrong swipe does.
    private var undoButton: some View {
        CircleIconButton(systemImage: "arrow.uturn.backward", accessibilityLabel: "Undo", action: undoTapped)
            .opacity(deck.canUndo ? 1 : 0.4)
            .disabled(deck.isFinished)
            .animation(DS.Motion.calm, value: deck.canUndo)
            .accessibilityIdentifier("onboarding.practice.undo")
    }

    /// The top card and the one behind it, as in the feed's loose stack.
    private var cards: some View {
        ZStack {
            ForEach(visible, id: \.self) { index in
                let isTop = index == deck.top
                SwipeableCard(
                    isEnabled: isTop && !deck.isFinished,
                    entrance: isTop ? deck.returning : nil,
                    label: Self.stamp,
                    request: isTop ? $request : .constant(nil),
                    progress: isTop ? $progress : .constant(0),
                    onRelease: released,
                    onSwipe: swiped,
                    allows: { deck.allows($0) },
                    onDisallowed: { _ in refuse() }
                ) {
                    PracticeCard(photo: deck.photos[index], isTop: isTop, hint: isTop ? deck.step?.voiceOverHint : nil)
                }
                .modifier(StackedBehind(depth: isTop ? 0 : 1, tilt: StackPose.tilt(for: "practice-\(index)"), progress: progress))
                .allowsHitTesting(isTop)
                .accessibilityHidden(!isTop)
                .zIndex(isTop ? 1 : 0)
            }
        }
    }

    /// The card on top and the one under it, while there are any.
    private var visible: [Int] {
        [deck.top, deck.top + 1].filter { deck.photos.indices.contains($0) }
    }

    // MARK: Moves

    /// The buttons count as the matching swipe. The card turns down a way it wasn't asked for.
    private func buttonTapped(_ direction: SwipeDirection) {
        request = direction
    }

    private func undoTapped() {
        guard deck.canUndo else {
            refuse()
            return
        }
        withAnimation(DS.Motion.calm) { _ = deck.undo() }
        onEvent(.stepDone(.undo))
        onEvent(.finished)
    }

    /// The same haptic as the feed's delete, as the card lets go.
    private func released(_ direction: SwipeDirection) {
        if direction == .left {
            Haptics.delete()
        }
    }

    /// The card has flown off, so the next one comes up.
    private func swiped(_ direction: SwipeDirection) {
        guard let step = deck.step else { return }
        withAnimation(DS.Motion.stackSettle) {
            progress = 0
            deck.swiped(direction)
        }
        onEvent(.stepDone(step))
    }

    /// A move that wasn't asked for: the instruction nudges, without an error or a haptic.
    private func refuse() {
        deck.refused()
        // VoiceOver hears the instruction again rather than a shake it can't see.
        AccessibilityNotification.Announcement(deck.instruction).post()
    }

    private func noteLeft() {
        guard !startsFinished, !hasReportedLeaving, let step = deck.step else { return }
        hasReportedLeaving = true
        onEvent(.left(step))
    }

    /// The real deck's stamps, without sizes: nothing here is anyone's photo.
    private static func stamp(_ direction: SwipeDirection) -> String {
        switch direction {
        case .left: "Delete"
        case .right: "Keep"
        case .up: "Later"
        }
    }
}

/// One practice photo, laid like a feed card but with nothing to tap: no full screen, no share, no caption.
private struct PracticeCard: View {
    let photo: ImageReference
    /// Only the top card is named, for UI tests; the one behind is scenery.
    let isTop: Bool
    /// What to do with it, for VoiceOver.
    let hint: String?

    var body: some View {
        ItemImage(photo)
            .clipShape(RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous))
            .cardShadow()
            .accessibilityElement()
            .accessibilityLabel("Practice photo")
            .accessibilityHint(hint ?? "")
            .accessibilityIdentifier(isTop ? "onboarding.practice.card" : "")
    }
}

/// A small sideways shake each time `count` goes up, for a move that wasn't asked for. A brief dim instead
/// with Reduce Motion.
private struct Nudge: ViewModifier {
    let count: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let stays = reduceMotion
        return content.keyframeAnimator(initialValue: 0.0, trigger: count) { view, phase in
            view
                .offset(x: stays ? 0 : phase * DS.Spacing.xs)
                .opacity(stays ? 1 - abs(phase) * 0.4 : 1)
        } keyframes: { _ in
            KeyframeTrack {
                LinearKeyframe(-1, duration: 0.07)
                LinearKeyframe(1, duration: 0.09)
                LinearKeyframe(-0.6, duration: 0.08)
                LinearKeyframe(0, duration: 0.08)
            }
        }
    }
}

#if DEBUG
#Preview {
    PracticeDeckView(photos: OnboardingPhotos.photos(style: .stock)) {
        Button("Continue") {}
            .buttonStyle(.pill(.ink))
    }
    .padding(.horizontal, DS.Spacing.xl)
    .paperBackground()
}

#Preview("Finished, large text") {
    PracticeDeckView(photos: OnboardingPhotos.photos(style: .stock), startsFinished: true) {
        Button("Continue") {}
            .buttonStyle(.pill(.ink))
    }
    .padding(.horizontal, DS.Spacing.xl)
    .paperBackground()
    .dynamicTypeSize(.xxLarge)
}
#endif
