import SwiftUI

/// A first-time tip (JUN-168): a short note on an ink card with a small arrow at what it's about. Like `Toast`,
/// it announces itself to VoiceOver. It never takes touches: the caller dismisses it on any tap or drag, so
/// whatever's under it still gets the touch.
struct TipBubble: View {
    /// Which way the arrow points: `.top` when the bubble sits below its target, `.bottom` when above.
    enum Arrow { case top, bottom }

    let text: String
    let arrow: Arrow
    /// The arrow's distance from the bubble's leading edge. Nil centres it.
    var arrowX: CGFloat?
    /// VoiceOver's way to dismiss, since a tap goes to what's under the bubble.
    var onDismiss: () -> Void = {}

    var body: some View {
        VStack(spacing: 0) {
            if arrow == .top { pointer(up: true) }
            Text(text)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(DS.Palette.onInk)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, DS.Spacing.m)
                .padding(.vertical, DS.Spacing.s)
                .background {
                    RoundedRectangle(cornerRadius: DS.Radius.thumb, style: .continuous)
                        .fill(DS.Palette.ink)
                }
            if arrow == .bottom { pointer(up: false) }
        }
        .softShadow()
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Tip: \(text)")
        .accessibilityAction(named: "Dismiss", onDismiss)
        .accessibilityIdentifier("tip.bubble")
        .onAppear {
            AccessibilityNotification.Announcement("Tip: \(text)").post()
        }
    }

    private func pointer(up: Bool) -> some View {
        GeometryReader { proxy in
            TipPointer(up: up)
                .fill(DS.Palette.ink)
                .frame(width: DS.Tip.pointerWidth, height: DS.Tip.pointerHeight)
                .offset(x: min(max((arrowX ?? proxy.size.width / 2) - DS.Tip.pointerWidth / 2, DS.Radius.thumb),
                               max(proxy.size.width - DS.Radius.thumb - DS.Tip.pointerWidth, DS.Radius.thumb)))
        }
        .frame(height: DS.Tip.pointerHeight)
    }
}

/// The bubble's small triangle.
private struct TipPointer: Shape {
    let up: Bool

    func path(in rect: CGRect) -> Path {
        var path = Path()
        if up {
            path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.midX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        } else {
            path.move(to: CGPoint(x: rect.minX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        }
        path.closeSubpath()
        return path
    }
}

#Preview {
    VStack(spacing: DS.Spacing.xl) {
        TipBubble(text: "This is your bin. Tap to review what's waiting.", arrow: .top, arrowX: 260)
        TipBubble(text: "Tap the middle to open it full screen.", arrow: .bottom)
        TipBubble(text: "Best pick on top. Tap a corner mark to save any of the others.", arrow: .bottom)
            .dynamicTypeSize(.xxLarge)
    }
    .frame(width: DS.Popup.maxWidth)
    .padding()
    .paperBackground()
}
