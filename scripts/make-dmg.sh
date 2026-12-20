#!/bin/bash
# Makes a compressed disk image holding the app and a link to Applications, with StepGuide's
# icon on the mounted disk. Used by release.sh; can be run on its own to try the layout:
#   scripts/make-dmg.sh build/StepGuide.app 0.4 build/test.dmg
set -euo pipefail
APP="$1"; VERSION="$2"; DMG="$3"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
ICON="$ROOT/Resources/StepGuide.icns"

WORK="$(mktemp -d)"
cleanup() { [ -n "${MOUNT:-}" ] && hdiutil detach "$MOUNT" -quiet 2>/dev/null; rm -rf "$WORK"; }
trap cleanup EXIT
mkdir "$WORK/stage"
ditto "$APP" "$WORK/stage/StepGuide.app"
ln -s /Applications "$WORK/stage/Applications"
cp "$ICON" "$WORK/stage/.VolumeIcon.icns"

# A writable image first, so the disk can be marked as having a custom icon.
hdiutil create -volname "StepGuide $VERSION" -srcfolder "$WORK/stage" -ov -format UDRW "$WORK/rw.dmg" >/dev/null
MOUNT="$WORK/mnt"; mkdir "$MOUNT"
hdiutil attach "$WORK/rw.dmg" -nobrowse -noverify -noautoopen -mountpoint "$MOUNT" -quiet
# Finder flag "has custom icon" (0x0400 in the Finder info), the same as SetFile -a C.
xattr -wx com.apple.FinderInfo "0000000000000000040000000000000000000000000000000000000000000000" "$MOUNT"
hdiutil detach "$MOUNT" -quiet; MOUNT=""

rm -f "$DMG"
hdiutil convert "$WORK/rw.dmg" -format UDZO -o "$DMG" >/dev/null
