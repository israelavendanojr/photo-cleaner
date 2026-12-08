import Foundation
import Testing
@testable import photo_swiper

/// Settings' Appearance (JUN-153): Dark until chosen, the choice applies only while the feature is unlocked,
/// a locked picker refuses anything but Dark, and the choice is saved.
@MainActor
struct AppearanceTests {

    // MARK: Resolution

    /// Every saved value against every access level, written out rather than recomputed.
    private static let table: [(saved: AppearanceChoice?, access: FeatureAccess, shows: AppearanceChoice)] = [
        (nil, .off, .dark), (nil, .locked, .dark), (nil, .unlocked, .dark),
        (.system, .off, .dark), (.system, .locked, .dark), (.system, .unlocked, .system),
        (.light, .off, .dark), (.light, .locked, .dark), (.light, .unlocked, .light),
        (.dark, .off, .dark), (.dark, .locked, .dark), (.dark, .unlocked, .dark),
    ]

    @Test func theSavedChoiceAppliesOnlyWhenUnlocked() {
        for row in Self.table {
            #expect(AppearanceChoice.resolved(row.saved, access: row.access) == row.shows,
                    "\(String(describing: row.saved)) when \(row.access)")
        }
    }

    @Test func nothingSavedIsDark() {
        #expect(AppearanceChoice.resolved(nil, access: .unlocked) == .dark)
        #expect(AppearanceChoice.resolved(nil, access: .unlocked).colorScheme == .dark)
    }

    @Test func systemForcesNothing() {
        #expect(AppearanceChoice.system.colorScheme == nil)
        #expect(AppearanceChoice.light.colorScheme == .light)
    }

    // MARK: The intent

    private func viewModel(_ access: PlanAccess = .everyone, unlocked: Bool = false,
                           defaults: UserDefaults = freshDefaults()) -> FeedViewModel {
        FeedViewModel(
            library: FakeLibrary(),
            builder: MockFeedBuilder(),
            entitlements: TestEntitlements(isUnlocked: unlocked),
            defaults: defaults,
            features: .fixed([.appearance: access])
        )
    }

    @Test func aFreshInstallIsDark() {
        let vm = viewModel()
        #expect(vm.appearanceChoice == nil)
        #expect(vm.appearance == .dark)
    }

    @Test(arguments: AppearanceChoice.allCases)
    func unlockedSavesTheChoice(choice: AppearanceChoice) {
        let defaults = freshDefaults()
        let vm = viewModel(defaults: defaults)
        #expect(vm.chooseAppearance(choice))
        #expect(vm.appearance == choice)
        #expect(defaults.string(forKey: DefaultsKey.appearance) == choice.rawValue)
    }

    @Test(arguments: [AppearanceChoice.system, .light])
    func lockedRefusesAnythingButDark(choice: AppearanceChoice) {
        let defaults = freshDefaults()
        let vm = viewModel(PlanAccess(free: .locked, paid: .unlocked), defaults: defaults)
        #expect(!vm.chooseAppearance(choice))
        #expect(vm.appearance == .dark)
        #expect(vm.appearanceChoice == nil)
        #expect(defaults.string(forKey: DefaultsKey.appearance) == nil)
    }

    @Test func lockedStillTakesDark() {
        let vm = viewModel(PlanAccess(free: .locked, paid: .unlocked))
        #expect(vm.chooseAppearance(.dark))
        #expect(vm.appearance == .dark)
    }

    @Test func offRefusesEverything() {
        let vm = viewModel(PlanAccess(free: .off, paid: .off))
        #expect(!vm.chooseAppearance(.dark))
        #expect(!vm.chooseAppearance(.light))
        #expect(vm.appearance == .dark)
    }

    /// Unlocking applies a choice made on the paid plan; the free plan, locked, shows Dark over the same saved value.
    @Test func theSavedChoiceFollowsThePlan() {
        let defaults = freshDefaults()
        let access = PlanAccess(free: .locked, paid: .unlocked)
        #expect(viewModel(access, unlocked: true, defaults: defaults).chooseAppearance(.light))
        #expect(viewModel(access, unlocked: true, defaults: defaults).appearance == .light)
        #expect(viewModel(access, unlocked: false, defaults: defaults).appearance == .dark)
    }

    @Test func theChoicePersistsAcrossViewModels() {
        let defaults = freshDefaults()
        viewModel(defaults: defaults).chooseAppearance(.light)
        let next = viewModel(defaults: defaults)
        #expect(next.appearanceChoice == .light)
        #expect(next.appearance == .light)
    }
}
