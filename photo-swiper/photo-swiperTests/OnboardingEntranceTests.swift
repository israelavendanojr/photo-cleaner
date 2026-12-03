import Foundation
import Testing
@testable import photo_swiper

/// Onboarding's staggered fade-up timing, which the onboarding paywall now shares (JUN-156).
@MainActor
struct OnboardingEntranceTests {
    @Test func eachElementStartsOneStepAfterTheLast() {
        #expect(OnboardingEntrance.delay(order: 0) == OnboardingEntrance.lead)
        for order in 1...4 {
            let gap = OnboardingEntrance.delay(order: order) - OnboardingEntrance.delay(order: order - 1)
            #expect(abs(gap - OnboardingEntrance.step) < 1e-9)
        }
    }

    /// The paywall's photos fan only once their pile has faded up, after their entrance starts.
    @Test func anElementLandsAfterItStarts() {
        #expect(OnboardingEntrance.landed(order: 0) > OnboardingEntrance.delay(order: 0))
        let landed = OnboardingEntrance.delay(order: 0) + OnboardingEntrance.settle
        #expect(abs(OnboardingEntrance.landed(order: 0) - landed) < 1e-9)
    }
}
