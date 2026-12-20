#!/bin/bash
# Gives a file StepGuide's icon in Finder. Finder keeps this with the file, but it's lost
# when the file is uploaded to most websites, so the mounted disk has its own icon as well.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
osascript -l JavaScript - "$ROOT/Resources/StepGuide.icns" "$1" <<'JS' >/dev/null
ObjC.import('AppKit')
function run(argv) {
  const img = $.NSImage.alloc.initWithContentsOfFile(argv[0])
  return $.NSWorkspace.sharedWorkspace.setIconForFileOptions(img, argv[1], 0)
}
JS
