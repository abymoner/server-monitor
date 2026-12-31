#!/bin/bash
# Package build/ServerMonitor.app into a drag-install .dmg (no extra dependencies).
# Layout: ServerMonitor.app + an "Applications" symlink, so users can drag the
# app onto the Applications icon to install. Uses hdiutil + codesign only.
set -euo pipefail
cd "$(dirname "$0")/.."

APP="build/ServerMonitor.app"
APP_ICON="$APP/Contents/Resources/ServerMonitor.icns"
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

# Hidden volume icon so Finder shows the app icon on the mounted DMG.
if [ -f "$APP_ICON" ]; then
  cp "$APP_ICON" "$STAGING/$DMG_ROOT/.VolumeIcon.icns"
fi

# Strip macOS metadata (extended attributes/ACLs) so nothing leaks into the DMG.
xattr -cr "$STAGING" 2>/dev/null || true

# UDRW (read-write) is required for the custom volume icon: on read-only
# images SetFile -a C fails with error -61, so the container bit is never
# set and Finder keeps the generic disk icon. With UDRW the volume is
# writable, the bit is set, and the change persists into the .dmg on detach.
hdiutil create \
  -volname "ServerMonitor $VERSION" \
  -srcfolder "$STAGING/$DMG_ROOT" \
  -ov -format UDRW \
  "$DMG" >/dev/null

# Verify the image mounts and carries the expected layout.
ATTACH_OUT="$(hdiutil attach "$DMG" -nobrowse -plist 2>/dev/null)"
[ -n "$ATTACH_OUT" ] || { echo "ERROR: hdiutil attach produced no output" >&2; exit 1; }
MOUNTED="$(printf '%s\n' "$ATTACH_OUT" | sed -n 's/.*<string>\(\/Volumes\/[^<]*\)<\/string>.*/\1/p' | head -1)"
[ -n "$MOUNTED" ] || { echo "ERROR: could not find mount point in hdiutil attach output" >&2; exit 1; }
[ -d "$MOUNTED/ServerMonitor.app" ] || { echo "ERROR: DMG does not contain ServerMonitor.app" >&2; exit 1; }
[ -L "$MOUNTED/Applications" ] || { echo "ERROR: DMG is missing the Applications symlink" >&2; exit 1; }
[ -f "$MOUNTED/.VolumeIcon.icns" ] || { echo "ERROR: DMG is missing the .VolumeIcon.icns" >&2; exit 1; }

# Mark the volume root as a container so Finder reads .VolumeIcon.icns.
# SetFile ships with the Command Line Tools. On a UDRW image the container
# bit is persisted into the .dmg when the volume is detached, so the final
# image carries the custom icon. (This is why the image is UDRW, not UDZO:
# on read-only images SetFile fails with error -61 and Finder shows the
# generic disk icon.)
if ! command -v SetFile >/dev/null 2>&1; then
  echo "ERROR: SetFile not found (Command Line Tools) — the DMG would have no custom volume icon" >&2
  exit 1
fi
if ! SetFile -a C "$MOUNTED"; then
  echo "ERROR: SetFile -a C failed on the mounted volume — the DMG would have no custom volume icon" >&2
  exit 1
fi

hdiutil detach "$MOUNTED" -quiet
MOUNTED=""

# Ad-hoc sign the DMG itself (the app inside is already signed by build.sh).
# Done after detach so the signature covers the final committed image bytes
# (UDRW commits pending volume changes back into the .dmg on detach). The
# detach (and SetFile) leaves com.apple.FinderInfo/MACL/Provenance xattrs on
# the file, which codesign rejects ("resource fork, Finder information, or
# similar detritus not allowed") — strip them first.
xattr -c "$DMG" 2>/dev/null || true
if ! codesign --force --sign - "$DMG"; then
  echo "ERROR: codesign failed on the packaged DMG" >&2
  exit 1
fi

echo "Wrote $DMG ($(du -h "$DMG" | cut -f1))"
