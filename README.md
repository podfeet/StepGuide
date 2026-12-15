# Clarify (working name)

A modern macOS app for making step-by-step screenshot guides, built to replace Blue Mango
Learning's abandoned Clarify. See [SPEC.md](SPEC.md) for the full feature list and name ideas.

## Build and run

Needs Xcode installed (the command-line tools alone lack SwiftUI's macros).

```bash
scripts/build-app.sh
```

```bash
open build/Clarify.app
```

The first capture asks for Screen Recording permission (System Settings ▸ Privacy & Security).
Because the build is signed ad hoc, macOS may ask again after a rebuild.

## What works in this first version

- Guides saved as `.clarifyguide` packages (JSON plus the original PNGs), with autosave and undo.
- Capture: ⌘⇧8 from any app adds a step (Space switches window/area, as in the system
  screenshot tool). A 0–8 second delay with a spoken countdown takes the whole screen so open
  menus stay visible; crop afterwards. Replace image, add image to a step, paste, or open a file.
- Steps: sidebar outline with auto-numbering (1, 2, 2.1), indent ⌘] / outdent ⌘[, drag to
  reorder, text above or below the image.
- Markdown text with a Markdown menu (⌘B, ⌘I, ⌘E code, ⌘K link, ⌘⇧7 numbered list) and a preview.
- Annotations: arrow, rectangle, ellipse, highlight, text, counter, blur, crop. Counters
  renumber themselves, can start at any number, use 1/A/a styles, and pair with the step's
  numbered list. Style presets, "use for new", and "apply to all".
- Export: PDF, a single self-contained HTML file, a Markdown folder, and the single annotated
  image (copy or save).

## VoiceOver and keyboard

- Each annotation is its own VoiceOver element, described in words using text found in the
  screenshot (for example “Counter 2, near ‘All Contacts’. List item: Tap mobile”), with
  actions to move, resize, delete and renumber.
- On the canvas: tool keys V A R O H T N B C; Return adds the current tool's annotation; Tab
  cycles annotations; arrows move (⇧ for 10 points); ⌥-arrows resize; Delete removes.
- **Add Annotation at Text…** (⌥⌘F) places a counter, box, arrow or other annotation next to
  any text found in the screenshot, without pointing.
- Alt text per step, a “Draft from Screenshot Text” button, and a warning on HTML and Markdown
  export when it's missing.

## Developer check

```bash
build/Clarify.app/Contents/MacOS/Clarify --render-test path/to/Guide.clarifyguide /tmp/out
```

Writes every export format and prints the VoiceOver description of each annotation.
