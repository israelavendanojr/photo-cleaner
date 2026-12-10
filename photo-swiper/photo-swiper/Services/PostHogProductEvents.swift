import Foundation
import PostHog

/// Sends product events to PostHog Cloud (JUN-151). The only file that imports PostHog; everything else goes
/// through `ProductEventLogging`, and `scripts/check-posthog-import.sh` keeps it that way.
///
/// Anonymous only: no `identify`, no person profiles, no GeoIP lookup. Nothing is captured automatically except
/// the app lifecycle (opened, backgrounded, installed, updated): no screen views, no taps, no session replay,
/// no surveys, no feature flags, and no swizzling. Every other event is a `ProductEvent` named in pure code.
/// The SDK still fetches its project's remote config from the same host at launch; that request carries no event.
///
/// Built only where `AnalyticsPolicy.shouldSend` allows, and starts opted out when the user has turned
/// Settings' "Share usage data" off. PostHog keeps its own copy of the choice too, so `setSharing` and the
/// saved setting always move together.
final class PostHogProductEvents: ProductEventLogging, @unchecked Sendable {
    init(token: String, host: String, sharing: Bool) {
        let config = PostHogConfig(projectToken: token, host: host)
        config.personProfiles = .never
        config.captureApplicationLifecycleEvents = true
        config.captureScreenViews = false
        config.enableSwizzling = false
        config.preloadFeatureFlags = false
        config.sendFeatureFlagEvent = false
        config.sessionReplay = false
        config.surveys = false
        config.disableGeoIp = true
        config.setDefaultPersonProperties = false
        config.capturePushNotificationSubscriptions = false
        config.capturePushNotificationOpened = false
        config.errorTrackingConfig.autoCapture = false
        config.optOut = !sharing
        PostHogSDK.shared.setup(config)
        // The setting in the app wins over whatever PostHog saved from an earlier launch.
        setSharing(sharing)
        Task {
            let channel = BuildChannel(await DistributionEnvironment.resolve())
            PostHogSDK.shared.register(["build": channel.rawValue])
        }
    }

    func log(_ event: ProductEvent) {
        PostHogSDK.shared.capture(event.name, properties: event.properties.sdkProperties)
    }

    func register(_ properties: SuperProperties) {
        PostHogSDK.shared.register(properties.properties.sdkProperties)
    }

    func setSharing(_ isOn: Bool) {
        if isOn { PostHogSDK.shared.optIn() } else { PostHogSDK.shared.optOut() }
    }
}
