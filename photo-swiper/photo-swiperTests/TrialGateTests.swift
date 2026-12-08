import Foundation
import Testing
@testable import photo_swiper

/// JUN-167: which commits a free try lets through, and the viewers' words for it.
struct TrialGateTests {
    @Test(arguments: [false, true], [0, 1, 3])
    func unlockedIsFreeAndOffIsBlocked(_ isPaid: Bool, _ remaining: Int) {
        #expect(TrialGate.admit(access: .unlocked, isPaid: isPaid, remaining: remaining) == .free)
        #expect(TrialGate.admit(access: .off, isPaid: isPaid, remaining: remaining) == .blocked)
    }

    @Test func lockedTakesATryOnlyOnTheFreePlanWhileOneIsLeft() {
        #expect(TrialGate.admit(access: .locked, isPaid: false, remaining: 1) == .trial)
        #expect(TrialGate.admit(access: .locked, isPaid: false, remaining: 0) == .blocked)
        #expect(TrialGate.admit(access: .locked, isPaid: true, remaining: 1) == .blocked, "Paid users are never counted")
        #expect(TrialGate.admit(access: .locked, isPaid: true, remaining: 0) == .blocked)
    }

    @Test func anEditUsesTheFeaturesItTouches() {
        #expect(TrialGate.features(of: PendingEdit(range: TrimRange(start: 0, end: 5), originalDuration: 10)) == [.videoTrimmer])
        #expect(TrialGate.features(of: PendingEdit(originalDuration: 10, compression: .max)) == [.videoCompression])
        #expect(TrialGate.features(of: PendingEdit(range: TrimRange(start: 0, end: 5), originalDuration: 10, compression: .light))
            == [.videoTrimmer, .videoCompression])
        #expect(TrialGate.features(of: PendingEdit(originalDuration: 0, live: LiveEdit(stillBytes: 1))) == [.livePhotoFlatten])
    }

    @Test func theCaptionCountsWhatsLeft() {
        #expect(TrialCopy.caption([:]) == nil)
        #expect(TrialCopy.caption([.videoTrimmer: 1]) == "1 free trim left today")
        #expect(TrialCopy.caption([.videoCompression: 2]) == "2 free compressions left today")
        #expect(TrialCopy.caption([.livePhotoFlatten: 1]) == "1 free flatten left today")
        #expect(TrialCopy.caption([.videoCompression: 1, .videoTrimmer: 3]) == "3 free trims and 1 free compression left today")
    }

    @Test func thePopupsCaptionIsOnlyForALevel() {
        let options = VideoEditOptions(compressUsesLeft: 1)
        #expect(options.trialCaption(level: .balanced) == "1 free compression left today")
        #expect(options.trialCaption(level: nil) == nil, "None spends nothing")
        #expect(VideoEditOptions().trialCaption(level: .max) == nil)
    }
}
