#!/bin/bash
# Build a signed, release ShaderDesk.app and a distributable DMG.
#
#   Scripts/release.sh                     # ad-hoc signed (local testing)
#   SIGN_ID="Developer ID Application: You (TEAMID)" Scripts/release.sh
#
# A universal (arm64 + x86_64) binary requires a full Xcode toolchain
# (`swift build --arch arm64 --arch x86_64`, which needs xcbuild). With only
# Command Line Tools this produces a host-arch build and warns.
set -euo pipefail
cd "$(dirname "$0")/.."

APP="build/ShaderDesk.app"
SIGN_ID="${SIGN_ID:--}"                       # "-" = ad-hoc
ENTITLEMENTS="Resources/ShaderDesk.entitlements"
VERSION="$(sed -n 's/.*CFBundleShortVersionString.*<string>\(.*\)<\/string>.*/\1/p' Scripts/build-app.sh | head -1)"
VERSION="${VERSION:-0.1.0}"

# --- Build the screensaver, then the app bundle (bundles the .saver) ---
./Scripts/build-saver.sh

if swift build -c release --arch arm64 --arch x86_64 >/dev/null 2>&1; then
    echo "Built universal binary."
    BINARY=".build/apple/Products/Release/ShaderDesk"
else
    echo "WARNING: universal build unavailable (needs Xcode). Building host arch only."
    swift build -c release
    BINARY=".build/release/ShaderDesk"
fi

./Scripts/build-app.sh release >/dev/null
cp "$BINARY" "$APP/Contents/MacOS/ShaderDesk"
echo "Architectures: $(lipo -archs "$APP/Contents/MacOS/ShaderDesk")"

# --- Sign with Hardened Runtime (inside-out: nested code first) ---
if [ -d "$APP/Contents/Resources/ShaderDeskSaver.saver" ]; then
    codesign --force --options runtime --timestamp \
        --sign "$SIGN_ID" "$APP/Contents/Resources/ShaderDeskSaver.saver"
fi
codesign --force --options runtime --timestamp \
    --entitlements "$ENTITLEMENTS" \
    --sign "$SIGN_ID" "$APP"
codesign --verify --deep --strict --verbose=2 "$APP" || true

# --- DMG ---
DMG="build/ShaderDesk-$VERSION.dmg"
STAGING="build/dmg-staging"
rm -rf "$STAGING" "$DMG"
mkdir -p "$STAGING"
cp -R "$APP" "$STAGING/"
ln -s /Applications "$STAGING/Applications"
hdiutil create -volname "ShaderDesk" -srcfolder "$STAGING" -ov -format UDZO "$DMG" >/dev/null
rm -rf "$STAGING"
echo "Built $DMG"

echo
echo "Gatekeeper assessment (expected to fail for ad-hoc; passes once notarized):"
spctl -a -vv "$APP" 2>&1 || true
