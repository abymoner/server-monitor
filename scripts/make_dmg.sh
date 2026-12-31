#!/bin/bash
# Package build/ServerMonitor.app into a drag-install .dmg (no extra dependencies).
# Layout: ServerMonitor.app + an "Applications" symlink, so users can drag the
# app onto the Applications icon to install. Uses hdiutil + codesign only.
set -euo pipefail
cd "$(dirname "$0")/.."

APP="build/ServerMonitor.app"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist" 2>/dev/null || echo 1.0.0)"
DMG="build/ServerMonitor-$VERSION.dmg"
STAGING="$(mktemp -d)"
DMG_ROOT="dmgroot"
MOUNTED=""

cleanup() {
  if [ -n "$MOUNTED" ]; then
    hdiutil detach "$MOUNTED" -quiet || true
  fi
  rm -rf "$STAGING"
}
trap cleanup EXIT

echo "Packaging ${DMG}…"
mkdir -p "$STAGING/$DMG_ROOT"
cp -R "$APP" "$STAGING/$DMG_ROOT/"
ln -s /Applications "$STAGING/$DMG_ROOT/Applications"

# Strip macOS metadata (extended attributes/ACLs) so nothing leaks into the DMG.
xattr -cr "$STAGING" 2>/dev/null || true

hdiutil create \
  -volname "ServerMonitor $VERSION" \
  -srcfolder "$STAGING/$DMG_ROOT" \
  -ov -format UDZO \
  "$DMG" >/dev/null

# Ad-hoc sign the DMG itself (the app inside is already signed by build.sh).
codesign --force --sign - "$DMG" >/dev/null 2>&1 || true

# Verify the image mounts and carries the expected layout.
ATTACH_OUT="$(hdiutil attach "$DMG" -nobrowse -plist 2>/dev/null)"
[ -n "$ATTACH_OUT" ] || { echo "ERROR: hdiutil attach produced no output" >&2; exit 1; }
MOUNTED="$(printf '%s\n' "$ATTACH_OUT" | sed -n 's/.*<string>\(\/Volumes\/[^<]*\)<\/string>.*/\1/p' | head -1)"
[ -n "$MOUNTED" ] || { echo "ERROR: could not find mount point in hdiutil attach output" >&2; exit 1; }
[ -d "$MOUNTED/ServerMonitor.app" ] || { echo "ERROR: DMG does not contain ServerMonitor.app" >&2; exit 1; }
[ -L "$MOUNTED/Applications" ] || { echo "ERROR: DMG is missing the Applications symlink" >&2; exit 1; }
hdiutil detach "$MOUNTED" -quiet
MOUNTED=""

echo "Wrote $DMG ($(du -h "$DMG" | cut -f1))"
