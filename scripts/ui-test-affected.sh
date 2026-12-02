#!/usr/bin/env bash
# Works out which UI test classes a change needs, from scripts/ui-test-map.txt, for `make test-ui-affected`.
#
#   scripts/ui-test-affected.sh [BASE]      # BASE defaults to origin/main; in a stack, pass the parent branch
#   FILES="photo-swiper/photo-swiper/Views/Session/PaywallView.swift" scripts/ui-test-affected.sh
#
# Prints each class and why it runs on stderr, and the classes, comma-separated, on stdout (ONLY=… for
# `make test-ui`). Prints nothing on stdout when no UI tests are needed. The diff covers committed,
# uncommitted and untracked files against the merge base with BASE.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
base=${1:-origin/main}
cd "$root"

if [[ -n "${FILES:-}" ]]; then
    # FILES="a.swift b.swift" asks about those paths instead of the diff, to see what a change would run.
    changed=$(tr ' ' '\n' <<< "$FILES")
else
    merge_base=$(git merge-base "$base" HEAD)
    changed=$( { git diff --name-only "$merge_base"; git ls-files --others --exclude-standard; } | sort -u)
fi

CHANGED="$changed" python3 -I - "$root/scripts/ui-test-map.txt" "$root/photo-swiper/photo-swiperUITests" <<'EOF'
import os, pathlib, re, sys

map_file, tests_dir = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
changed = [line for line in os.environ.get("CHANGED", "").splitlines() if line]
APP = "photo-swiper/photo-swiper/"
TESTS = "photo-swiper/photo-swiperUITests/"

def to_regex(glob):
    out = ""
    i = 0
    while i < len(glob):
        if glob.startswith("**", i):
            out += ".*"
            i += 2
        elif glob[i] == "*":
            out += "[^/]*"
            i += 1
        else:
            out += re.escape(glob[i])
            i += 1
    return re.compile(out + r"\Z")

sets, rules = {}, []
for number, raw in enumerate(map_file.read_text().splitlines(), 1):
    parts = raw.split("#", 1)[0].split()
    if not parts:
        continue
    if parts[0].startswith("@"):
        sets[parts[0]] = parts[1:]
    else:
        rules.append((parts[0], to_regex(parts[0]), parts[1:]))

def expand(names, seen=()):
    out = []
    for name in names:
        if name.startswith("@"):
            if name in seen or name not in sets:
                sys.exit(f"ui-test-map: unknown or circular set {name}")
            out += expand(sets[name], seen + (name,))
        else:
            out.append(name)
    return out

def classes_in(path):
    text = (pathlib.Path(path)).read_text() if pathlib.Path(path).exists() else ""
    return re.findall(r"class\s+(\w+)\s*:\s*(?:XCTestCase|BristleUITestCase)\b", text)

why = {}   # test name -> reasons
def add(names, reason):
    for name in names:
        why.setdefault(name, [])
        if reason not in why[name]:
            why[name].append(reason)

skipped = []
for path in changed:
    if path.startswith(TESTS):
        found = [c for c in classes_in(path) if c != "BristleUITestCase"]
        if path.endswith("UITestSupport.swift"):
            add(expand(["@wide"]), f"{path} (shared helpers)")
        elif found:
            add(found, f"{path} (the test file itself)")
        continue
    hits = [names for _, rx, names in rules if rx.match(path)]
    if hits:
        for names in hits:
            add(expand(names), path)
    elif path.startswith(APP):
        add(expand(["@smoke"]), f"{path} (not in the map, so the smoke set)")
    else:
        skipped.append(path)

# A whole class covers its single tests.
whole = {n for n in why if "/" not in n}
for name in [n for n in why if "/" in n and n.split("/")[0] in whole]:
    why[name.split("/")[0]] += [r for r in why.pop(name) if r not in why[name.split("/")[0]]]

if not why:
    print(f"No UI tests needed: {len(changed)} changed file(s), none of them app code or UI tests.", file=sys.stderr)
    sys.exit(0)
print("UI tests for this change:", file=sys.stderr)
for name in sorted(why):
    reasons = why[name]
    more = f" (+{len(reasons) - 2} more)" if len(reasons) > 2 else ""
    print(f"  {name:55s} <- {', '.join(reasons[:2])}{more}", file=sys.stderr)
if skipped:
    print(f"  ({len(skipped)} other changed file(s) need no UI tests)", file=sys.stderr)
print(",".join(sorted(why)))
EOF
