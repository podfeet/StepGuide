#!/bin/zsh
# Remakes the pictures in the help (Resources/Help/images) from a real StepGuide window.
# Windows appear on screen for about half a minute; leave the Mac alone until it finishes.
# Opened with `open` so StepGuide's own Screen Recording permission applies.
set -euo pipefail
cd "${0:A:h}/.."
scripts/build-app.sh
# ApplePersistenceIgnoreState: don't reopen the documents you had open.
# hotKey*: show the standard ⌘⇧4 shortcut, whatever yours is (read-only; your setting is kept).
open -n -W build/StepGuide.app --args -ApplePersistenceIgnoreState YES \
  -hotKeyCode 21 -hotKeyModifiers 768 -hotKeyCharacter 4 \
  --help-screenshots "$PWD/Resources/Help/images"
scripts/build-app.sh >/dev/null   # Copy the new pictures into the app.
ls Resources/Help/images
