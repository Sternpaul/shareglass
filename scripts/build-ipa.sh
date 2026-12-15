#!/usr/bin/env bash
# Builds an unsigned IPA for sideloading (SideStore signs it on the phone).
# Usage: scripts/build-ipa.sh <marketing-version> <build-number>
set -euo pipefail
VERSION="${1:-0.1.0}"
BUILD="${2:-1}"

cd "$(dirname "$0")/.."
rm -rf build/Shareglass.xcarchive build/ipa build/Shareglass.ipa

pretty() { if command -v xcbeautify >/dev/null; then xcbeautify --renderer github-actions; else cat; fi; }

xcodebuild archive \
  -project Shareglass.xcodeproj \
  -scheme Shareglass \
  -configuration Release \
  -destination 'generic/platform=iOS' \
  -archivePath build/Shareglass.xcarchive \
  -clonedSourcePackagesDirPath build/spm \
  MARKETING_VERSION="$VERSION" \
  CURRENT_PROJECT_VERSION="$BUILD" \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  | pretty

APP="build/Shareglass.xcarchive/Products/Applications/Shareglass.app"
test -d "$APP" || { echo "Archive has no app at $APP" >&2; exit 1; }

# Every @rpath framework the app links must be inside the app, or it crashes at launch.
# (Simulator tests can't catch this: Xcode finds frameworks in DerivedData there.)
MISSING=0
for lib in $(otool -L "$APP/Shareglass" | awk '/@rpath\/.*\.framework/ {print $1}'); do
  NAME=$(echo "$lib" | sed -E 's|@rpath/([^/]+\.framework)/.*|\1|')
  if [[ -d "$APP/Frameworks/$NAME" ]]; then
    echo "embedded: $NAME"
  else
    echo "MISSING from app: $NAME (linked as $lib)" >&2
    MISSING=1
  fi
done
[[ $MISSING == 0 ]] || exit 1

mkdir -p build/ipa/Payload
cp -R "$APP" build/ipa/Payload/
(cd build/ipa && zip -qry ../Shareglass.ipa Payload)

ls -lh build/Shareglass.ipa
