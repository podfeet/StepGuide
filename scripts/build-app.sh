#!/bin/zsh
# Builds build/StepGuide.app from the Swift package. Usage: scripts/build-app.sh [debug|release]
set -euo pipefail
cd "${0:A:h}/.."
CONFIG="${1:-release}"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
swift build -c "$CONFIG"
BIN="$(swift build -c "$CONFIG" --show-bin-path)/StepGuide"
APP=build/StepGuide.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/StepGuide"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/StepGuide.icns "$APP/Contents/Resources/StepGuide.icns"
cp -R Resources/Help "$APP/Contents/Resources/Help"
xattr -cr "$APP"   # Extended attributes (such as on screenshots) block signing.
# Sign with a certificate that stays the same between builds, so macOS keeps the app's
# Screen Recording permission. Ad hoc signing (the fallback) changes with every build.
IDENTITY="${STEPGUIDE_SIGN_IDENTITY:-StepGuide Local Signing}"
if security find-identity -p codesigning | grep -q "\"$IDENTITY\""; then
  codesign --force --sign "$IDENTITY" "$APP" >/dev/null
  echo "Built $APP (signed with \"$IDENTITY\")"
else
  codesign --force --sign - "$APP" >/dev/null
  echo "Built $APP (signed ad hoc: Screen Recording permission resets after each build)"
fi
