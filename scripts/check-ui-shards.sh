#!/usr/bin/env bash
# Checks that scripts/ui-shards.txt covers every UI test exactly once, so a new test class can't be
# skipped by CI unnoticed, and names nothing that no longer exists. CI runs it before the shards; it
# fails on any gap.
#
# A line names a whole class, or one test as Class/testMethod.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
tests="$root/photo-swiper/photo-swiperUITests"
shards="$root/scripts/ui-shards.txt"

python3 -I - "$tests" "$shards" <<'EOF'
import pathlib, re, sys
from collections import Counter

tests_dir, shards_file = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])

# Every XCTestCase subclass and its test methods, from the sources.
classes = {}
for path in sorted(tests_dir.glob("*.swift")):
    current = None
    for line in path.read_text().splitlines():
        # XCTestCase, or the shared BristleUITestCase (UITestSupport.swift), which has no tests of its own.
        if m := re.match(r"\s*(?:final\s+)?class\s+(\w+)\s*:\s*(?:XCTestCase|BristleUITestCase)\b", line):
            current = m.group(1)
            classes.setdefault(current, set())
        elif current and (m := re.match(r"\s*func\s+(test\w*)\s*\(", line)):
            classes[current].add(m.group(1))

listed = []
for number, line in enumerate(shards_file.read_text().splitlines(), 1):
    parts = line.split("#", 1)[0].split()
    if not parts:
        continue
    if len(parts) != 2 or not parts[0].isdigit():
        sys.exit(f"{shards_file.name}:{number}: expected '<shard> <Class or Class/test>', got: {line}")
    listed.append(parts[1])

problems = []
for name, count in Counter(listed).items():
    if count > 1:
        problems.append(f"listed {count} times: {name}")

whole = {n for n in listed if "/" not in n}
single = {tuple(n.split("/", 1)) for n in listed if "/" in n}

for name in whole:
    if name not in classes:
        problems.append(f"no such UI test class: {name}")
for cls, test in single:
    if cls not in classes or test not in classes[cls]:
        problems.append(f"no such UI test: {cls}/{test}")
    elif cls in whole:
        problems.append(f"listed both as a class and singly: {cls}/{test}")

for cls, methods in sorted(classes.items()):
    if cls in whole or not methods:
        continue
    missing = sorted(m for m in methods if (cls, m) not in single)
    for m in missing:
        problems.append(f"not in any shard: {cls}/{m}" if any(c == cls for c, _ in single) else f"not in any shard: {cls}")
        if not any(c == cls for c, _ in single):
            break

if problems:
    print(f"{shards_file.name} doesn't match the UI tests:", file=sys.stderr)
    for p in problems:
        print(f"  - {p}", file=sys.stderr)
    sys.exit(1)
total = sum(len(m) for m in classes.values())
print(f"{shards_file.name}: all {total} UI tests in {sum(1 for m in classes.values() if m)} classes are in a shard")
EOF
