import Foundation
import Testing
import UIKit
@testable import photo_swiper

/// Which photos onboarding shows (JUN-158): licensed stock by default, the illustrated set as an Admin
/// Tools option, both chosen in one place (`OnboardingPhotos`).
@MainActor
struct OnboardingPhotosTests {
    private func settings(devMode environment: DistributionEnvironment, defaults: UserDefaults = freshDefaults()) -> OnboardingPhotoSettings {
        OnboardingPhotoSettings(defaults: defaults, devMode: DevMode(environment: environment, defaults: defaults))
    }

    // MARK: Settings

    @Test func stockAndFavoritesAreTheDefaults() {
        let settings = settings(devMode: .debug)
        #expect(settings.style == .stock)
        #expect(settings.usesFavorites)
        #expect(OnboardingPhotoSettings.fixed().style == .stock)
        #expect(OnboardingPhotoSettings.fixed().usesFavorites)
    }

    @Test func developerModeCanChooseIllustratedAndTurnFavoritesOff() {
        let settings = settings(devMode: .debug)
        settings.setStyle(.illustrated)
        settings.setUsesFavorites(false)
        #expect(settings.style == .illustrated)
        #expect(!settings.usesFavorites)
        #expect(settings.isCustomized)
    }

    @Test func theChoiceIsSavedForTheNextLaunch() {
        let defaults = freshDefaults()
        settings(devMode: .debug, defaults: defaults).setStyle(.illustrated)
        settings(devMode: .debug, defaults: defaults).setUsesFavorites(false)
        let relaunched = settings(devMode: .debug, defaults: defaults)
        #expect(relaunched.style == .illustrated)
        #expect(!relaunched.usesFavorites)
    }

    /// A Release-style build, or Developer mode turned off, runs on the defaults whatever was saved.
    @Test func overridesAreIgnoredWithDeveloperModeOff() {
        let defaults = freshDefaults()
        settings(devMode: .debug, defaults: defaults).setStyle(.illustrated)
        settings(devMode: .debug, defaults: defaults).setUsesFavorites(false)
        let release = settings(devMode: .production, defaults: defaults)
        #expect(release.style == .stock)
        #expect(release.usesFavorites)
    }

    @Test func resetGoesBackToTheDefaults() {
        let defaults = freshDefaults()
        let settings = settings(devMode: .debug, defaults: defaults)
        settings.setStyle(.illustrated)
        settings.setUsesFavorites(false)
        settings.resetToDefaults()
        #expect(settings.style == .stock)
        #expect(settings.usesFavorites)
        #expect(!settings.isCustomized)
        #expect(defaults.object(forKey: OnboardingPhotoSettings.styleKey) == nil)
        #expect(defaults.object(forKey: OnboardingPhotoSettings.favoritesKey) == nil)
    }

    // MARK: Which photos

    @Test func eachStyleIsSixBundledPhotos() {
        #expect(OnboardingPhotos.photos(style: .stock) == OnboardingPhotos.stock.map { .bundled($0) })
        #expect(OnboardingPhotos.photos(style: .illustrated) == OnboardingPhotos.illustrated.map { .bundled($0) })
        #expect(OnboardingPhotos.stock.count == 6)
        #expect(OnboardingPhotos.illustrated.count == 6)
    }

    /// Both sets are in the main asset catalog, so Release has them.
    @Test(arguments: OnboardingPhotos.stock + OnboardingPhotos.illustrated)
    func everyPhotoIsInTheAppBundle(name: String) {
        #expect(UIImage(named: name) != nil)
    }

    @Test func theViewModelFollowsTheSetting() {
        let settings = settings(devMode: .debug)
        let vm = FeedViewModel.mock(onboardingPhotos: settings)
        #expect(vm.onboardingPhotos == OnboardingPhotos.photos(style: .stock))
        vm.admin.setOnboardingPhotoStyle(.illustrated)
        #expect(vm.onboardingPhotos == OnboardingPhotos.photos(style: .illustrated))
    }
}
