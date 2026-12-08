import SwiftUI

/// The main feed's deck, wired to the view model: swipes decide cards, and a batch or
/// similar-shots card opens its one-by-one review on top.
struct CardStackView: View {
    @Environment(FeedViewModel.self) private var vm
    @State private var request: SwipeDirection?
    /// The card being gone through one by one, and its outcome once finished.
    @State private var reviewing: ReviewSet?
    @State private var finishedReview: FinishedReview?
    @AppStorage(DefaultsKey.hasSeenSwipeHint) private var hasSeenSwipeHint = false
    @Environment(\.dealsInFirstDeck) private var dealsIn

    var body: some View {
        SwipeDeck(
            cards: vm.cards,
            index: vm.index,
            returning: vm.returningCard,
            label: vm.swipeLabel,
            onDecide: decide,
            request: $request,
            onOpenReview: openReview,
            showsHint: !hasSeenSwipeHint,
            playsSwipeDemo: !vm.hasFinishedPractice,
            dealsIn: dealsIn,
            canSwipe: canDecide,
            onRefused: refused,
            waitingText: vm.isFindingMore ? "Finding more…" : nil,
            onEdit: edit,
            canEdit: { vm.canCommitEdit($0, cardID: $1.id) },
            onEditRefused: { vm.refuseEdit($0, cardID: $1.id) },
            videoEditOptions: vm.videoEditOptions,
            photoEditOptions: vm.photoEditOptions,
            allowsShare: true,
            onFullScreenChange: vm.tipFullScreen,
            onTipFeatureUsed: vm.tipFeatureUsed,
            onTipViewerReady: vm.tipViewerReady,
            onTipCover: vm.tipCover
        )
        .background { ShareSheetPresenter(payload: vm.sharePayload, onFinish: vm.shareFinished, onCouldNotPresent: vm.shareCouldNotPresent) }
        #if DEBUG
        .overlay(alignment: .top) { CurrentCardMarker() }
        #endif
        // A new card on top may be the first of its kind, with a tip (JUN-168).
        .onChange(of: vm.currentCard?.id, initial: true) { vm.tipCardArrived() }
        .onChange(of: reviewing != nil) { _, isUp in vm.tipCover(.review, isUp: isUp) }
        .fullScreenCover(item: $reviewing, onDismiss: flyOutReviewedCard) { set in
            ItemReviewView(set: set, draft: vm.draft(for: set.id), draftEdits: vm.draftEdits(for: set.id)) { outcome, edits in
                finishedReview = FinishedReview(cardID: set.id, outcome: outcome, edits: edits)
                reviewing = nil
            }
        }
    }

    /// Going one by one is what the similar shots' and grouped sets' tips teach, so it retires them.
    /// Goes by the card the review was opened from, never whatever is on top by now.
    private func openReview(_ set: ReviewSet) {
        switch vm.cards.first(where: { $0.id == set.id }) {
        case .similar: vm.tipFeatureUsed(.similarShots)
        case .duplicates, .batch: vm.tipFeatureUsed(.groupedSet)
        default: break
        }
        reviewing = set
    }

    /// Once the review cover is gone, the card leaves like a normal swipe.
    private func flyOutReviewedCard() {
        guard let review = finishedReview else { return }
        request = review.outcome.values.contains(.delete) ? .left : .right
    }

    /// A finished one-by-one review is judged by its own outcome, which isn't a draft yet.
    private func canDecide(_ direction: SwipeDirection, card: FeedCard) -> Bool {
        if let review = finishedReview {
            return vm.canDecideIndividually(review.outcome, cardID: review.cardID)
        }
        return vm.canDecide(direction, cardID: card.id)
    }

    /// Out of swipes, a full pile or a locked bundle. A finished one-by-one review waits as a draft for the
    /// next swipe.
    private func refused(_ direction: SwipeDirection, card: FeedCard) {
        if let review = finishedReview {
            vm.saveDraft(review.outcome, edits: review.edits, for: review.cardID)
        }
        finishedReview = nil
        vm.refuse(direction, cardID: card.id)
    }

    /// Decisions always name their card, so one that moved meanwhile is never decided by mistake.
    private func decide(_ direction: SwipeDirection, card: FeedCard) {
        hasSeenSwipeHint = true
        if let review = finishedReview {
            finishedReview = nil
            vm.decideIndividually(review.outcome, edits: review.edits, cardID: review.cardID)
            return
        }
        if direction == .left, vm.bytesToClear(for: card) > 0 {
            Haptics.delete()
        }
        vm.decide(direction, cardID: card.id)
    }

    /// An edit saved full screen (a video's, or a Live Photo's flatten) keeps its card and queues the edit in the bin.
    private func edit(_ edit: PendingEdit, card: FeedCard) {
        hasSeenSwipeHint = true
        vm.decideEdit(edit, cardID: card.id)
    }
}

/// A one-by-one review's outcome, kept with the card it was for until the card flies out.
private struct FinishedReview {
    let cardID: FeedCard.ID
    let outcome: [LibraryItem.ID: Decision]
    /// Flattens made in the review, for items it keeps.
    let edits: [LibraryItem.ID: PendingEdit]
}

#if DEBUG
/// Names the top card for UI tests, which can't see a position now that the deck has no end.
/// Only with the mock library.
private struct CurrentCardMarker: View {
    @Environment(FeedViewModel.self) private var vm

    var body: some View {
        if LibraryServices.usesMock {
            Color.clear
                .frame(width: 1, height: 1)
                .accessibilityElement()
                .accessibilityLabel(vm.currentCard?.id ?? "none")
                .accessibilityIdentifier("feed.currentCard")
        }
    }
}

#Preview {
    CardStackView()
        .environment(FeedViewModel.mock())
        .paperBackground()
}
#endif
