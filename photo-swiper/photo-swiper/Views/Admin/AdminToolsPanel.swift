import SwiftUI

/// Admin Tools' upsell controls: let the post-delete offer show again, and raise the paywall now.
/// The paywall comes up over the Admin tab as the post-delete sheet does, and closes back to it.
/// Every upsell is the same `PaywallView`, so one button covers them; the wall has `-startAt outOfSwipes`.
struct AdminUpsellPanel: View {
    @Environment(FeedViewModel.self) private var vm

    @State private var didReset = false
    @State private var isRaised = false

    var body: some View {
        SettingsSection("Upsell") {
            Button {
                vm.admin.adminResetDeleteUpsell()
                didReset = true
            } label: {
                SettingsLabel(icon: "arrow.uturn.backward", title: "Re-enable post-delete upsell",
                              detail: didReset ? "Done. The next delete shows it." : "The next delete shows it.")
                    .settingsRowPadding()
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("settings.admin.resetDeleteUpsell")
            Button {
                vm.admin.adminRaisePaywall()
                isRaised = true
            } label: {
                SettingsLabel(icon: "sparkles.rectangle.stack", title: "Raise paywall",
                              detail: "Shows the post-delete sheet over this tab.")
                    .settingsRowPadding()
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("settings.admin.raiseUpsell")
        }
        .sheet(isPresented: $isRaised) {
            UnlockSheet(source: .unknown)
                .presentationDragIndicator(.visible)
                .presentationBackground { PaperBackground() }
                .presentationCornerRadius(DS.Radius.card)
        }
    }
}

#if DEBUG
/// Admin Tools' mock cards: freshly randomized cards queued at the top of the deck in the order added,
/// without leaving the Admin tab. "Open feed" goes to them.
/// Debug builds only, since release builds leave out the mock images.
struct AdminMockCardsPanel: View {
    @Environment(FeedViewModel.self) private var vm
    /// Switches to the Feed tab.
    var onOpenFeed: () -> Void = {}

    var body: some View {
        SettingsSection("Mock cards") {
            ForEach(AdminMockKind.allCases) { kind in
                row("Add \(kind.title.lowercased())", icon: kind.icon, id: "settings.admin.mock.\(kind.rawValue)") {
                    add(kind)
                }
            }
            row("Add a random kind", icon: "dice", id: "settings.admin.mock.random") {
                add(AdminMockKind.allCases.randomElement()!)
            }
            SettingsLabel(icon: "tray.full", title: "Queued", value: "\(vm.adminQueuedMockCount)")
                .settingsRowPadding()
                .accessibilityIdentifier("settings.admin.mock.queued")
            row("Open feed", icon: "square.stack", id: "settings.admin.mock.openFeed", action: onOpenFeed)
            row("Remove mock cards", icon: "xmark.bin", id: "settings.admin.mock.remove",
                detail: "Also clears them from the pile. Mock cards never save a decision or cost a swipe; deleting them from the pile only drops them.") {
                    vm.admin.adminRemoveMockCards()
                }
        }
    }

    private func add(_ kind: AdminMockKind) {
        var rng = SystemRandomNumberGenerator()
        vm.admin.adminInsertMockCard(AdminMockCards.card(kind, using: &rng))
    }

    private func row(_ title: String, icon: String, id: String, detail: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            SettingsLabel(icon: icon, title: title, detail: detail)
                .settingsRowPadding()
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }
}

#Preview {
    ScrollView {
        VStack(spacing: DS.Spacing.l) {
            AdminUpsellPanel()
            AdminMockCardsPanel()
        }
        .padding()
    }
    .paperBackground()
    .environment(FeedViewModel.mock())
}
#endif
