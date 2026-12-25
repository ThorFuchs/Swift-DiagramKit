#!/usr/bin/env bash
# Resolves one client fresh, checks the graph SwiftPM resolved, then builds and tests it.
#   Integration/verify.sh contract   # DiagramKit alone: no other package may be in the graph
#   Integration/verify.sh styles     # with released Swift-Styles, Swift-Typography, Swift-Fonts
# Writes Integration/results/<platform>-<client>/ (not checked in). Needs swift and python3; `styles`
# on Linux also needs pkg-config, libharfbuzz-dev and libfreetype-dev.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
client="${1:-}"
case "$client" in
  contract) package="$here/Contract" ;;
  styles) package="$here/Styles" ;;
  *) echo "usage: $0 contract|styles" >&2; exit 2 ;;
esac
out="$here/results/$(uname -s | tr '[:upper:]' '[:lower:]')-$(uname -m)-$client"
scratch="$(mktemp -d)"; cache="$(mktemp -d)"
trap 'rm -rf "$scratch" "$cache"' EXIT
rm -rf "$out" "$package/Package.resolved"; mkdir -p "$out"
spm=(--package-path "$package" --scratch-path "$scratch" --cache-path "$cache" --disable-dependency-cache)
# On failure the log is all there is to go by, so print it.
run() { local log="$out/$1.log"; shift; "$@" > "$log" 2>&1 || { tail -n 60 "$log"; exit 1; }; }

swift --version > "$out/toolchain.txt" 2>&1
run resolve swift package "${spm[@]}" resolve
swift package "${spm[@]}" show-dependencies --format json > "$out/dependencies.json"
[ ! -e "$package/Package.resolved" ] || cp "$package/Package.resolved" "$out/"
python3 -I - "$client" "$out" <<'PY'
import json, os, sys
client, out = sys.argv[1:3]
root = json.load(open(f"{out}/dependencies.json"))
found, kit = {}, []
def walk(node):
    for d in node["dependencies"]:
        found.setdefault(d["identity"], d["version"])
        if d["name"] == "Swift-DiagramKit": kit.append(d)
        walk(d)
walk(root)
problems = []
if not kit or any(k["dependencies"] for k in kit):
    problems.append("DiagramKit must be in the graph without dependencies")
if client == "contract":
    if len(found) != 1: problems.append(f"packages besides DiagramKit: {sorted(found)}")
    if os.path.exists(f"{out}/Package.resolved"): problems.append("SwiftPM pinned a remote package")
else:
    # The first releases that fit together. Newer ones below 1.0 are welcome: the build and the tests judge them.
    minimums = {"swift-styles": (0, 3), "swift-color": (0, 2), "swift-typography": (0, 3), "swift-fonts": (0, 3)}
    for name, minimum in minimums.items():
        parts = found.get(name, "").split(".")
        if len(parts) != 3 or not all(p.isdigit() for p in parts) or tuple(map(int, parts)) < minimum:
            problems.append(f"{name} is {found.get(name)}, not a release from {minimum[0]}.{minimum[1]} on")
    if "swift-designtokens" in found: problems.append("a second DesignTokens provider: swift-designtokens")
for name, version in sorted(found.items()): print(f"{name} {version}")
if problems: sys.exit("FAIL: " + "; ".join(problems))
PY
run build swift build "${spm[@]}" --build-tests --jobs "${JOBS:-2}"
run test swift test "${spm[@]}" --skip-build
grep -E "Test run with" "$out/test.log" | tee "$out/summary.txt"
