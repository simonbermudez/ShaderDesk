#!/bin/bash
# Build ShaderDesk with SwiftPM and assemble ShaderDesk.app.
# Usage: Scripts/build-app.sh [debug|release] [--run]
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG="${1:-debug}"
APP="build/ShaderDesk.app"

swift build -c "$CONFIG"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp ".build/$CONFIG/ShaderDesk" "$APP/Contents/MacOS/ShaderDesk"

# Bundle the screensaver so the app can install it (best-effort; skip if unbuilt).
if [ -d "build/ShaderDeskSaver.saver" ]; then
    cp -R "build/ShaderDeskSaver.saver" "$APP/Contents/Resources/"
fi

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key>         <string>com.shaderdesk.app</string>
    <key>CFBundleName</key>               <string>ShaderDesk</string>
    <key>CFBundleDisplayName</key>        <string>ShaderDesk</string>
    <key>CFBundleExecutable</key>         <string>ShaderDesk</string>
    <key>CFBundlePackageType</key>        <string>APPL</string>
    <key>CFBundleShortVersionString</key> <string>0.1.0</string>
    <key>CFBundleVersion</key>            <string>1</string>
    <key>LSMinimumSystemVersion</key>     <string>15.0</string>
    <key>NSPrincipalClass</key>           <string>NSApplication</string>
    <key>NSHighResolutionCapable</key>    <true/>
</dict>
</plist>
PLIST

codesign --force --sign - "$APP"
echo "Built $APP"

if [[ "${2:-}" == "--run" ]]; then
    open "$APP"
fi
