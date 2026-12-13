import SwiftUI

/// The places a tip can point at, each published by its view with `.tipAnchor(_:)`.
enum TipAnchor: Hashable, Sendable {
    /// The top card's area in the feed's deck.
    case deck
    case binCounter
    case feedPills
    case topCategories
    /// Inside a full-screen viewer.
    case fullScreenControls
    case fullScreenMedia
    case fullScreenCompress
    case sortPill
    /// The top card's Share button.
    case shareButton
}

extension TipTarget {
    /// The anchor the tip measures from.
    var anchor: TipAnchor? {
        switch self {
        case .cardCenter, .cardBottom: .deck
        case .binCounter: .binCounter
        case .feedPills: .feedPills
        case .topCategories: .topCategories
        case .fullScreenControls: .fullScreenControls
        case .fullScreenMedia: .fullScreenMedia
        case .fullScreenCompress: .fullScreenCompress
        case .sortPill: .sortPill
        case .shareButton: .shareButton
        }
    }

    /// Where on the anchor the arrow points, and whether the bubble sits above that point.
    func point(in rect: CGRect) -> (point: CGPoint, isAbove: Bool) {
        switch self {
        case .cardCenter: (CGPoint(x: rect.midX, y: rect.midY), true)
        // A bundle's marks and "Tap to go one by one" sit in its lower part.
        case .cardBottom: (CGPoint(x: rect.midX, y: rect.maxY - rect.height * DS.Tip.cardBottomInset), true)
        case .fullScreenControls: (CGPoint(x: rect.midX, y: rect.minY), true)
        case .fullScreenMedia: (CGPoint(x: rect.midX, y: rect.midY), true)
        case .shareButton: (CGPoint(x: rect.midX, y: rect.minY), true)
        case .binCounter, .feedPills, .topCategories, .fullScreenCompress, .sortPill:
            (CGPoint(x: rect.midX, y: rect.maxY), false)
        }
    }
}

private struct TipAnchorKey: PreferenceKey {
    static let defaultValue: [TipAnchor: Anchor<CGRect>] = [:]

    static func reduce(value: inout [TipAnchor: Anchor<CGRect>], nextValue: () -> [TipAnchor: Anchor<CGRect>]) {
        value.merge(nextValue()) { _, new in new }
    }
}

extension View {
    /// Marks this view as what tips about `anchor` point at, while `isActive`.
    /// Adds to what's inside rather than replacing it, so a view can carry two anchors and a container's anchor
    /// keeps its children's (the deck's, and a card's Share button).
    func tipAnchor(_ anchor: TipAnchor, isActive: Bool = true) -> some View {
        transformAnchorPreference(key: TipAnchorKey.self, value: .bounds) { anchors, bounds in
            if isActive { anchors[anchor] = bounds }
        }
    }

    /// Drops the tip anchors inside this view while `isHidden`: the cards behind the top one also have Share
    /// buttons, and only the top card's may be pointed at.
    func tipAnchorsHidden(_ isHidden: Bool) -> some View {
        transformPreference(TipAnchorKey.self) { if isHidden { $0 = [:] } }
    }

    /// Draws the view model's current tip over this view, pointing at its anchor inside it. The tip never takes
    /// touches; any tap or drag on this view dismisses it and still reaches what's underneath.
    func tipOverlay() -> some View {
        modifier(TipOverlayModifier())
    }
}

private struct TipOverlayModifier: ViewModifier {
    /// Optional, so a view with tips still renders in an Xcode preview that has no view model.
    @Environment(FeedViewModel.self) private var vm: FeedViewModel?
    /// A touch has started while the tip was up. The bubble hides at once, but the view model only hears when
    /// the touch ends, so the gesture doesn't switch off under the very touch it's watching.
    @State private var isTouching = false

