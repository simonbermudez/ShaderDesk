#!/bin/bash
# Build ShaderDeskSaver.saver — the classic screensaver bundle.
#
# It statically compiles SDCore + SDEngine sources alongside the saver view
# (NOT SDShaderCompiler: shaders are pre-translated to MSL by the app's
# SaverContentMirror, so the saver needs no glslang/SPIRV-Cross). The result
# runs inside macOS's sandboxed legacyScreenSaver host.
set -euo pipefail
cd "$(dirname "$0")/.."

SAVER="build/ShaderDeskSaver.saver"
CONTENTS="$SAVER/Contents"

rm -rf "$SAVER"
mkdir -p "$CONTENTS/MacOS" "$CONTENTS/Resources"

# Everything compiles as ONE module, so the intra-package `import SDCore` /
# `import SDEngine` lines must be stripped. Stage sources into a temp dir.
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
for f in Sources/SDCore/*.swift Sources/SDEngine/*.swift Saver/ShaderDeskSaverView.swift; do
    sed -E '/^import (SDCore|SDEngine)$/d' "$f" > "$STAGE/$(basename "$f")"
done

swiftc \
    -module-name ShaderDeskSaver \
    -O \
    -target arm64-apple-macos15 \
    -emit-executable \
    -Xlinker -bundle \
    -framework ScreenSaver -framework AppKit -framework Metal \
    -framework MetalKit -framework AVFoundation -framework WebKit \
    -o "$CONTENTS/MacOS/ShaderDeskSaver" \
    "$STAGE"/*.swift

cat > "$CONTENTS/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key>       <string>com.shaderdesk.saver</string>
    <key>CFBundleName</key>             <string>ShaderDesk</string>
    <key>CFBundleExecutable</key>       <string>ShaderDeskSaver</string>
    <key>CFBundlePackageType</key>      <string>BNDL</string>
    <key>CFBundleShortVersionString</key><string>0.1.0</string>
    <key>CFBundleVersion</key>          <string>1</string>
    <key>LSMinimumSystemVersion</key>   <string>15.0</string>
    <key>NSPrincipalClass</key>         <string>ShaderDeskSaverView</string>
</dict>
</plist>
PLIST

codesign --force --sign - "$SAVER" 2>/dev/null || true
echo "Built $SAVER"
echo "Install: cp -R $SAVER ~/Library/Screen\\ Savers/"
