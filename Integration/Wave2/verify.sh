#!/usr/bin/env bash
# Fresh, isolated resolution of the DiagramKit Wave 2 client, with a record of what
# SwiftPM actually resolved, fetched and built. Usage:
#   ./verify.sh                          # candidate tuple (root revision pins)
#   WAVE2_VARIANT=baseline ./verify.sh   # this checkout on its declared ranges
# Writes results/<platform>-<variant>/: toolchain, Package.resolved, resolution.md
# (identity → revision, duplicate packages and modules, tools versions), checkouts,
# build and test logs. Needs swift on PATH. JOBS sets the build parallelism.
set -euo pipefail
cd "$(dirname "$0")"
variant="${WAVE2_VARIANT:-candidate}"
export WAVE2_VARIANT="$variant"
platform="$(uname -s | tr '[:upper:]' '[:lower:]')-$(uname -m)"
out="results/$platform-$variant"
scratch="$(mktemp -d)"
cache="$(mktemp -d)"
rm -rf "$out"; mkdir -p "$out"
trap 'rm -rf "$scratch" "$cache"' EXIT
swift --version > "$out/toolchain.txt" 2>&1
{
  echo "client: $(git rev-parse HEAD)"
  echo "DiagramKit library vs tag 0.3.1: $(git diff --quiet 0.3.1 -- ../../Sources ../../Package.swift && echo identical || git diff --stat 0.3.1 -- ../../Sources ../../Package.swift | tail -1)"
} > "$out/diagramkit.txt" 2>&1 || true
rm -f Package.resolved
spm=(--scratch-path "$scratch" --cache-path "$cache" --disable-dependency-cache)
swift package "${spm[@]}" resolve > "$out/resolve.log" 2>&1
# SwiftPM writes no Package.resolved for a graph without remote packages.
[ -e Package.resolved ] || echo '{ "pins": [], "version": 2 }' > Package.resolved
cp Package.resolved "$out/Package.resolved"
swift package "${spm[@]}" show-dependencies --format json > "$out/dependencies.json"
mkdir -p "$scratch/checkouts"
ls "$scratch/checkouts" | sort > "$out/checkouts.txt"
ls "$scratch/artifacts" 2>/dev/null | sort > "$out/artifacts.txt" || true
python3 -I - "$out" "$scratch" "$variant" <<'PY'
import json, sys, os, re, collections
out, scratch, variant = sys.argv[1:4]
pins = json.load(open(f"{out}/Package.resolved"))["pins"]
rows = sorted((p["identity"], p["state"].get("version") or "-", p["state"]["revision"]) for p in pins)
expected = {
    "swift-fonts": "4173189ef95056d3b37779f17cb385736a3fc991",
    "swift-typography": "119a54f6582539db2d00733ba2d2c924aabbff6d",
    "swift-color": "ecd39842dc2a859a720fcafe2ed3c910b4c0d585",   # 0.1.1
    "swift-designtokens": "219b5643d31b863bd5968ae2c147f9481a11013c",
}
problems = []
by_id = {r[0]: r for r in rows}
if variant == "candidate":
    for identity, revision in expected.items():
        if by_id.get(identity, (None, None, None))[2] != revision:
            problems.append(f"{identity} resolved {by_id.get(identity)} instead of {revision}")
names = collections.Counter(p["location"].rstrip("/").lower().removesuffix(".git").split("/")[-1] for p in pins)
problems += [f"package {n} appears {c} times" for n, c in names.items() if c > 1]
modules = collections.defaultdict(set)
manifests = {"swift-diagramkit (path ../..)": "../../Package.swift"}
manifests.update({pkg: os.path.join(scratch, "checkouts", pkg, "Package.swift") for pkg in os.listdir(f"{scratch}/checkouts")})
tools_rows = []
for pkg, manifest in sorted(manifests.items()):
    if not os.path.exists(manifest): continue
    text = open(manifest).read()
    tools = re.search(r"swift-tools-version:\s*([0-9.]+)", text)
    plat = re.search(r"platforms:\s*\[([^\]]*)\]", text)
    for m in re.finditer(r"\.(?:target|systemLibrary|binaryTarget|executableTarget|macro)\(\s*name:\s*\"([^\"]+)\"", text):
        modules[m.group(1)].add(pkg)
    tools_rows.append(f"| {pkg} | {tools.group(1) if tools else '?'} | {plat.group(1).strip() if plat else '-'} |")
dups = {m: sorted(p) for m, p in modules.items() if len(p) > 1}
problems += [f"module {m} declared by {p}" for m, p in dups.items()]
floor = max((r.split('|')[2].strip() for r in tools_rows), key=lambda v: tuple(map(int, v.split('.'))) if v != '?' else (0,))
with open(f"{out}/resolution.md", "w") as f:
    f.write(f"Variant: {variant}\n\n| identity | version | revision |\n|---|---|---|\n")
    for r in rows: f.write(f"| {r[0]} | {r[1]} | `{r[2]}` |\n")
    f.write("\n| manifest | swift-tools-version | platforms |\n|---|---|---|\n" + "\n".join(tools_rows) + "\n")
    f.write(f"\nHighest tools version in the graph: {floor}\n")
    f.write(f"Modules declared: {len(modules)}; duplicates: {dups or 'none'}\n")
    f.write("\nProblems: " + ("none" if not problems else "; ".join(problems)) + "\n")
print(open(f"{out}/resolution.md").read())
if problems: sys.exit("FAIL: " + "; ".join(problems))
PY
swift build "${spm[@]}" --build-tests -j "${JOBS:-2}" > "$out/build.log" 2>&1
swift test "${spm[@]}" --skip-build > "$out/test.log" 2>&1
grep -E "Test run with" "$out/test.log" | tee "$out/summary.txt"
