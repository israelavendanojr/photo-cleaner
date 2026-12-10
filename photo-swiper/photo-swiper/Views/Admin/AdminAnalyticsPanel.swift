import SwiftUI

#if DEBUG
/// Debug builds only: lets this build send analytics to PostHog (JUN-151), which debug builds otherwise never do
/// (`AnalyticsPolicy`). Read at launch, so it applies from the next one. Last on the tab, so the panels above
/// keep their places.
struct AdminAnalyticsPanel: View {
    @AppStorage(DefaultsKey.debugSendAnalytics) private var sendsAnalytics = false

    var body: some View {
        SettingsSection("Analytics") {
            Toggle(isOn: $sendsAnalytics) {
                SettingsLabel(icon: "chart.bar", title: "Send analytics",
                              detail: AppInfo.posthogToken.isEmpty
                                  ? "No PostHog token is set, so nothing is sent."
                                  : "Sends this build's events to PostHog, tagged build = debug. From the next launch.")
            }
            .tint(DS.Palette.ink)
            .settingsRowPadding()
            .accessibilityIdentifier("settings.debug.sendAnalytics")
        }
    }
}

#Preview {
    ScrollView { AdminAnalyticsPanel().padding() }
        .paperBackground()
}
#endif
