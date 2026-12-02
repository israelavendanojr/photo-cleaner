# CI and local checks

CI (`.github/workflows/ci.yml`) runs on every pull request, whatever its base branch, so each PR in a stack gets its own checks, and on every push to `main`. A newer push to the same branch cancels the older run.

| Job | What it does | Fails the PR? |
|---|---|---|
| `test` | Builds the app and test targets, then runs the unit tests (`photo-swiperTests`), skipping the three below | Yes |
| `ui-build` | Checks that every UI test is in a shard (`scripts/check-ui-shards.sh`), builds for testing once, and uploads the build products and `.xctestrun` | Yes |
| `ui-shard (1)` … `(4)` | Each downloads the build, boots its simulator, and runs one shard of the UI suite (`make test-ui-run SHARD=n RETRY=1`) | Yes, but not a required check yet (see below) |
| `lint` | Runs SwiftFormat (lint mode) and SwiftLint on the Swift files the PR changes | No, warnings only |

CI skips three unit tests that only work on a real Mac, so run them locally:

- `ScalingTests`: benchmarks over 50,000 synthetic items. They're slow, and their numbers are only meaningful on known hardware.
- `StoreKitEntitlementStoreTests`: StoreKitTest sessions hang on hosted runners, so every test hits its time limit.
- `FeaturePrintTests/distanceMatchesVision()`: this compares against live Vision, whose prints differ on virtualized runners.

## UI tests in CI

