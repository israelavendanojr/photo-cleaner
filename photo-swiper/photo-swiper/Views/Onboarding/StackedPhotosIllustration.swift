import SwiftUI

/// A small fanned stack of photos that demonstrates the app: every few seconds the front photo
/// leans toward Delete, flies off, and the stack moves up. Decorative only.
///
/// The loop pauses while the app is in the background and stops when the screen goes. With
/// Reduce Motion it's a still stack.
struct StackedPhotosIllustration: View {
    /// The photos it cycles through, from `OnboardingPhotos` (neighbours contrast, so each reads as new).
    var photos: [ImageReference] = OnboardingPhotos.photos(style: .stock)
    /// Drawn at the mockup's 250×240 and scaled to fit the rest of the screen above the fold.
    var scale: CGFloat = 0.82
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    // One cycle takes about pause + leanHold + restackDelay + settle, ≈ 2.9s.
    /// Rest between cycles.
    private static let pause = Duration.seconds(1.8)
    /// How long the front photo holds its lean toward Delete before it goes.
    private static let leanHold = Duration.seconds(0.6)
    /// From the fly-off starting to the stack moving up.
    private static let restackDelay = Duration.seconds(0.06)
    /// Lets the stack settle before the departed photo is let go.
    private static let settle = Duration.seconds(0.45)
    /// The fly-off. The feed's own curve for now; give the illustration its own here to tune it.
    private static let flyOff = DS.Motion.flyOut

    /// Front, middle, back, as cards dealt so far: card `n` shows `cycle[n % cycle.count]`, and its number
    /// keeps its identity unique as the same picture comes round again.
    @State private var stack = [0, 1, 2]
    @State private var nextPhoto = 3
    /// How far the front photo leans toward Delete, 0...1.
    @State private var lean = 0.0
    /// The photo flying off, still drawn until it's out of sight.
    @State private var departing: Int?

    private struct Slot {
        var x: CGFloat
        var y: CGFloat
        var width: CGFloat
        var height: CGFloat
        var rotation: Double
    }

    /// The mockup's fan: front at the left, back tilted at the right.
    private static let slots = [
        Slot(x: 0, y: 0, width: 130, height: 170, rotation: 0),
        Slot(x: 74, y: 24, width: 160, height: 210, rotation: 0),
        Slot(x: 100, y: 40, width: 150, height: 190, rotation: 8),
    ]
    private static let leaning = Slot(x: -28, y: 6, width: 130, height: 170, rotation: -7)
    private static let gone = Slot(x: -320, y: 40, width: 130, height: 170, rotation: -18)

    private var isRunning: Bool { !reduceMotion && scenePhase == .active }

    /// Each photo once, in order, so the three on show are always different. `OnboardingPhotos` never
    /// repeats one; this keeps it so for any set passed in.
    private var cycle: [ImageReference] {
        photos.reduce(into: []) { unique, photo in if !unique.contains(photo) { unique.append(photo) } }
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !isRunning)) { context in
            cards
                .modifier(Drift(time: isRunning ? context.date.timeIntervalSinceReferenceDate : 0))
        }
        .frame(width: 250, height: 240, alignment: .topLeading)
        .scaleEffect(scale, anchor: .topLeading)
        .frame(width: 250 * scale, height: 240 * scale, alignment: .topLeading)
        .accessibilityHidden(true)
        .task(id: isRunning) {
            guard isRunning else { return }
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: Self.pause)
                    try await cycle()
                } catch {
                    break
                }
            }
        }
    }

    private var cards: some View {
        ZStack(alignment: .topLeading) {
            ForEach(drawn, id: \.self) { card in
                let slot = slot(for: card)
                photo(card, isFront: card == departing || card == stack.first)
                    .frame(width: slot.width, height: slot.height)
                    .rotationEffect(.degrees(slot.rotation))
                    .offset(x: slot.x, y: slot.y)
                    .zIndex(zIndex(for: card))
                    .transition(.asymmetric(insertion: .opacity.combined(with: .scale(scale: 0.9)), removal: .identity))
            }
        }
    }

    /// One ForEach for the departing photo and the stack, so a photo keeps its identity as it leaves.
    private var drawn: [Int] {
        (departing.map { [$0] } ?? []) + stack.filter { $0 != departing }
    }

    private func slot(for card: Int) -> Slot {
        if card == departing { return Self.gone }
        guard let i = stack.firstIndex(of: card) else { return Self.slots[0] }
        if i == 0, lean > 0 { return Self.interpolate(Self.slots[0], Self.leaning, lean) }
        return Self.slots[i]
    }

    private func zIndex(for card: Int) -> Double {
        if card == departing { return 10 }
        return Double(Self.slots.count - (stack.firstIndex(of: card) ?? 0))
    }

    private func photo(_ card: Int, isFront: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: DS.Radius.inner, style: .continuous)
        return ItemImage(cycle[card % max(cycle.count, 1)])
            .overlay {
                if isFront {
                    SwipeStamp(kind: .delete, text: "Delete", isCompact: true)
                        .opacity(card == departing ? 1 : lean)
                }
            }
            .clipShape(shape)
            .contentShape(shape)
            .cardShadow()
    }

    /// Lean toward Delete with the stamp coming up, fly off, then promote the stack.
    private func cycle() async throws {
        withAnimation(DS.Motion.calm) { lean = 1 }
        try await Task.sleep(for: Self.leanHold)
        guard let front = stack.first else { return }
        withAnimation(Self.flyOff) { departing = front }
        try await Task.sleep(for: Self.restackDelay)
        withAnimation(DS.Motion.calm) {
            stack.removeFirst()
            stack.append(nextPhoto)
            nextPhoto += 1
            lean = 0
        }
        try await Task.sleep(for: Self.settle)
        departing = nil
    }

    private static func interpolate(_ a: Slot, _ b: Slot, _ t: Double) -> Slot {
        let t = CGFloat(t)
        return Slot(
            x: a.x + (b.x - a.x) * t,
            y: a.y + (b.y - a.y) * t,
            width: a.width + (b.width - a.width) * t,
            height: a.height + (b.height - a.height) * t,
            rotation: a.rotation + (b.rotation - a.rotation) * Double(t)
        )
    }
}

/// A slow float, so the stack feels alive between cycles.
private struct Drift: ViewModifier {
    let time: TimeInterval

    func body(content: Content) -> some View {
        let phase = time * 2 * .pi / 6
        content
            .offset(y: 3 * sin(phase))
            .rotationEffect(.degrees(0.6 * sin(phase + 1)))
    }
}

#Preview {
    StackedPhotosIllustration()
        .padding(40)
        .paperBackground()
}
