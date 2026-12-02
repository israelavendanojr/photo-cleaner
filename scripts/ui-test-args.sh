#!/usr/bin/env bash
# Prints the -only-testing arguments for `make test-ui`, one per line.
#
#   ONLY=PaywallUITests,FeedUITests/testSwipe…   those classes or tests
#   SHARD=n                                       shard n of scripts/ui-shards.txt (CI)
#   neither                                       the whole UI target
#
# Names are test classes, or Class/testMethod, as in Xcode's test navigator.
set -euo pipefail

target=photo-swiperUITests
shards="$(dirname "$0")/ui-shards.txt"

if [[ -n "${ONLY:-}" && -n "${SHARD:-}" ]]; then
    echo "ui-test-args: set ONLY or SHARD, not both" >&2
    exit 1
fi

if [[ -n "${ONLY:-}" ]]; then
    IFS=', ' read -r -a names <<< "$ONLY"
    for name in "${names[@]}"; do
        [[ -n "$name" ]] && echo "-only-testing:$target/${name#"$target"/}"
    done
elif [[ -n "${SHARD:-}" ]]; then
    found=0
    while read -r shard name _; do
        [[ -z "$shard" || "$shard" == \#* ]] && continue
        if [[ "$shard" == "$SHARD" ]]; then
            echo "-only-testing:$target/$name"
            found=1
        fi
    done < "$shards"
    if [[ $found -eq 0 ]]; then
        echo "ui-test-args: no tests in shard $SHARD of $shards" >&2
        exit 1
    fi
else
    echo "-only-testing:$target"
fi
