#!/bin/zsh
# Remakes the pictures in the help (Resources/Help/images) from a real StepGuide window.
# Add --welcome-only to retake just the welcome window.
# Windows appear on screen for about half a minute; leave the Mac alone until it finishes.
# Opened with `open` so StepGuide's own Screen Recording permission applies.
set -euo pipefail
cd "${0:A:h}/.."
scripts/build-app.sh
# ApplePersistenceIgnoreState: don't reopen the documents you had open.
# hotKey*: show the standard ⌘⇧4 shortcut, whatever yours is (read-only; your setting is kept).
# pdf*, export*: show the standard PDF settings, header and footer instead of yours ('<>' is
# empty data, which means the defaults).
# styleDefaults and the line's other settings: show the standard annotation styles, not yours.
open -n -W build/StepGuide.app --args -ApplePersistenceIgnoreState YES \
  -hotKeyCode 21 -hotKeyModifiers 768 -hotKeyCharacter 4 \
  -pdfHeaderFooter '<>' -pdfHeaderFooterIcon '<>' -pdfLandscape NO \
  -pdfKeepStepsTogether YES \
  -styleDefaults '<>' -presets '<>' -spotlightStyle '<>' -spotlightDimming 5 -magnifierStyle '<>' \
  -showWelcomeAtLaunch YES \
  --help-screenshots "$PWD/Resources/Help/images" "$@"
scripts/build-app.sh >/dev/null   # Copy the new pictures into the app.
ls Resources/Help/images
