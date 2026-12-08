import SwiftUI

/// The swipeable stack every feed is built on: the top card, the next two lying loose behind it,
/// the action buttons, full-screen previews, and image pre-caching.
///
/// It only shows cards and reports swipes. What a swipe means is up to the caller, so the
/// main feed and a card's one-by-one review get the same feel from the same code.
struct SwipeDeck: View {
    let cards: [FeedCard]
    let index: Int
    /// The card an undo just restored, and the side it comes back from.
    let returning: ReturningCard?
    /// Overlay text for each direction on a card.
    let label: (SwipeDirection, FeedCard) -> String
    /// Called inside the deck's animation once a swipe commits. The caller advances `index`.
    let onDecide: (SwipeDirection, FeedCard) -> Void
    /// Set to swipe the top card in code. The action buttons use it too.
    @Binding var request: SwipeDirection?
    /// A batch or similar-shots card asked to be gone through one by one.
    var onOpenReview: (ReviewSet) -> Void = { _ in }
    /// Shows the swipe caption and plays the swipe demo on the top card.
    var showsHint = false
    /// With `showsHint`, plays the demo too. Off once onboarding's practice deck has taught the swipe (JUN-164);
    /// the caption still shows.
    var playsSwipeDemo = true
    /// Deals the cards in from above when the deck first appears (straight after onboarding).
    var dealsIn = false
    /// False when the top card can't be swiped that way. Asked as a swipe commits. The card then
    /// flies out and rewinds into place, nothing is decided, and `onRefused` is called once it's back.
    /// Both get the card, so the answer is about the card being swiped, not whatever is on top by then.
    var canSwipe: (SwipeDirection, FeedCard) -> Bool = { _, _ in true }
    var onRefused: (SwipeDirection, FeedCard) -> Void = { _, _ in }
    /// Shown in place of the top card while the deck waits on more, e.g. "Finding more…".
    var waitingText: String?
    /// An edit saved full screen: a video's trim or compression, or a Live Photo's flatten. The card flies off
    /// right, as kept, and this is called in place of `onDecide`. Nil offers no editing.
    var onEdit: ((PendingEdit, FeedCard) -> Void)?
    /// False when the full-screen edit waiting for this card can't be committed as it flies off (JUN-167: its
    /// locked feature's free try ran out since Save). The card springs back like any refused swipe, and
    /// `onEditRefused` is called in place of `onRefused`.
    var canEdit: (PendingEdit, FeedCard) -> Bool = { _, _ in true }
    var onEditRefused: (PendingEdit, FeedCard) -> Void = { _, _ in }
    /// What the full-screen video offers for editing.
    var videoEditOptions = VideoEditOptions()
    /// What the full-screen photo offers a Live Photo (Flatten).
    var photoEditOptions = PhotoEditOptions()
    /// Single photo and video cards show a Share button (the main feed only, JUN-8).
    var allowsShare = false
    /// A full-screen viewer opened on an item, or closed (nil), for first-time tips (JUN-168).
    var onFullScreenChange: (LibraryItem?) -> Void = { _ in }
    /// A feature a first-time tip teaches was used in a full-screen viewer.
    var onTipFeatureUsed: (FeatureTip) -> Void = { _ in }
    /// A full-screen viewer worked out what it offers, for its first-time tip.
    var onTipViewerReady: (TipViewer, LibraryItem.ID) -> Void = { _, _ in }
    /// A viewer's own paywall, dialog or popup came up or went, which holds tips back.
    var onTipCover: (TipCover, Bool) -> Void = { _, _ in }

    /// How far the top card is toward committing, 0...1.
    @State private var progress = 0.0
    @State private var cardSize = CGSize.zero
    /// Cards already decided but still flying off. They stay in the stack until the animation
    /// ends, so the next card is live the moment the previous one is released.
    @State private var departing: [FeedCard] = []
    /// The video open in the full-screen player.
    @State private var previewingVideo: LibraryItem?
    /// The photo open full screen.
    @State private var previewingPhoto: LibraryItem?
    /// A swipe made in full screen, and the item it was made on. The top card flies off that way once
    /// the preview closes, if it still holds that item.
    @State private var previewDecision: (direction: SwipeDirection, itemID: LibraryItem.ID, edit: PendingEdit?)?
    /// An edit from full screen waiting for its card to fly off, by card. It's handed to `onEdit` instead of a keep.
    /// A refused swipe drops it, so it can't ride along on a later plain keep of the same card.
    @State private var queuedEdit: (edit: PendingEdit, cardID: FeedCard.ID)?
    /// What was pre-cached before this deck appeared, handed back when it goes (a nested deck).
    @State private var outerPreheat: [String: CGSize]?
    @State private var hasDealt = false
    @Environment(\.displayScale) private var displayScale

