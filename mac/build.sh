#!/usr/bin/env bash
# ./build.sh             build for this Mac, install in /Applications and open it
# ./build.sh --release   build for Apple silicon and Intel, and make a DMG to share
#
# To sign and notarize a release, set these first (see docs/PUBLISHING.md):
#   SIGN_IDENTITY   for example "Developer ID Application: Your Name (TEAMID)"
#   NOTARY_PROFILE  a profile saved with: xcrun notarytool store-credentials
set -euo pipefail
cd "$(dirname "$0")"
source ./config.sh

RELEASE=no
case "${1:-}" in
  "") ;;
  --release) RELEASE=yes ;;
  *) echo "Usage: ./build.sh [--release]" >&2; exit 2 ;;
esac

if ! xcrun --find swift >/dev/null 2>&1; then
  echo "Apple's command line tools are needed. Finish the installer that opens, then run this again."
  xcode-select --install || true
  exit 1
fi
[ -f Resources/Connector.apk ] || { echo "Resources/Connector.apk is missing. Build it in ../android first." >&2; exit 1; }
./scripts/fetch-tools.sh

if [ "$RELEASE" = yes ]; then ARCHS=(arm64 x86_64); else ARCHS=("$(uname -m)"); fi
BINARIES=()
for arch in "${ARCHS[@]}"; do
  echo "==> Compiling for ${arch}..."
  swift build -c release --product AndroidMirroring --triple "$arch-apple-macosx13.0" --scratch-path ".build/$arch"
  BINARIES+=("$(swift build -c release --product AndroidMirroring --triple "$arch-apple-macosx13.0" --scratch-path ".build/$arch" --show-bin-path)/AndroidMirroring")
done

APP="build/$APP_NAME.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Helpers" "$APP/Contents/Resources"
lipo -create "${BINARIES[@]}" -output "$APP/Contents/MacOS/AndroidMirroring"
install -m 755 .tools/adb "$APP/Contents/Helpers/adb"
cp .tools/scrcpy-server .tools/scrcpy-LICENSE.txt Resources/AppIcon.icns Resources/Connector.apk Licenses/THIRD_PARTY.txt "$APP/Contents/Resources/"
sed -e "s|@APP_NAME@|$APP_NAME|g" -e "s|@BUNDLE_ID@|$BUNDLE_ID|g" -e "s|@VERSION@|$VERSION|g" \
    -e "s|@BUILD_NUMBER@|$BUILD_NUMBER|g" -e "s|@COPYRIGHT@|$COPYRIGHT|g" Resources/Info.plist > "$APP/Contents/Info.plist"
plutil -lint -s "$APP/Contents/Info.plist"
xattr -cr "$APP"

# Sign from the inside out. Without an identity the app is signed for use on this Mac only.
if [ -n "${SIGN_IDENTITY:-}" ]; then
  SIGN=(codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY")
else
  SIGN=(codesign --force --sign -)
fi
"${SIGN[@]}" "$APP/Contents/Helpers/adb"
"${SIGN[@]}" "$APP"
codesign --verify --strict "$APP"

if [ "$RELEASE" = no ]; then
  osascript -e "tell application id \"$BUNDLE_ID\" to quit" >/dev/null 2>&1 || true
  TARGET="/Applications/$APP_NAME.app"
  rm -rf "$TARGET"
  ditto "$APP" "$TARGET"
  echo "Done: Installed $TARGET"
  open "$TARGET"
  exit 0
fi

notarize() {
  echo "==> Notarizing ${1}..."
  xcrun notarytool submit "$1" --keychain-profile "$NOTARY_PROFILE" --wait
}
if [ -n "${SIGN_IDENTITY:-}" ] && [ -n "${NOTARY_PROFILE:-}" ]; then
  ditto -c -k --keepParent "$APP" build/app.zip
  notarize build/app.zip
  rm build/app.zip
  xcrun stapler staple "$APP"
fi

DMG="build/${APP_NAME// /-}-$VERSION.dmg"
STAGE="$(mktemp -d)"
trap 'status=$?; rm -r "$STAGE"; exit $status' EXIT
ditto "$APP" "$STAGE/$APP_NAME.app"
ln -s /Applications "$STAGE/Applications"
rm -f "$DMG"
hdiutil create -volname "$APP_NAME" -srcfolder "$STAGE" -format UDZO -quiet "$DMG"
if [ -n "${SIGN_IDENTITY:-}" ]; then codesign --force --timestamp --sign "$SIGN_IDENTITY" "$DMG"; fi
if [ -n "${SIGN_IDENTITY:-}" ] && [ -n "${NOTARY_PROFILE:-}" ]; then
  notarize "$DMG"
  xcrun stapler staple "$DMG"
  echo "Done: Ready to share: $DMG"
else
  echo "Done: Built $DMG"
  echo "  It isn't notarized, so macOS will warn anyone else who opens it. See docs/PUBLISHING.md."
fi
