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
# The Swift package build records macOS 15 as the version the app was made with, so macOS would give
# it the older, flat design. Record the real one. (The app still opens on macOS 15.)
MIN="$(/usr/libexec/PlistBuddy -c 'Print LSMinimumSystemVersion' Resources/Info.plist)"
xcrun vtool -set-build-version macos "$MIN" "$(xcrun --sdk macosx --show-sdk-version)" -replace \
  -output "$APP/Contents/MacOS/StepGuide" "$BIN" 2>/dev/null
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/StepGuide.icns "$APP/Contents/Resources/StepGuide.icns"
cp -R Resources/Help "$APP/Contents/Resources/Help"
xattr -cr "$APP"   # Extended attributes (such as on screenshots) block signing.
# Sign with a certificate that stays the same between builds, so macOS keeps the app's
# Screen Recording permission. Ad hoc signing (the last fallback) changes with every build.
# Order: $STEPGUIDE_SIGN_IDENTITY, then a Developer ID Application certificate, then the
# local certificate from scripts/make-signing-cert.sh.
IDENTITIES="$(security find-identity -p codesigning)"
if [[ -n "${STEPGUIDE_SIGN_IDENTITY:-}" ]]; then
  IDENTITY="$STEPGUIDE_SIGN_IDENTITY"
else
  IDENTITY="$(print -r -- "$IDENTITIES" | grep -o '"Developer ID Application: [^"]*"' | head -1 | tr -d '"' || true)"
  [[ -n "$IDENTITY" ]] || IDENTITY="StepGuide Local Signing"
fi
if print -r -- "$IDENTITIES" | grep -qF "\"$IDENTITY\""; then
  FLAGS=(--force --sign "$IDENTITY")
  # Developer ID builds use the hardened runtime, which notarization requires.
  [[ "$IDENTITY" == "Developer ID Application:"* ]] && FLAGS+=(--options runtime)
  # scripts/release.sh asks for a secure timestamp, which notarization also requires.
  [[ -n "${STEPGUIDE_TIMESTAMP:-}" ]] && FLAGS+=(--timestamp)
  codesign "${FLAGS[@]}" "$APP" >/dev/null
  echo "Built $APP (signed with \"$IDENTITY\")"
else
  codesign --force --sign - "$APP" >/dev/null
  echo "Built $APP (signed ad hoc: Screen Recording permission resets after each build)"
fi