The UI suite runs serially, as the scheme requires, split across four shards that run at once on separate runners. `scripts/ui-shards.txt` assigns each test class (or, for `photo_swiperUITests` until it's split, each test) to a shard. The shards are balanced by run time, and the list is checked in, so a shard always runs the same tests. A UI test that isn't in the list fails `ui-build`, so add new tests to the shard with the least time.

- **A time limit.** Each UI test gets at most 5 minutes (`UI_LIMIT` in the `Makefile`), locally too. A simulator whose test services have wedged ("Timed out while fetching snapshot from testmanagerd") would otherwise hang each test for up to an hour. Locally, `xcrun simctl shutdown all`, then boot it again, fixes that state.
- **One retry.** A failed test runs once more (`-retry-tests-on-failure -test-iterations 2`). One that passes on its retry doesn't fail the shard, but the summary lists it as **flaky**: give it a ticket rather than ignoring it.
- **Results.** Each shard writes a job summary (`scripts/ui-test-summary.sh`, from `xcrun xcresulttool`) with every failed test, its file:line and message, then the flaky ones. A failed shard also uploads its `.xcresult` as the artifact `ui-shard-N-xcresult` for a week.
- **Required check.** Not yet. Once the shards have been green on `main` for a week, the owner makes them required in branch protection.
- **macOS runners.** The free plan allows five macOS jobs at once: `test` and the four shards. `lint` and `ui-build` queue around them.

To rerun a shard, or one test, locally:

```sh
make test-ui SHARD=2                         # what CI's shard 2 runs
make test-ui ONLY=VideoTrimUITests           # one class
make test-ui ONLY=VideoTrimUITests/testLeavingWithAMovedHandleAsksFirst,ShareUITests
make test-ui SHARD=2 RETRY=1 RESULT=build/results/ui-2.xcresult   # exactly as CI, with a result bundle
scripts/ui-test-summary.sh "Shard 2" build/results/ui-2.xcresult   # the summary CI writes
```

## UI tests

The full suite is 79 tests and takes about 39 minutes (33 of them in the tests) on an M-series Mac with the iPhone 18 Pro simulator (iOS 27). Run it alone: another build or test run on the same Mac slows the simulator enough to fail timing-sensitive waits.

- **Wait on state, not time.** The tests wait for an element, a label or a value (`waitForExistence`, `waitForHittable`, `waitForLabel`, `stays(for:)`). A `sleep` left in a test has a comment saying why nothing better works.
- **A wedged simulator.** If tests start failing at the 5-minute limit, the simulator's test services have wedged. Run `xcrun simctl shutdown all`, boot the simulator again and rerun.
- **iOS 26 and later** don't draw a confirmation dialog's cancel button; the tests cancel by tapping outside it (`keepEditing`). The share sheet has no Close button there either (`closeShareSheet`).

**Known flakes.** Rerun a failure alone before calling it a regression. These have failed intermittently and are now guarded; if one fails again, report it as a flake with the run's log:

| Test | What happened | Guard |
|---|---|---|
| `LivePhotoFlattenUITests`, frame-strip tests | The strip fades in, and a synthesized tap on it is sometimes dropped | `pickEarlyFrame` taps, then press-and-drags (up to 4 tries in all), until the strip's value changes |
| `LivePhotoFlattenUITests/testClearingTheBinMakesTheStill` | Flatten was tapped while the bar grew | `flattenTopCard` waits for the strip and button to settle |
| `photo_swiperUITests/testDebugPlayConfetti` | The button was tapped mid-scroll; the confetti is short-lived | Waits until hittable; 5 s for the confetti |
| `DuplicatesUITests` (both) | `.exists` checked without a wait | Waits |
| `SwipeRewindUITests/testRefusedButtonSwipesRewindInEveryDirection` | Read the card mid-animation | `waitForStillCard` |
| `PreviewZoomUITests/testPinchedVideoKeepsPlayingAndPansInsteadOfDeciding` | The 8 s mock clip ended before the Play checks | Rewinds the clip, and presses Play when it had already finished |
| `ShareUITests/testSharingAVideoOpensTheShareSheetAndDecidesNothing` | The system share sheet took over 8 s to show on a busy simulator | Waits 20 s for it |
| `LivePhotoFlattenUITests` and `VideoTrimUITests` "Save changes?" tests | On iOS 26+, the tap outside the dialog that cancels it was sometimes missed | `keepEditing` taps outside once more if the dialog is still up |
| `photo_swiperUITests/testFlaggedPhotoCardShowsNoFlag` | The first Keep after launch came before the button took taps | Waits for Keep to be hittable (never re-taps: a second Keep would decide twice) |
| `VideoBoostUITests/testHoldingPlayingVideoKeepsPlaying` | On a slow CI runner, the 8 s mock clip (at 2x during the hold) ran out before the check | Rewinds right before the hold |
| `StoreKitEntitlementStoreTests` (unit) | StoreKitTest sessions sometimes hang locally, too | None yet; CI skips them |

## UI tests

The full suite is 79 tests and takes about 39 minutes (33 of them in the tests) on an M-series Mac with the iPhone 18 Pro simulator (iOS 27). Run it alone: another build or test run on the same Mac slows the simulator enough to fail timing-sensitive waits.

- **Wait on state, not time.** The tests wait for an element, a label or a value (`waitForExistence`, `waitForHittable`, `waitForLabel`, `stays(for:)`). A `sleep` left in a test has a comment saying why nothing better works.
- **A wedged simulator.** After a long session the simulator's test services can wedge ("Timed out while fetching snapshot from testmanagerd"), and single tests then hang for up to an hour. Run `xcrun simctl shutdown all`, boot the simulator again and rerun.
- **iOS 26 and later** don't draw a confirmation dialog's cancel button; the tests cancel by tapping outside it (`keepEditing`). The share sheet has no Close button there either (`closeShareSheet`).

**Known flakes.** Rerun a failure alone before calling it a regression. These have failed intermittently and are now guarded; if one fails again, report it as a flake with the run's log:

| Test | What happened | Guard |
|---|---|---|
| `LivePhotoFlattenUITests`, frame-strip tests | The strip fades in, and a synthesized tap on it is sometimes dropped | `pickEarlyFrame` taps, then press-and-drags (up to 4 tries in all), until the strip's value changes |
| `LivePhotoFlattenUITests/testClearingTheBinMakesTheStill` | Flatten was tapped while the bar grew | `flattenTopCard` waits for the strip and button to settle |
| `photo_swiperUITests/testDebugPlayConfetti` | The button was tapped mid-scroll; the confetti is short-lived | Waits until hittable; 5 s for the confetti |
| `DuplicatesUITests` (both) | `.exists` checked without a wait | Waits |
| `SwipeRewindUITests/testRefusedButtonSwipesRewindInEveryDirection` | Read the card mid-animation | `waitForStillCard` |
| `PreviewZoomUITests/testPinchedVideoKeepsPlayingAndPansInsteadOfDeciding` | The 8 s mock clip ended before the Play checks | Rewinds the clip, and presses Play when it had already finished |
| `ShareUITests/testSharingAVideoOpensTheShareSheetAndDecidesNothing` | The system share sheet took over 8 s to show on a busy simulator | Waits 20 s for it |
| `LivePhotoFlattenUITests` and `VideoTrimUITests` "Save changes?" tests | On iOS 26+, the tap outside the dialog that cancels it was sometimes missed | `keepEditing` taps outside once more if the dialog is still up |
| `photo_swiperUITests/testFlaggedPhotoCardShowsNoFlag` | The first Keep after launch came before the button took taps | Waits for Keep to be hittable (never re-taps: a second Keep would decide twice) |
| `VideoBoostUITests/testHoldingPlayingVideoKeepsPlaying` | On a slow CI runner, the 8 s mock clip (at 2x during the hold) ran out before the check | Rewinds right before the hold |
| `StoreKitEntitlementStoreTests` (unit) | StoreKitTest sessions sometimes hang locally, too | None yet; CI skips them |

## Running the same checks locally

CI calls the root `Makefile`, so these are the same checks. Run `make` alone to list the targets.

```sh
make verify         # lint + build + unit tests as CI runs them. Run it before saying a change is done.
make build          # incremental build of the app and test targets; errors only (full log: build/logs/build.log)
make test-unit      # unit tests with CI's three skips
make test-all-unit  # every unit test, nothing skipped (do this on your Mac before merging)
make test-ui        # UI tests, serially; ONLY=… or SHARD=n to narrow. Run alone, with nothing else building
make test-ui-run    # the same without building first (CI's shards use it on a downloaded build)
make test-scaling   # the 50k-item benchmarks; timings land in build/logs/test-scaling.log
make import-defaults FILE=$HOME/Downloads/ShippedDefaults.json   # Admin Tools' "Save as defaults" export → the shipped defaults
```

- `make import-defaults` takes the file Admin Tools exports (or, without `FILE=`, the clipboard), checks it with `ShippedDefaultsTests` and writes it to `Resources/ShippedDefaults.json`. A bad export is rejected and the old file is put back. Review the diff and commit it; the next build ships it (ARCHITECTURE.md → Shipped defaults).

- The simulator is the first available iPhone (`scripts/sim-destination.sh`, the same pick as CI). Set `DEST='platform=iOS Simulator,name=iPhone 16'` to choose one.
- Builds go to `build/DerivedData` in the repo, not Xcode's shared folder, so each worktree builds on its own. `make clean` removes it.
- The skip list lives once, in `SKIP_CI` in the `Makefile`.

## Lint and format

Both are dev tools only, never linked into the app: `brew install swiftlint swiftformat`.

```sh
make lint       # both linters on the Swift files changed against origin/main (BASE=…); warnings only
make lint LINT_STRICT=1   # the same, but fail on findings
make format     # SwiftFormat on the changed files only
make lint-all   # the whole tree; informational
make analyze    # swiftlint analyze (unused_import), from a fresh build log
```

Configs: `.swiftformat` and `.swiftlint.yml`. `make format` only touches files your branch changed. Don't reformat files you aren't otherwise touching.

## The raw commands

What the targets run, for when you need a flag they don't expose:

```sh
xcodebuild -project photo-swiper/photo-swiper.xcodeproj -scheme photo-swiper \
  -destination 'platform=iOS Simulator,name=iPhone 16' \
  test -only-testing:photo-swiperTests -skip-testing:photo-swiperTests/ScalingTests \
  -skip-testing:photo-swiperTests/StoreKitEntitlementStoreTests \
  '-skip-testing:photo-swiperTests/FeaturePrintTests/distanceMatchesVision()'
```

UI tests need `-parallel-testing-enabled NO`: parallel runs use cloned simulators where the test runner fails to launch.