    private var currentCard: FeedCard? { cards.indices.contains(index) ? cards[index] : nil }
    private var nextCard: FeedCard? { cards.indices.contains(index + 1) ? cards[index + 1] : nil }
    /// The cards waiting behind the top one, nearest first. Only shown: the deck's order is the caller's.
    private var waiting: [FeedCard] { Array(cards.dropFirst(index + 1).prefix(DS.Stack.depth)) }
    private var isDealt: Bool { hasDealt || !dealsIn }

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                if currentCard == nil, let waitingText {
                    WaitingCard(text: waitingText)
                        .transition(.opacity)
                }
                // One ForEach keyed by card ID so a card keeps its identity as it moves
                // between "behind" and "on top" (promotion after a swipe, demotion on undo).
                ForEach(visibleCards) { card in
                    let isTop = card.id == currentCard?.id
                    let isDeparting = !isTop && departing.contains { $0.id == card.id }
                    let isFront = isTop || isDeparting
                    let depth = isFront ? 0 : (waiting.firstIndex { $0.id == card.id } ?? 0) + 1
                    SwipeableCard(
                        isEnabled: isTop,
                        entrance: entrance(for: card),
                        label: { label($0, card) },
                        request: isTop ? $request : .constant(nil),
                        progress: isTop ? $progress : .constant(0),
                        onRelease: { release($0, card: card) },
                        onSwipe: { finish($0, card: card) },
                        nudges: isTop && showsHint && playsSwipeDemo,
                        canCommit: { !isTop || canCommit($0, card: card) },
                        onRefused: { refused($0, card: card) }
                    ) {
                        CardContentView(
                            card: card,
                            onOpenReview: onOpenReview,
                            onPlayVideo: { previewingVideo = $0 },
                            onOpenPhoto: { previewingPhoto = $0 },
                            allowsShare: allowsShare
                        )
                    }
                    .modifier(StackedBehind(depth: depth, tilt: StackPose.tilt(for: card.id), progress: progress))
                    .modifier(DealIn(isDealt: isDealt, order: DS.Stack.depth - depth))
                    .allowsHitTesting(isTop)
                    // Only the top card is there to act on; the ones behind are scenery.
                    .accessibilityHidden(!isTop)
                    .zIndex(Double(isDeparting ? DS.Stack.depth + 2 : DS.Stack.depth + 1 - depth))
                    .transition(isFront ? .identity : .opacity.combined(with: .scale(scale: 0.92)))
                }
            }
            .onGeometryChange(for: CGSize.self, of: \.size) { cardSize = $0 }
            .padding(.horizontal, DS.Spacing.cardInset)
            // What the full-screen and bundle tips point at.
            .tipAnchor(.deck)
            .frame(maxHeight: .infinity)

            ActionBar { request = $0 }
                .disabled(currentCard == nil)
                .overlay(alignment: .top) {
                    // In the gap above the lowered Later button, without taking space, so
                    // nothing moves when it goes.
                    if showsHint {
                        SwipeHint()
                            .transition(.opacity)
                    }
                }
                .modifier(DealIn(isDealt: isDealt, order: DS.Stack.depth + 1))
        }
        .fullScreenCover(item: $previewingVideo, onDismiss: flyOutPreviewDecision) { item in
            VideoPreviewView(item: item, label: previewLabel, onDecide: { direction in
                previewDecision = (direction, item.id, nil)
                previewingVideo = nil
            }, onEdit: onEdit.map { _ in
                { edit in
                    // From the feed there's no saved edit, so saving always queues one.
                    if let edit { previewDecision = (.right, item.id, edit) }
                    previewingVideo = nil
                }
            }, options: videoEditOptions, onTipFeatureUsed: onTipFeatureUsed,
            onTipViewerReady: { onTipViewerReady($0, item.id) }, onTipCover: onTipCover)
        }
        .fullScreenCover(item: $previewingPhoto, onDismiss: flyOutPreviewDecision) { item in
            PhotoPreviewView(item: item, label: previewLabel, onDecide: { direction in
                previewDecision = (direction, item.id, nil)
                previewingPhoto = nil
            }, onEdit: onEdit.map { _ in
                { edit in
                    previewDecision = (.right, item.id, edit)
                    previewingPhoto = nil
                }
            }, options: photoEditOptions, onTipFeatureUsed: onTipFeatureUsed,
            onTipViewerReady: { onTipViewerReady($0, item.id) }, onTipCover: onTipCover)
        }
        .onChange(of: previewingVideo ?? previewingPhoto) { _, item in
            onFullScreenChange(item)
        }
        .onChange(of: returning) { _, returning in
            // Undo can bring back a card that is still flying; it's the top card again.
            guard let returning else { return }
            departing.removeAll { $0.id == returning.cardID }
        }
        .onAppear {
            outerPreheat = ThumbnailPipeline.shared.preheated
            if dealsIn { hasDealt = true }
        }
        .onDisappear {
            if let outerPreheat { ThumbnailPipeline.shared.preheat(outerPreheat) }
        }
        .task(id: preheatWindow) {
            ThumbnailPipeline.shared.preheat(preheatWindow)
        }
    }

    /// Library images for the cards on screen and the next few, at the sizes they'll be shown,
    /// so swiping never lands on a blank card. Everything outside the window is released.
    private var preheatWindow: [String: CGSize] {
        guard cardSize != .zero else { return [:] }
        let cardPixels = ThumbnailPipeline.pixelSize(for: cardSize, scale: displayScale)
        let tilePixels = ThumbnailPipeline.pixelSize(for: ScreenshotBatchCardView.tileSize, scale: displayScale)
        var window: [String: CGSize] = [:]
        for card in cards.dropFirst(index).prefix(6) {
            switch card {
            case .photo(let item), .video(let item):
                if let id = item.image.localIdentifier { window[id] = cardPixels }
            case .batch(let batch):
                for item in batch.items.prefix(ScreenshotBatchCardView.fannedCount) {
                    if let id = item.image.localIdentifier { window[id] = tilePixels }
                }
            case .similar, .duplicates:
                break
            }
        }
        return window
    }

    private var visibleCards: [FeedCard] {
        let stack = [currentCard].compactMap { $0 } + waiting
        return departing.filter { card in !stack.contains { $0.id == card.id } } + stack
    }

    private func previewLabel(_ direction: SwipeDirection) -> String {
        currentCard.map { label(direction, $0) } ?? ""
    }

    /// Once a preview closes on a decision, the card leaves like an action-button swipe.
    /// If the deck changed meanwhile and the previewed item isn't on top any more, nothing flies.
    private func flyOutPreviewDecision() {
        guard let decision = previewDecision else { return }
        previewDecision = nil
        guard let card = currentCard, card.items.contains(where: { $0.id == decision.itemID }) else { return }
        queuedEdit = decision.edit.map { ($0, card.id) }
        request = decision.direction
    }

    private func entrance(for card: FeedCard) -> SwipeDirection? {
        guard let returning, returning.cardID == card.id else { return nil }
        return returning.direction
    }

    /// Decides as soon as the card is released, unless it's the last one: that one finishes
    /// flying first so whatever comes after the deck doesn't cut it off.
    private func release(_ direction: SwipeDirection, card: FeedCard) {
        guard nextCard != nil else { return }
        departing.append(card)
        commit(direction, card: card)
    }

    private func finish(_ direction: SwipeDirection, card: FeedCard) {
        if let i = departing.firstIndex(where: { $0.id == card.id }) {
            departing.remove(at: i)
        } else {
            commit(direction, card: card)
        }
    }

    /// The full-screen edit waiting for `card`, if this swipe carries it.
    private func queued(_ direction: SwipeDirection, card: FeedCard) -> PendingEdit? {
        queuedEdit.flatMap { direction == .right && $0.cardID == card.id ? $0.edit : nil }
    }

    private func canCommit(_ direction: SwipeDirection, card: FeedCard) -> Bool {
        if let edit = queued(direction, card: card), !canEdit(edit, card) { return false }
        return canSwipe(direction, card)
    }

    /// A refused swipe drops the waiting edit. One refused for the edit itself says so through `onEditRefused`.
    private func refused(_ direction: SwipeDirection, card: FeedCard) {
        let edit = queued(direction, card: card)
        queuedEdit = nil
        if let edit, !canEdit(edit, card) {
            onEditRefused(edit, card)
        } else {
            onRefused(direction, card)
        }
    }

    private func commit(_ direction: SwipeDirection, card: FeedCard) {
        let edit = queued(direction, card: card)
        queuedEdit = nil
        withAnimation(DS.Motion.stackSettle) {
            progress = 0
            if let edit, let onEdit {
                onEdit(edit, card)
            } else {
                onDecide(direction, card)
            }
        }
    }
}

/// A quiet stand-in for the top card while more are on the way.
private struct WaitingCard: View {
    let text: String

    var body: some View {
        RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
            .fill(DS.Palette.muted)
            .overlay {
                VStack(spacing: DS.Spacing.s) {
                    ProgressView()
                        .tint(DS.Palette.secondary)
                    Text(text)
                        .font(.callout)
                        .foregroundStyle(DS.Palette.secondary)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(text)
            .accessibilityIdentifier("feed.findingMore")
    }
}

#if DEBUG
#Preview {
    @Previewable @State var index = 0
    @Previewable @State var request: SwipeDirection?
    let cards = PreviewSamples.session.cards

    SwipeDeck(
        cards: cards,
        index: index,
        returning: nil,
        label: { direction, _ in "\(direction)" },
        onDecide: { _, _ in index += 1 },
        request: $request
    )
    .environment(FeedViewModel.mock())
    .paperBackground()
}
#endif
