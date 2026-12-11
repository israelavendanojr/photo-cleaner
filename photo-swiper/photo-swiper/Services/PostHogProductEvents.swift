import Foundation
import PostHog

/// Sends product events to PostHog Cloud (JUN-151). The only file that imports PostHog; everything else goes
/// through `ProductEventLogging`, and `scripts/check-posthog-import.sh` keeps it that way.
///
/// Anonymous only: no `identify`, no person profiles, no GeoIP lookup, and the device's time zone is dropped from
/// every event. Nothing is captured automatically except the app lifecycle (opened, backgrounded, installed,
/// updated): no screen views, taps, rage clicks, session replay, surveys, feature flags or swizzling. Every other
/// event is a `ProductEvent` named in pure code. Setup also fetches the project's remote config from PostHog's
/// assets host (`us-assets.i.posthog.com`); that request carries no event.
///
/// Built only by `SwitchingProductEvents`, once Settings' "Share usage data" is on, in launches
/// `AnalyticsPolicy` allows. It starts opted in, overriding any opt-out PostHog saved itself; turning sharing off
/// later opts it out for the rest of that launch.
///
/// Unchecked Sendable: it has no stored state of its own, and `PostHogSDK.shared` is safe to call from any thread
/// (it queues and locks internally).
final class PostHogProductEvents: ProductEventLogging, @unchecked Sendable {
    init(token: String, host: String) {
        let config = PostHogConfig(projectToken: token, host: host)
        config.personProfiles = .never
        config.captureApplicationLifecycleEvents = true
        config.captureScreenViews = false
        config.enableSwizzling = false
        config.captureElementInteractions = false
        config.captureSwiftUIElementInteractions = false
        config.rageClickConfig.enabled = false
        config.preloadFeatureFlags = false
        config.sendFeatureFlagEvent = false
        config.sessionReplay = false
        config.surveys = false
        config.disableGeoIp = true
        config.setDefaultPersonProperties = false
        config.capturePushNotificationSubscriptions = false
        config.capturePushNotificationOpened = false
        config.errorTrackingConfig.autoCapture = false
        // A time zone is a coarse location; the app sends no location to PostHog.
        config.setBeforeSend { event in
            event.properties.removeValue(forKey: "$timezone")
            return event
        }
        PostHogSDK.shared.setup(config)
        PostHogSDK.shared.optIn()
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
