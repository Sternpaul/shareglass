#!/usr/bin/env bash
# Writes build/sidestore-source.json for a release.
# Usage: scripts/make-source.sh <version> <build-number> <owner/repo>
set -euo pipefail
VERSION="$1"; BUILD="$2"; REPO="$3"
cd "$(dirname "$0")/.."

IPA=build/Shareglass.ipa
SIZE=$(wc -c < "$IPA" | tr -d ' ')

jq -n \
  --arg version "$VERSION" \
  --arg build "$BUILD" \
  --arg date "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
  --arg download "https://github.com/$REPO/releases/download/v$VERSION/Shareglass.ipa" \
  --arg icon "https://raw.githubusercontent.com/$REPO/main/sidestore/icon.png" \
  --arg owner "${REPO%%/*}" \
  --argjson size "$SIZE" \
  --slurpfile base sidestore/source.base.json \
  '$base[0]
   | .apps[0].developerName = $owner
   | .apps[0].iconURL = $icon
   | .apps[0].versions = [{
       version: $version, buildVersion: $build, date: $date,
       downloadURL: $download, size: $size, minOSVersion: "17.0",
       localizedDescription: "Version \($version)"
     }]' > build/sidestore-source.json

echo "Wrote build/sidestore-source.json"
