#!/bin/bash
# Build ServerMonitor.app without full Xcode — only Command Line Tools (swiftc) required.
set -euo pipefail
cd "$(dirname "$0")"

ARCH="$(uname -m)"
APP_NAME="ServerMonitor"
APP="build/$APP_NAME.app"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

echo "Compiling ($ARCH, macOS 13 target)…"
swiftc -O \
  -target "${ARCH}-apple-macosx13.0" \
  Sources/*.swift \
  -o "$APP/Contents/MacOS/$APP_NAME"

# Bundle the server-type icons. The SVGs are rasterized to 32x32 PNGs at
# build time (menu rows draw a bitmap rep; an SVG-only NSImage can render
# blank), so only the PNGs ship in the bundle.
if [ -d resources ]; then
  swiftc -O scripts/make_icons.swift -o build/make_icons
  build/make_icons resources
  cp resources/*.png "$APP/Contents/Resources/"
fi

# App icon: rasterize server-svgrepo-com.svg → .icns (no Xcode needed).
if [ -f resources/server-svgrepo-com.svg ]; then
  swiftc -O scripts/make_icns.swift -o build/make_icns
  build/make_icns resources/server-svgrepo-com.svg build/ServerMonitor.iconset
  iconutil -c icns build/ServerMonitor.iconset -o "$APP/Contents/Resources/ServerMonitor.icns"
  rm -rf build/ServerMonitor.iconset
fi

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Server Monitor</string>
  <key>CFBundleDisplayName</key><string>Server Monitor</string>
  <key>CFBundleIdentifier</key><string>com.local.server-monitor</string>
  <key>CFBundleExecutable</key><string>ServerMonitor</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleIconFile</key><string>ServerMonitor</string>
  <key>CFBundleShortVersionString</key><string>1.0.0</string>
  <key>LSUIElement</key><true/>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

# Ad-hoc signature so Launch at Login (SMAppService) and macOS trust work.
codesign --force --sign - "$APP"

# Package the app into a drag-install .dmg (server-monitor-1.0.0.dmg).
bash scripts/make_dmg.sh

echo "Built $APP"
echo "Run:  open $APP"
echo "Test: $APP/Contents/MacOS/$APP_NAME --scan"