    func body(content: Content) -> some View {
        content
            .overlayPreferenceValue(TipAnchorKey.self) { anchors in
                TipLayer(anchors: anchors, isHidden: isTouching)
            }
            // Only while a tip is on screen, alongside everything else's own gestures rather than instead of them.
            .simultaneousGesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in isTouching = true }
                    .onEnded { _ in
                        isTouching = false
                        vm?.tipDismissed()
                    },
                including: vm?.isTipDisplayed == true ? .all : .subviews
            )
            // A tip cleared mid-touch (its feature used) switches the gesture off before it ends.
            .onChange(of: vm?.isTipDisplayed) { isTouching = false }
    }
}

/// What `TipLayer`'s timer waits on.
private struct TipReadiness: Equatable {
    let pick: TipScheduler.Pick?
    let isOnScreen: Bool
}

/// Lays the bubble beside its anchor, kept inside the screen's margins, once its moment has settled. Only then
/// is the tip seen (`tipDisplayed`); one with nothing to point at is never drawn, so never used up.
private struct TipLayer: View {
    let anchors: [TipAnchor: Anchor<CGRect>]
    let isHidden: Bool
    @Environment(FeedViewModel.self) private var vm: FeedViewModel?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The tip on screen: the view model's, once `DS.Tip.appearDelay` has passed.
    @State private var shown: TipScheduler.Pick?
    @State private var bubbleHeight: CGFloat = 0

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .topLeading) {
                Color.clear
                if let vm, let pick = shown, !isHidden, let (target, anchor) = placement(for: pick) {
                    let width = min(DS.Popup.maxWidth, proxy.size.width - DS.Spacing.l * 2)
                    let (point, isAbove) = target.point(in: proxy[anchor])
                    let left = min(max(point.x - width / 2, DS.Spacing.l), proxy.size.width - DS.Spacing.l - width)
                    TipBubble(text: vm.tipText(pick), arrow: isAbove ? .bottom : .top, arrowX: point.x - left,
                              onDismiss: vm.tipDismissed)
                        .frame(width: width)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { bubbleHeight = $0 }
                        .offset(x: left, y: isAbove ? point.y - bubbleHeight : point.y)
                        // Above its point, it can only be placed once it's been measured.
                        .opacity(isAbove && bubbleHeight == 0 ? 0 : 1)
                        .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: DS.Tip.entranceScale)))
                        .id(pick.tip)
                }
            }
            // Asked again whenever the tip, or whether what it points at is on screen, changes: rows that load
            // late, or a target scrolled into view.
            .task(id: TipReadiness(pick: vm?.tip, isOnScreen: isOnScreen(vm?.tip, in: proxy))) {
                guard let vm, let pick = vm.tip else {
                    shown = nil
                    return
                }
                guard shown != pick, isOnScreen(pick, in: proxy) else { return }
                try? await Task.sleep(for: DS.Tip.appearDelay)
                guard !Task.isCancelled, vm.tip == pick else { return }
                shown = pick
                vm.tipDisplayed(pick)
            }
        }
        .allowsHitTesting(false)
        .animation(DS.Motion.calm, value: shown)
        .animation(DS.Motion.calm, value: isHidden)
    }

    /// The point `pick` aims at is inside this layer, so the tip would be seen. A target scrolled below the fold,
    /// or not there at all, isn't: drawing the tip there would use it up unseen.
    private func isOnScreen(_ pick: TipScheduler.Pick?, in proxy: GeometryProxy) -> Bool {
        guard let pick, let (target, anchor) = placement(for: pick) else { return false }
        return proxy.frame(in: .local).contains(target.point(in: proxy[anchor]).point)
    }

    /// Where the tip goes. A viewer's controls tip points at the picture instead where there are no controls
    /// (a Live Photo whose flatten is off still holds to play).
    private func placement(for pick: TipScheduler.Pick) -> (target: TipTarget, anchor: Anchor<CGRect>)? {
        let target = pick.target ?? pick.tip.target
        if let anchor = target.anchor.flatMap({ anchors[$0] }) { return (target, anchor) }
        if target == .fullScreenControls, let media = anchors[.fullScreenMedia] { return (.fullScreenMedia, media) }
        return nil
    }
}
