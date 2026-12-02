# Local checks, the same ones CI runs (.github/workflows/ci.yml). `make` on its own lists the targets.
# Needs Xcode, plus `brew install swiftlint swiftformat jq` for lint and the simulator pick.

SHELL := /bin/bash
.DEFAULT_GOAL := help

PROJECT      := photo-swiper/photo-swiper.xcodeproj
SCHEME       := photo-swiper
# In the repo (build/ is ignored), so each worktree builds incrementally without sharing Xcode's DerivedData.
DERIVED_DATA ?= $(CURDIR)/build/DerivedData
LOGS         := $(CURDIR)/build/logs
# The first available iPhone, as in CI. Override with DEST='platform=iOS Simulator,name=iPhone 16'.
DEST         ?= $(shell scripts/sim-destination.sh)
# The branch that `lint` and `format` compare against.
BASE         ?= origin/main
# WARNINGS=1 shows compiler warnings in `build` (CI sets it). LINT_STRICT=1 makes `lint` fail on findings.
WARNINGS     ?= 0
LINT_STRICT  ?= 0
# UI test selection (scripts/ui-test-args.sh): ONLY=Class[/testMethod],… runs those; SHARD=n runs shard n of
# scripts/ui-shards.txt, as CI does. Neither runs the whole UI target.
ONLY         ?=
SHARD        ?=
# RETRY=1 runs a failed UI test once more (CI sets it). One that passes on its retry is reported as flaky.
RETRY        ?= 0
# RESULT=path writes the UI run's .xcresult there (CI uploads it on failure). The path must not exist yet.
RESULT       ?=
# Extra linter flags; CI passes its annotation reporters here.
LINT_ARGS_FORMAT ?=
LINT_ARGS_LINT   ?=

# macOS ships GNU Make 3.81, which ignores .SHELLFLAGS, so piped recipes set pipefail themselves.
PIPEFAIL := set -o pipefail;

XCB := xcodebuild -project $(PROJECT) -scheme $(SCHEME) -destination '$(DEST)' -derivedDataPath '$(DERIVED_DATA)'

# CI skips these; they only work on a real Mac (docs/ci.md says why). The one list, used by every target that needs it.
SKIP_CI := -skip-testing:photo-swiperTests/ScalingTests \
           -skip-testing:photo-swiperTests/StoreKitEntitlementStoreTests \
           '-skip-testing:photo-swiperTests/FeaturePrintTests/distanceMatchesVision()'

# Output filters: failures and the final summary, not every passing test.
ifeq ($(WARNINGS),1)
BUILD_FILTER := warning:|error:|\*\* .*(SUCCEEDED|FAILED)
else
BUILD_FILTER := error:|\*\* .*(SUCCEEDED|FAILED)
endif
# XCTest prints a running total per suite; keep only the last, the overall one.
LAST_TOTAL  := awk '/Executed [0-9]+ tests?, with/ { total = $$0; next } { print } END { if (total) print total }'
UI_RETRY    := $(if $(filter 1,$(RETRY)),-retry-tests-on-failure -test-iterations 2,)
UI_RESULT   := $(if $(RESULT),-resultBundlePath '$(RESULT)',)
# No UI test takes over a minute or so. A simulator whose test services have wedged makes each test hang for
# up to an hour instead, so cap each one at 5 minutes: it fails, and the run goes on.
UI_LIMIT    := -test-timeouts-enabled YES -default-test-execution-time-allowance 300 -maximum-test-execution-time-allowance 300
TEST_FILTER := ✘|error:|Test Case .* failed|Executed [0-9]+ tests?, with|Test run with|\*\* TEST .*(SUCCEEDED|FAILED)

# Changed Swift files against BASE: committed, uncommitted and untracked.
CHANGED = { git diff --name-only --diff-filter=ACMR "$$(git merge-base $(BASE) HEAD)" -- '*.swift'; \
            git ls-files --others --exclude-standard -- '*.swift'; } | grep -v '^photo-swiper-context/' | sort -u

.PHONY: help build test-unit test-all-unit test-ui test-ui-run test-ui-affected test-scaling test-storekit lint lint-all format analyze verify clean check-dest import-defaults

help: ## List the targets
	@echo "Usage: make <target>   (needs Xcode; brew install swiftlint swiftformat jq)"
	@grep -E '^[a-z-]+:.*## ' $(MAKEFILE_LIST) | awk -F':.*## ' '{ printf "  %-14s %s\n", $$1, $$2 }'

