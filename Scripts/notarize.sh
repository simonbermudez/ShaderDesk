#!/bin/bash
# Notarize and staple a release build. Requires a Developer ID identity and a
# notarytool keychain profile (one-time setup shown below). Not runnable
# without Apple Developer credentials.
#
# One-time credential setup:
#   xcrun notarytool store-credentials ShaderDeskNotary \
#       --apple-id "you@example.com" --team-id TEAMID --password APP_SPECIFIC_PW
#
# Then:  Scripts/notarize.sh build/ShaderDesk-0.1.0.dmg
set -euo pipefail

DMG="${1:?usage: notarize.sh <path-to-dmg>}"
PROFILE="${NOTARY_PROFILE:-ShaderDeskNotary}"

echo "Submitting $DMG to Apple notary service…"
xcrun notarytool submit "$DMG" --keychain-profile "$PROFILE" --wait

echo "Stapling ticket…"
xcrun stapler staple "$DMG"
xcrun stapler validate "$DMG"

echo "Done. Verify with:  spctl -a -vv -t open --context context:primary-signature \"$DMG\""
