import SwiftUI

/// Developer mode's "Tips" (JUN-168): how many swipes apart first-time tips are, and which card of the deck the
/// full-screen tip waits for, each with its default. Applied to the next tip and saved. "Show every tip again"
/// forgets which tips were seen. Raise (JUN-191) queues one chosen tip for its next moment, so any tip can be
/// checked without waiting for it.
struct TipsPanel: View {
    @Environment(FeedViewModel.self) private var vm
    @State private var chosen = FeatureTip.fullScreen
    /// The tip last refused because its feature is off for the plan, so the row can say why nothing's waiting.
    @State private var refused: FeatureTip?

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
            Picker(selection: $chosen) {
                ForEach(FeatureTip.allCases, id: \.self) { Text(TipCopy.name(for: $0)).tag($0) }
            } label: {
                SettingsLabel(icon: "lightbulb.max", title: "Tip to raise")
            }
            .pickerStyle(.menu)
            .tint(DS.Palette.secondary)
            .settingsRowPadding()
            .accessibilityIdentifier("settings.tips.raisePicker")
            .onChange(of: chosen) { refused = nil }
            Button {
                refused = vm.admin.raiseTip(chosen) ? nil : chosen
            } label: {
                SettingsLabel(icon: "arrow.up.circle", title: "Raise", detail: raiseDetail)
                    .settingsRowPadding()
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("settings.tips.raise")
            if let raised = vm.tips.raised {
                Button {
                    vm.admin.cancelRaisedTip()
                } label: {
                    SettingsLabel(icon: "xmark.circle", title: "Cancel raised tip", detail: TipCopy.name(for: raised))
                        .settingsRowPadding()
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("settings.tips.raiseCancel")
            }
        }
    }

    private var raiseDetail: String {
        if let refused { return "\(TipCopy.name(for: refused)) is off for this plan." }
        if let raised = vm.tips.raised { return "Waiting: \(TipCopy.name(for: raised)). Shows at its next moment." }
        return "Shows at its next moment, ignoring spacing and whether it was seen."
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

#Preview("Large text") {
    ScrollView {
        TipsPanel()
            .padding()
    }
    .paperBackground()
    .environment(FeedViewModel.mock())
    .dynamicTypeSize(.xxLarge)
}
#endif
