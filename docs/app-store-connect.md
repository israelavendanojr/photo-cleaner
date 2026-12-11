# App Store Connect setup

What App Store Connect must have for the paywall to list its two plans outside Xcode, and how to find out what's wrong when it doesn't. Written after JUN-129, when the paywall said "Couldn't load prices from the App Store." on every TestFlight and home-screen launch because nothing for sale existed yet.

In Xcode, the scheme serves both products from `photo-swiper/Products.storekit`, so the paywall always works there. Everywhere else (TestFlight, an Xcode install opened from the home screen, the App Store) StoreKit asks App Store Connect. When App Store Connect has nothing to give, `Product.products(for:)` returns an **empty list with no error**, so a setup problem looks like a quiet failure.

## The agreement

**Business › Agreements: the Paid Apps Agreement must be Active**, with banking and tax filled in. Until it is, no product loads in the sandbox or TestFlight. After you sign, it shows Processing for a day or two.

## The two products

The IDs are in `StoreProducts` (`StoreKitEntitlementStore.swift`) and `Products.storekit`, and they're permanent (`ARCHITECTURE.md` → Names). App Store Connect allows only letters, digits, periods and underscores in product IDs, which is why they use `photo_swiper` where the bundle ID has `photo-swiper`.

| | Lifetime unlock | Monthly |
|---|---|---|
| Product ID | `com.israelavendanojr.photo_swiper.unlock` | `com.israelavendanojr.photo_swiper.monthly` |
| Type | Non-consumable | Auto-renewable subscription |
| Price | US$9.99, all regions | US$6.99, all regions (was US$4.99 until JUN-155; changed by hand in App Store Connect) |
| Group | None | "Bristle Unlock", with an en-US localization |
| Period | None | 1 month |
| Introductory offer | None | **None** (see below) |
| en-US display name / description | "Unlock Bristle" / "Unlimited swipes and no pile limit, forever." | "Bristle Monthly" / "Unlimited swipes and no pile limit, renewed monthly." |
| Review screenshot | The paywall | The paywall |

Prices, names and descriptions match `Products.storekit`, so Xcode shows what the App Store will. Change both together.

**No introductory offer, no free trial.** The paywall's copy promises one month at the listed price and discloses no offer. So the app lists the monthly plan only when the product matches that copy: one month a period and no introductory offer (`StoreKitEntitlementStore.matchesMonthlyCopy`). A trial added in App Store Connect hides the monthly plan, and the log says why.

## "Ready to Submit"

Each product must reach **Ready to Submit** before it shows up in the sandbox and TestFlight. A product missing a localization, a price or its review screenshot sits in "Missing Metadata" or "Prepare for Submission" and isn't returned. A subscription group without a localization blocks its subscriptions.

The sandbox and TestFlight don't need products to be reviewed. The first in-app purchases are submitted together with an app version for App Store release.

New products can take from minutes to a few hours to reach the sandbox.

## Analytics before launch (JUN-151)

The app sends anonymous product events to PostHog Cloud (US) while "Share usage data" is on. Before submitting:

1. Set `AppInfo.posthogToken` (the project token, `phc_…`). Empty sends nothing, and `LaunchGuardTests` fails a Release test run until it's set.
2. In PostHog's project settings, turn on **Discard client IP data** and set a **$0 billing limit**.
3. In App Store Connect → App Privacy, change "Data Not Collected" to collected, not linked to the user, not used for tracking, purpose Analytics: **Usage Data → Product Interaction** and **Other Usage Data**, and **Purchases → Purchase History**. This matches `PrivacyInfo.xcprivacy`.
4. Update getbristle.app/privacy to name PostHog, what's sent (anonymous counts, never photos or anything about them) and the Settings switch.

## Diagnosing a paywall with no prices

1. Run the build on a device, signed in with a sandbox account, with Console.app open on the Mac and the device selected.
2. Filter to subsystem `com.israelavendanojr.photo-swiper` (`Logger.appSubsystem`) and category `entitlement`.
3. Launch the app with Console already open, then open the paywall. The products are fetched at launch, again each time the paywall opens while a product hasn't loaded, and before buying a product that hasn't loaded. Each fetch logs:

| Line | Means |
|---|---|
| `Loaded N of 2 products, storefront present <private>` | The fetch worked. `0 of 2` with no error means App Store Connect has nothing ready: check the agreement, then "Ready to Submit", then the IDs. `storefront none` means the device has no App Store account |
| `A product wasn't found: once` / `monthly` | That product isn't ready in App Store Connect, or its ID doesn't match exactly |
| `The subscription isn't one month with no offer, so it isn't listed` | The monthly product has another period or an introductory offer. A loaded product isn't fetched again, so this line shows only at launch |
| `Couldn't load the products: …, storefront …` | A StoreKit or network error, not a setup problem |

The counts, plan names and whether there's an App Store account are logged in the clear, so Console shows them without a logging profile. The account's country is a place tied to the user, so it's logged private and shows as `<private>`.

## Not needed for the sandbox

The EU Digital Services Act trader status ("Complete Compliance Requirements") doesn't block the sandbox or TestFlight, only EU distribution. Complete it before App Store submission.