check-dest:
	@test -n "$(DEST)" || { echo "No simulator destination. Set DEST='platform=iOS Simulator,name=…'." >&2; exit 1; }

build: check-dest ## Incremental build of the app and test targets; prints errors only (log: build/logs/build.log)
	@mkdir -p $(LOGS)
	@$(PIPEFAIL) $(XCB) build-for-testing 2>&1 | tee $(LOGS)/build.log | { grep -E "$(BUILD_FILTER)" || true; }

test-unit: build ## Unit tests exactly as CI runs them (skips the three Mac-only tests)
	@$(PIPEFAIL) $(XCB) test-without-building -only-testing:photo-swiperTests $(SKIP_CI) 2>&1 \
		| tee $(LOGS)/test-unit.log | { grep -E "$(TEST_FILTER)" || true; } | $(LAST_TOTAL)

test-all-unit: build ## Every unit test, no skips (real Mac only; StoreKit tests can flake)
	@$(PIPEFAIL) $(XCB) test-without-building -only-testing:photo-swiperTests 2>&1 \
		| tee $(LOGS)/test-all-unit.log | { grep -E "$(TEST_FILTER)" || true; } | $(LAST_TOTAL)

test-ui: build ## The full UI suite, serially, ~40 min, mostly for CI (ONLY=Class[/test],… or SHARD=n to narrow; run alone)
	@$(MAKE) --no-print-directory test-ui-run

test-ui-affected: ## Only the UI tests your change needs (scripts/ui-test-map.txt, diff against BASE); says which and why
	@only=$$(scripts/ui-test-affected.sh '$(BASE)') || exit 1; \
		if [ -z "$$only" ]; then exit 0; fi; \
		$(MAKE) --no-print-directory test-ui ONLY="$$only"

test-ui-run: check-dest ## test-ui without building first, for CI's shards (which download the build)
	@mkdir -p $(LOGS)
	@$(if $(RESULT),test ! -e '$(RESULT)' || { echo "RESULT=$(RESULT) already exists; give a new path" >&2; exit 1; },true)
	@args=$$(ONLY='$(ONLY)' SHARD='$(SHARD)' scripts/ui-test-args.sh) || exit 1; \
		echo "UI tests: $$(echo $$args | sed 's|-only-testing:photo-swiperUITests/*||g')"; \
		$(PIPEFAIL) $(XCB) test-without-building -parallel-testing-enabled NO $$args $(UI_LIMIT) $(UI_RETRY) $(UI_RESULT) 2>&1 \
		| tee $(LOGS)/test-ui.log | { grep -E "$(TEST_FILTER)" || true; } | $(LAST_TOTAL)

test-scaling: build ## Only ScalingTests (50k synthetic items; timings in build/logs/test-scaling.log)
	@$(PIPEFAIL) $(XCB) test-without-building -only-testing:photo-swiperTests/ScalingTests 2>&1 \
		| tee $(LOGS)/test-scaling.log | { grep -E "$(TEST_FILTER)" || true; } | $(LAST_TOTAL)

test-storekit: build ## Only StoreKitEntitlementStoreTests, the purchase tests (CI's storekit job; RESULT=path for a result bundle)
	@$(if $(RESULT),test ! -e '$(RESULT)' || { echo "RESULT=$(RESULT) already exists; give a new path" >&2; exit 1; },true)
	@$(PIPEFAIL) $(XCB) test-without-building -only-testing:photo-swiperTests/StoreKitEntitlementStoreTests $(UI_RESULT) 2>&1 \
		| tee $(LOGS)/test-storekit.log | { grep -E "$(TEST_FILTER)" || true; } | $(LAST_TOTAL)

lint: ## SwiftFormat (lint mode) and SwiftLint on Swift files changed against BASE
	@command -v swiftformat >/dev/null && command -v swiftlint >/dev/null \
		|| { echo "lint: needs swiftformat and swiftlint (brew install swiftlint swiftformat)"; exit $(LINT_STRICT); }
	@files=$$($(CHANGED)); \
	if [ -z "$$files" ]; then echo "lint: no changed Swift files"; exit 0; fi; \
	status=0; \
	echo "$$files" | xargs swiftformat --lint --quiet $(LINT_ARGS_FORMAT) || status=1; \
	echo "$$files" | xargs swiftlint lint --quiet $(LINT_ARGS_LINT) || status=1; \
	if [ $$status -ne 0 ]; then echo "lint: findings above$(if $(filter 1,$(LINT_STRICT)),, (warnings only; LINT_STRICT=1 to fail))"; fi; \
	[ "$(LINT_STRICT)" != 1 ] || exit $$status
	@scripts/check-ui-test-map.sh

