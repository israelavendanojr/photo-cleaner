import SwiftUI

/// The places a tip can point at, each published by its view with `.tipAnchor(_:)`.
enum TipAnchor: Hashable, Sendable {
    /// The top card's area in the feed's deck.
    case deck
    case binCounter
    case feedPills
    case topCategories
}

extension TipTarget {
    /// The anchor the tip measures from. Nil for tips drawn inside a full-screen viewer instead.
    var anchor: TipAnchor? {
        switch self {
        case .cardCenter, .cardBottom: .deck
        case .binCounter: .binCounter
        case .feedPills: .feedPills
        case .topCategories: .topCategories
        case .fullScreen: nil
        }
    }

    /// Where on the anchor the arrow points, and whether the bubble sits above that point.
    func point(in rect: CGRect) -> (point: CGPoint, isAbove: Bool) {
        switch self {
        case .cardCenter: (CGPoint(x: rect.midX, y: rect.midY), true)
        // A bundle's marks and "Tap to go one by one" sit in its lower part.
        case .cardBottom: (CGPoint(x: rect.midX, y: rect.maxY - rect.height * 0.22), true)
        case .binCounter, .feedPills, .topCategories, .fullScreen: (CGPoint(x: rect.midX, y: rect.maxY), false)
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
    /// Marks this view as what tips about `anchor` point at.
    func tipAnchor(_ anchor: TipAnchor) -> some View {
        anchorPreference(key: TipAnchorKey.self, value: .bounds) { [anchor: $0] }
    }

    /// Draws the view model's current tip over this view, pointing at its anchor inside it. The tip never takes
    /// touches; any tap or drag on this view dismisses it and still reaches what's underneath.
    func tipOverlay() -> some View {
        modifier(TipOverlayModifier())
    }
}

private struct TipOverlayModifier: ViewModifier {
    @Environment(FeedViewModel.self) private var vm

    func body(content: Content) -> some View {
        content
            .overlayPreferenceValue(TipAnchorKey.self) { anchors in
                TipLayer(anchors: anchors)
            }
            // Only while a tip is up, alongside everything else's own gestures rather than instead of them.
            .simultaneousGesture(
                DragGesture(minimumDistance: 0).onChanged { _ in vm.tipDismissed() },
                including: vm.tip == nil ? .subviews : .all
            )
    }
}

/// Lays the bubble beside its anchor, kept inside the screen's margins, once its moment has settled.
private struct TipLayer: View {
    let anchors: [TipAnchor: Anchor<CGRect>]
    @Environment(FeedViewModel.self) private var vm
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The tip on screen: the view model's, once `DS.Tip.appearDelay` has passed.
    @State private var shown: TipScheduler.Pick?
    @State private var bubbleHeight: CGFloat = 0

    var body: some View {
        GeometryReader { proxy in
            if let pick = shown, let anchor = pick.tip.target.anchor.flatMap({ anchors[$0] }) {
                let width = min(DS.Popup.maxWidth, proxy.size.width - DS.Spacing.l * 2)
                let (point, isAbove) = pick.tip.target.point(in: proxy[anchor])
                let left = min(max(point.x - width / 2, DS.Spacing.l), proxy.size.width - DS.Spacing.l - width)
                TipBubble(text: vm.tipText(pick), arrow: isAbove ? .bottom : .top, arrowX: point.x - left,
                          onDismiss: vm.tipDismissed)
                    .frame(width: width)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { bubbleHeight = $0 }
                    .offset(x: left, y: isAbove ? point.y - bubbleHeight : point.y)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.96)))
                    .id(pick.tip)
            }
        }
        .allowsHitTesting(false)
        .animation(DS.Motion.calm, value: shown)
        .task(id: vm.tip) {
            guard let pick = vm.tip else {
                shown = nil
                return
            }
            try? await Task.sleep(for: DS.Tip.appearDelay)
            guard !Task.isCancelled, vm.tip == pick else { return }
            shown = pick
        }
    }
}
