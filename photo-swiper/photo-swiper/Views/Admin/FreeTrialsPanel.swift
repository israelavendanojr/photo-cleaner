import SwiftUI

/// Developer mode's "Free trials" (JUN-167): how many free uses a day each locked feature gets before it asks for
/// the unlock, each with its default. 0 asks at once, as before trials. Applied live and saved.
struct FreeTrialsPanel: View {
    @Environment(FeedViewModel.self) private var vm

    var body: some View {
        SettingsSection("Free trials") {
            Text("Free uses per day while a feature is locked. 0 asks for the unlock at once.")
                .font(.footnote)
                .foregroundStyle(DS.Palette.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .settingsRowPadding()
            ForEach(TrialTunable.allCases) { tunable in
                TunableRow(
                    tunable: tunable,
                    value: vm.trialTunables.value(tunable),
                    defaultValue: vm.trialTunables.defaultValue(tunable),
                    identifierPrefix: "settings.trials"
                ) { vm.admin.setTrialValue(tunable, $0) }
            }
            Button {
                vm.admin.resetTrialsToDefaults()
            } label: {
                SettingsLabel(icon: "arrow.counterclockwise", title: "Reset to defaults",
                              detail: vm.trialTunables.isCustomized ? nil : "Using the defaults.")
                    .settingsRowPadding()
            }
            .buttonStyle(.plain)
            .disabled(!vm.trialTunables.isCustomized)
            .accessibilityIdentifier("settings.trials.reset")
        }
    }
}

#if DEBUG
#Preview {
    ScrollView {
        FreeTrialsPanel()
            .padding()
    }
    .paperBackground()
    .environment(FeedViewModel.mock())
}
#endif
