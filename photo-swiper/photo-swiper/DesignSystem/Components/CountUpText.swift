import SwiftUI

/// A number that counts up to its value rather than appearing at it: from zero when it's first shown, then
/// on from whatever it shows to each new value, so a total that keeps growing keeps climbing. It uses the
/// dashboard hero's count (`DS.Motion.countUpSteps` `calm` numeric-text steps over
/// `DS.Motion.countUpDuration`, easing out), so every count in the app moves the same way.
///
/// Style it like a `Text`. Under Reduce Motion it shows the value at once, and VoiceOver always reads the
/// value, never a number on the way.
struct CountUpText: View {
    let value: Double
    /// Turns a number on the way, or the value, into words: `Format.size`, `Format.count`.
    let format: (Double) -> String
    /// Seconds to hold at zero before the first count, so it starts once the text has faded in.
    var startDelay: Double = 0

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown: Double = 0
    @State private var hasStarted = false

    var body: some View {
        let display = reduceMotion ? value : shown
        Text(format(display))
            .monospacedDigit()
            .contentTransition(.numericText(value: display))
            .accessibilityLabel(format(value))
            // A new value cancels the count underway; the next starts from where that one got to.
            .task(id: value) { await count(to: value) }
    }

    private func count(to target: Double) async {
        // Kept current under Reduce Motion too, so turning it off mid-page doesn't drop the number to 0.
        guard !reduceMotion else {
            shown = target
            return
        }
        if !hasStarted {
            hasStarted = true
            if startDelay > 0 { try? await Task.sleep(for: .seconds(startDelay)) }
        }
        let from = shown
        let steps = DS.Motion.countUpSteps
        for step in 1...steps {
            try? await Task.sleep(for: DS.Motion.countUpDuration / steps)
            guard !Task.isCancelled else { return }
            let remaining: Double = 1 - Double(step) / Double(steps)
            let progress: Double = 1 - remaining * remaining * remaining
            let next: Double = from + (target - from) * progress
            withAnimation(DS.Motion.calm) { shown = next }
        }
    }
}

#if DEBUG
#Preview {
    @Previewable @State var bytes = 1_240_000_000.0
    VStack(spacing: DS.Spacing.l) {
        CountUpText(value: bytes) { Format.size(Int64($0)) }
            .dsSerif(56, relativeTo: .largeTitle)
        CountUpText(value: bytes / 2_000_000) { Format.count(Int($0)) }
            .font(.footnote)
        Button("More") { bytes += 380_000_000 }
            .buttonStyle(.pill(.ink))
    }
    .padding(DS.Spacing.l)
    .paperBackground()
}
#endif
