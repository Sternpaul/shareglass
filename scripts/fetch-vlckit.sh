#!/usr/bin/env bash
# Downloads MobileVLCKit (dynamic xcframework) into Vendor/. Idempotent.
set -euo pipefail

VERSION="3.7.5"
FILE="MobileVLCKit-3.7.5-a213fd11-6de05adc.tar.xz"
SHA256="a76f7a6cfcde4209b56f943e6e18400659d8a7a93ff482f8b1d059468d11e6be"
URL="https://download.videolan.org/pub/cocoapods/prod/${FILE}"

cd "$(dirname "$0")/.."
DEST="Vendor/MobileVLCKit.xcframework"
STAMP="Vendor/.vlckit-version"

if [[ -d "$DEST" && "$(cat "$STAMP" 2>/dev/null)" == "$VERSION" ]]; then
  echo "MobileVLCKit ${VERSION} already present."
  exit 0
fi

mkdir -p Vendor
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

echo "Downloading MobileVLCKit ${VERSION}..."
curl -fL --retry 3 -o "$TMP/vlckit.tar.xz" "$URL"

if command -v sha256sum >/dev/null; then
  ACTUAL="$(sha256sum "$TMP/vlckit.tar.xz" | cut -d' ' -f1)"
else
  ACTUAL="$(shasum -a 256 "$TMP/vlckit.tar.xz" | cut -d' ' -f1)"
fi
if [[ "$ACTUAL" != "$SHA256" ]]; then
  echo "Checksum mismatch: expected $SHA256, got $ACTUAL" >&2
  exit 1
fi

tar -xJf "$TMP/vlckit.tar.xz" -C "$TMP" "MobileVLCKit-binary/MobileVLCKit.xcframework"
rm -rf "$DEST"
mv "$TMP/MobileVLCKit-binary/MobileVLCKit.xcframework" "$DEST"
# Debug symbols are not needed in the app and add ~100 MB to the CI cache.
find "$DEST" -name dSYMs -type d -prune -exec rm -rf {} +
echo "$VERSION" > "$STAMP"
test -f "$DEST/Info.plist" || { echo "VLCKit extraction failed" >&2; exit 1; }
echo "MobileVLCKit ${VERSION} ready in ${DEST}"
