#!/bin/zsh
# Builds StepGuide signed with your Developer ID, has Apple notarize it, and staples the
# ticket, so the app opens on any Mac without a warning. Makes build/StepGuide-<version>.zip.
#
# Once per Mac, store your notarization login in the keychain (you type the app-specific
# password yourself; it never goes in this repository):
#   xcrun notarytool store-credentials StepGuide --apple-id <your Apple ID> --team-id <team ID>
set -euo pipefail
cd "${0:A:h}/.."
PROFILE="${STEPGUIDE_NOTARY_PROFILE:-StepGuide}"

if ! security find-identity -v -p codesigning | grep -q '"Developer ID Application: '; then
  echo "No Developer ID Application certificate in the keychain." >&2
  echo "Make one in Xcode > Settings > Accounts > Manage Certificates." >&2
  exit 1
fi

STEPGUIDE_TIMESTAMP=1 scripts/build-app.sh release
APP=build/StepGuide.app
codesign --verify --strict --deep "$APP"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")"
ZIP="build/StepGuide-$VERSION.zip"

echo "Sending to Apple for notarization (usually a few minutes)..."
rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"
xcrun notarytool submit "$ZIP" --keychain-profile "$PROFILE" --wait

xcrun stapler staple "$APP"
xcrun stapler validate "$APP"
spctl --assess --type execute --verbose "$APP"

# Zip again so the copy you share carries the stapled ticket.
rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"
echo "Ready to share: $ZIP"
