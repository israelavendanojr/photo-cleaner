#!/bin/sh
# Only Services/PostHogProductEvents.swift may import PostHog (JUN-151): everything else logs through
# ProductEventLogging, so what leaves the phone is decided in one place. Run by `make lint`.
set -eu
cd "$(dirname "$0")/.."
allowed="photo-swiper/photo-swiper/Services/PostHogProductEvents.swift"
found=$(git grep --untracked -lE '^[[:space:]]*(@[A-Za-z_]+(\([^)]*\))?[[:space:]]+)*import[[:space:]]+(class[[:space:]]+|struct[[:space:]]+|enum[[:space:]]+|func[[:space:]]+)?PostHog' -- '*.swift' | grep -vx "$allowed" || true)
if [ -n "$found" ]; then
  echo "check-posthog-import: only $allowed may import PostHog. Found in:"
  echo "$found"
  exit 1
fi
