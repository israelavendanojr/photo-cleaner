import Foundation
import Testing
@testable import photo_swiper

/// Developer mode's free trials (JUN-167): free uses a day of each locked feature.
@MainActor
struct TrialTunablesTests {
    private func tunables(defaults: UserDefaults, devMode: DistributionEnvironment = .debug) -> TrialTunables {
        TrialTunables(defaults: defaults, devMode: DevMode(environment: devMode, defaults: defaults))
    }

    @Test func oneUseADayOfEachByDefault() {
        let limits = tunables(defaults: freshDefaults()).limits
        #expect(limits == TrialLimits(videoTrimmer: 1, videoCompression: 1, livePhotoFlatten: 1))
    }

    @Test func onlyTheTrimmerCompressionAndFlattenHaveTrials() {
        let limits = TrialLimits(videoTrimmer: 2, videoCompression: 3, livePhotoFlatten: 4)
        #expect(limits.usesPerDay(.videoTrimmer) == 2)
        #expect(limits.usesPerDay(.videoCompression) == 3)
        #expect(limits.usesPerDay(.livePhotoFlatten) == 4)
        let others = TierFeature.allCases.filter { TrialTunable(feature: $0) == nil }
        #expect(Set(others) == Set(TierFeature.allCases).subtracting([.videoTrimmer, .videoCompression, .livePhotoFlatten]))
        #expect(others.allSatisfy { limits.usesPerDay($0) == 0 })
        #expect(TrialTunable.allCases.allSatisfy { $0.feature.rawValue == $0.rawValue })
    }

    @Test func anOverrideIsClampedSavedAndApplies() {
        let defaults = freshDefaults()
        let trials = tunables(defaults: defaults)
        trials.set(.videoTrimmer, 50)
        trials.set(.livePhotoFlatten, 0)

        #expect(trials.limits == TrialLimits(videoTrimmer: 20, videoCompression: 1, livePhotoFlatten: 0), "Clamped to 0...20")
        #expect(trials.isCustomized)
        #expect(tunables(defaults: defaults).limits.videoTrimmer == 20, "Remembered across launches")
    }

    @Test func settingTheDefaultClearsTheOverride() {
        let defaults = freshDefaults()
        let trials = tunables(defaults: defaults)
        trials.set(.videoCompression, 5)
        trials.set(.videoCompression, 1)
        #expect(!trials.isCustomized)
        #expect(defaults.object(forKey: TrialTunable.videoCompression.defaultsKey) == nil)
    }

    @Test func overridesAreIgnoredWithDeveloperModeOff() {
        let defaults = freshDefaults()
        tunables(defaults: defaults).set(.videoTrimmer, 0)
        #expect(tunables(defaults: defaults, devMode: .production).limits == .standard)
    }

    @Test func resetForgetsEveryOverride() {
        let defaults = freshDefaults()
        let trials = tunables(defaults: defaults)
        trials.set(.videoTrimmer, 6)
        trials.set(.livePhotoFlatten, 0)
        trials.resetToDefaults()
        #expect(!trials.isCustomized)
        #expect(!tunables(defaults: defaults).isCustomized)
    }

    @Test func theAdminPanelChangesTheViewModelsLimits() {
        let defaults = freshDefaults()
        let trials = tunables(defaults: defaults)
        let vm = FeedViewModel(library: FakeLibrary(), builder: MockFeedBuilder(), entitlements: TestEntitlements(isUnlocked: false),
                               defaults: defaults, trialTunables: trials)
        vm.admin.setTrialValue(.videoTrimmer, 3)
        #expect(vm.trialTunables.limits.videoTrimmer == 3)
        vm.admin.resetTrialsToDefaults()
        #expect(vm.trialTunables.limits == .standard)
    }
}
