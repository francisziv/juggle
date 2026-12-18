#!/bin/bash
# Builds what a release offers: Juggle.app, signed (and notarised) when the keys for that are here, as a
# disk image to download and a zip for Sparkle's updates. Without any keys it still builds everything,
# signed for this Mac only ("ad hoc"): fine for trying the release out, never to be published as the real
# download (.github/workflows/release.yml keeps such a build to a draft). docs/RELEASING.md has the details.
#
# Usage: bash scripts/release.sh <version, e.g. 1.2.0>     → dist/
#
# Read from the environment, all optional:
#   DEVELOPER_ID_APPLICATION   a signing identity in the keychain, "Developer ID Application: Name (TEAMID)"
#   NOTARY_KEY_ID, NOTARY_ISSUER_ID, NOTARY_KEY_PATH
#                              an App Store Connect API key (its .p8 file), to notarise; needs the Developer ID
#   SPARKLE_FEED_URL, SPARKLE_PUBLIC_KEY
#                              written into the app (scripts/bundle.sh): with both, it looks for updates there
#   SPARKLE_PRIVATE_KEY        the key updates are signed with (Sparkle's generate_keys): with it, the zip is
#                              signed and dist/appcast.xml written, its download links under
#   SPARKLE_DOWNLOAD_PREFIX    the address the release's files are downloaded from (ends with "/")
#   SPARKLE_TOOLS              where Sparkle's bin/generate_appcast is (default: the copy Swift Package Manager
#                              downloaded with the framework, so always the same version)
#   JUGGLE_BUILD               the build number updates are compared by (default: the commit count)
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION="${1:?Usage: bash scripts/release.sh <version, e.g. 1.2.0>}"
VERSION="${VERSION#v}"
DIST="dist"
APP="$DIST/Juggle.app"
ZIP="$DIST/Juggle-$VERSION.zip"
DMG="$DIST/Juggle-$VERSION.dmg"
IDENTITY="${DEVELOPER_ID_APPLICATION:-}"

notary_ready() {
  [ -n "$IDENTITY" ] && [ -n "${NOTARY_KEY_ID:-}" ] && [ -n "${NOTARY_ISSUER_ID:-}" ] && [ -n "${NOTARY_KEY_PATH:-}" ]
}

notarise() {
  xcrun notarytool submit "$1" --key "$NOTARY_KEY_PATH" --key-id "$NOTARY_KEY_ID" --issuer "$NOTARY_ISSUER_ID" --wait
}

echo "== Building Juggle $VERSION"
mkdir -p "$DIST"
rm -rf "$APP" "$ZIP" "$DMG" "$DIST/appcast.xml" "$DIST/juggle.rb"
JUGGLE_VERSION="$VERSION" JUGGLE_UNIVERSAL=1 bash scripts/bundle.sh "$APP"

if [ -n "$IDENTITY" ]; then
  echo "== Signing with $IDENTITY"
  # From the inside out, each with the hardened runtime and a timestamp (notarisation needs both).
  sign() { codesign --force --timestamp --options runtime --sign "$IDENTITY" "$@"; }
  FRAMEWORK="$APP/Contents/Frameworks/Sparkle.framework"
  sign "$FRAMEWORK/Versions/B/Autoupdate"
  sign "$FRAMEWORK/Versions/B/Updater.app"
  sign "$FRAMEWORK"
  sign --entitlements packaging/Juggle.entitlements "$APP"
else
  echo "== No DEVELOPER_ID_APPLICATION: the app stays signed for this Mac only (ad hoc)"
fi
codesign --verify --deep --strict "$APP"

if notary_ready; then
  echo "== Notarising the app"
  ditto -c -k --sequesterRsrc --keepParent "$APP" "$DIST/notarise.zip"
  notarise "$DIST/notarise.zip"
  rm -f "$DIST/notarise.zip"
  xcrun stapler staple "$APP"
elif [ -n "$IDENTITY" ]; then
  echo "== No notary key: signed but not notarised (Gatekeeper will refuse to open it)"
fi

echo "== Zip for Sparkle"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$ZIP"

echo "== Disk image"
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
ditto "$APP" "$STAGE/Juggle.app"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "Juggle" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DMG" >/dev/null
if [ -n "$IDENTITY" ]; then
  codesign --force --timestamp --sign "$IDENTITY" "$DMG"
fi
if notary_ready; then
  echo "== Notarising the disk image"
  notarise "$DMG"
  xcrun stapler staple "$DMG"
fi

if [ -n "${SPARKLE_PRIVATE_KEY:-}" ]; then
  echo "== Signing the update and writing the appcast"
  TOOLS="${SPARKLE_TOOLS:-.build/artifacts/sparkle/Sparkle}"
  FEED="$(mktemp -d)"
  cp "$ZIP" "$FEED/"
  # (The key goes in on standard input, never on the command line.)
  printf '%s' "$SPARKLE_PRIVATE_KEY" | "$TOOLS/bin/generate_appcast" --ed-key-file - \
    --download-url-prefix "${SPARKLE_DOWNLOAD_PREFIX:?SPARKLE_DOWNLOAD_PREFIX is needed to write the appcast}" \
    -o "$DIST/appcast.xml" "$FEED"
  rm -rf "$FEED"
fi

echo "== Homebrew cask"
SHA="$(shasum -a 256 "$DMG" | cut -d' ' -f1)"
sed -e "s/^  version \".*\"/  version \"$VERSION\"/" -e "s/^  sha256 .*/  sha256 \"$SHA\"/" \
  packaging/homebrew/juggle.rb > "$DIST/juggle.rb"

SIGNED="no"
[ -n "$IDENTITY" ] && SIGNED="yes"
NOTARISED="no"
notary_ready && NOTARISED="yes"
echo
echo "Built in $DIST/ (Developer ID: $SIGNED, notarised: $NOTARISED):"
ls -1 "$DIST"
