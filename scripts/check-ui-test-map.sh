#!/usr/bin/env bash
# Warns when a UI test class isn't named in scripts/ui-test-map.txt, so `make test-ui-affected` would never
# pick it. A warning, never a failure: CI still runs every class. `make lint` and CI's lint job run it.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"

python3 -I - "$root/scripts/ui-test-map.txt" "$root/photo-swiper/photo-swiperUITests" <<'EOF'
import os, pathlib, re, sys

map_file, tests_dir = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
named = set()
for raw in map_file.read_text().splitlines():
    for token in raw.split("#", 1)[0].split()[1:]:
        named.add(token.split("/")[0])

missing = []
for path in sorted(tests_dir.glob("*.swift")):
    text = path.read_text()
    for cls in re.findall(r"class\s+(\w+)\s*:\s*(?:XCTestCase|BristleUITestCase)\b", text):
        if re.search(r"func\s+test\w*\s*\(", text) and cls not in named:
            missing.append((cls, path.name))

if not missing:
    print(f"{map_file.name}: every UI test class is in the map")
    sys.exit(0)
annotate = os.environ.get("GITHUB_ACTIONS") == "true"
for cls, name in missing:
    message = f"{cls} ({name}) isn't in scripts/ui-test-map.txt, so test-ui-affected never runs it"
    print(f"::warning file=scripts/ui-test-map.txt::{message}" if annotate else f"warning: {message}")
EOF