lint-all: ## Both linters on the whole tree (informational; never fails)
	-@swiftformat --lint --quiet .
	-@swiftlint lint --quiet

format: ## SwiftFormat on changed Swift files only
	@command -v swiftformat >/dev/null || { echo "format: needs swiftformat (brew install swiftformat)"; exit 1; }
	@files=$$($(CHANGED)); \
	if [ -z "$$files" ]; then echo "format: no changed Swift files"; exit 0; fi; \
	echo "$$files" | xargs swiftformat --quiet

analyze: check-dest ## swiftlint analyze (unused_import) on a fresh, separate build log
	@mkdir -p $(LOGS)
	@xcodebuild -project $(PROJECT) -scheme $(SCHEME) -destination '$(DEST)' -derivedDataPath '$(DERIVED_DATA)-analyze' \
		clean build > $(LOGS)/analyze-build.log 2>&1 || { tail -20 $(LOGS)/analyze-build.log; exit 1; }
	@swiftlint analyze --quiet --compiler-log-path $(LOGS)/analyze-build.log

verify: lint build test-unit ## What an agent runs before saying "done"

# Admin Tools' "Save as defaults" export becomes the bundled defaults (JUN-128). FILE= is the exported
# ShippedDefaults.json; without it, the clipboard (Universal Clipboard from the phone). It's written sorted
# with jq, so diffs stay one line per value, then ShippedDefaultsTests checks it with the app's own ranges;
# a bad export puts the old file back and fails.
SHIPPED_DEFAULTS := photo-swiper/photo-swiper/Resources/ShippedDefaults.json
IMPORT_STAGED    := $(LOGS)/ShippedDefaults.import.json
IMPORT_PREVIOUS  := $(LOGS)/ShippedDefaults.previous.json
# FILE=~/… isn't expanded by zsh after "=", so expand it here.
IMPORT_FILE      := $(patsubst ~/%,$(HOME)/%,$(FILE))
import-defaults: check-dest ## Check an Admin Tools export (FILE=path, or the clipboard) and make it the shipped defaults
	@command -v jq >/dev/null || { echo "import-defaults: needs jq (brew install jq)"; exit 1; }
	@mkdir -p $(LOGS)
	@if [ -n "$(FILE)" ]; then cp "$(IMPORT_FILE)" "$(IMPORT_STAGED)" || exit 1; else pbpaste > "$(IMPORT_STAGED)"; fi
	@jq -e 'type == "object"' "$(IMPORT_STAGED)" >/dev/null 2>&1 \
		|| { echo "import-defaults: not a JSON object$(if $(FILE),, (from the clipboard))"; exit 1; }
	@cp "$(SHIPPED_DEFAULTS)" "$(IMPORT_PREVIOUS)"
	@# One shell, so an interrupted test run (Ctrl-C) still puts the old file back.
	@trap 'cp "$(IMPORT_PREVIOUS)" "$(SHIPPED_DEFAULTS)"; echo "import-defaults: interrupted, the old file is back."; exit 130' INT TERM; \
	jq -S --indent 2 . "$(IMPORT_STAGED)" > "$(SHIPPED_DEFAULTS)"; \
	if $(XCB) test -only-testing:photo-swiperTests/ShippedDefaultsTests > "$(LOGS)/import-defaults.log" 2>&1; then \
		echo "import-defaults: $(SHIPPED_DEFAULTS) updated. Review it with git diff, then commit."; \
	else \
		cp "$(IMPORT_PREVIOUS)" "$(SHIPPED_DEFAULTS)"; \
		grep -E -A12 "Fatal error|✘|error:" "$(LOGS)/import-defaults.log" | grep -v "^20[0-9][0-9]-" | head -30; \
		echo "import-defaults: rejected, the old file is back. Full log: $(LOGS)/import-defaults.log"; exit 1; \
	fi

clean: ## Remove build/ (this repo's DerivedData and logs)
	rm -rf build/DerivedData build/DerivedData-analyze build/logs
