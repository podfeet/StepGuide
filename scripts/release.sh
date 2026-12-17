#!/bin/zsh
# Builds StepGuide signed with your Developer ID, has Apple notarize it, and staples the
# ticket, so the app opens on any Mac without a warning. Makes build/StepGuide-<version>.dmg:
# a signed, notarized disk image with the app and a link to Applications.
#
# Once per Mac, store your notarization login in the keychain (you type the app-specific
# password yourself; it never goes in this repository):
#   xcrun notarytool store-credentials StepGuide --apple-id <your Apple ID> --team-id <team ID>
set -euo pipefail
cd "${0:A:h}/.."
PROFILE="${STEPGUIDE_NOTARY_PROFILE:-StepGuide}"

if ! security find-identity -v -p codesigning | grep -q '"Developer ID Application: '; then
  echo "No Developer ID Application certificate in the keychain." >&2
  echo "See \"Signing and Notarizing.md\" for how to make or import one." >&2
  exit 1
fi

STEPGUIDE_TIMESTAMP=1 scripts/build-app.sh release
APP=build/StepGuide.app
codesign --verify --strict --deep "$APP"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")"
IDENTITY="$(codesign -dvv "$APP" 2>&1 | sed -n 's/^Authority=\(Developer ID Application: .*\)$/\1/p' | head -1)"
ZIP="build/StepGuide-notarize.zip"
DMG="build/StepGuide-$VERSION.dmg"

# 1. Notarize the app itself and staple its ticket, so it opens without a warning even after
#    it's copied out of the disk image, and even offline.
echo "Sending the app to Apple for notarization (usually a few minutes)..."
rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"
xcrun notarytool submit "$ZIP" --keychain-profile "$PROFILE" --wait
rm -f "$ZIP"
xcrun stapler staple "$APP"
xcrun stapler validate "$APP"
spctl --assess --type execute --verbose "$APP"

# 2. Put it in a disk image with a link to Applications, so people drag it across.
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
ditto "$APP" "$STAGE/StepGuide.app"
ln -s /Applications "$STAGE/Applications"
rm -f "$DMG"
hdiutil create -volname "StepGuide $VERSION" -srcfolder "$STAGE" -ov -format UDZO "$DMG" >/dev/null

# 3. Sign and notarize the disk image too, so opening it shows no warning.
codesign --force --sign "$IDENTITY" --timestamp "$DMG"
echo "Sending the disk image to Apple for notarization..."
xcrun notarytool submit "$DMG" --keychain-profile "$PROFILE" --wait
xcrun stapler staple "$DMG"
xcrun stapler validate "$DMG"
spctl --assess --type open --context context:primary-signature --verbose "$DMG"
echo "Ready to share: $DMG"
