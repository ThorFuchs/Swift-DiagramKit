#!/usr/bin/env bash
# Fails if the public API of DiagramKit or DiagramKitWeb breaks against a release tag
# (default: the latest tag before HEAD). Needs the tags, so a full clone.
set -euo pipefail
cd "$(dirname "$0")/.."
tag="${1:-$(git describe --tags --abbrev=0)}"
echo "Public API against $tag"
swift package diagnose-api-breaking-changes "$tag" --products DiagramKit --products DiagramKitWeb
