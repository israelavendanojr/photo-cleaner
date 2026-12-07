import SwiftUI

/// Developer mode's "Tips" (JUN-168): how many swipes apart first-time tips are, and which card of the deck the
/// full-screen tip waits for, each with its default. Applied to the next tip and saved. "Show every tip again"
/// forgets which tips were seen.
struct TipsPanel: View {
    @Environment(FeedViewModel.self) private var vm

    var body: some View {
        SettingsSection("Tips") {
            ForEach(TipTunable.allCases) { tunable in
                TunableRow(
                    tunable: tunable,
                    value: vm.tipTunables.value(tunable),
                    defaultValue: vm.tipTunables.defaultValue(tunable),
                    identifierPrefix: "settings.tips"
                ) { vm.admin.setTipValue(tunable, $0) }
            }
            Button {
                vm.admin.resetTipsToDefaults()
            } label: {
                SettingsLabel(icon: "arrow.counterclockwise", title: "Reset to defaults",
                              detail: vm.tipTunables.isCustomized ? nil : "Using the defaults.")
                    .settingsRowPadding()
            }
            .buttonStyle(.plain)
            .disabled(!vm.tipTunables.isCustomized)
            .accessibilityIdentifier("settings.tips.reset")
            Button {
                vm.admin.showEveryTipAgain()
            } label: {
                SettingsLabel(icon: "lightbulb", title: "Show every tip again",
                              detail: "\(vm.tips.history.retired.count) of \(FeatureTip.allCases.count) seen or used")
                    .settingsRowPadding()
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("settings.tips.showAgain")
        }
    }
}

#if DEBUG
#Preview {
    ScrollView {
        TipsPanel()
            .padding()
    }
    .paperBackground()
    .environment(FeedViewModel.mock())
}
#endif
