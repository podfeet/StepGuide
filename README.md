# StepGuide

A modern macOS app for making step-by-step screenshot guides, built to replace Blue Mango
Learning's abandoned Clarify 2. See [SPEC.md](SPEC.md) for the full feature list.

## Build and run

Needs Xcode installed (the command-line tools alone lack SwiftUI's macros).

```bash
scripts/build-app.sh
```

```bash
open build/StepGuide.app
```

The first capture asks for Screen Recording permission (System Settings ▸ Privacy & Security).

macOS ties that permission to the app's signature. The build script signs with a code-signing
certificate named "StepGuide Local Signing" from the login keychain when there is one (set
`STEPGUIDE_SIGN_IDENTITY` to use another, such as a Developer ID), so the permission survives
rebuilds. Without one it signs ad hoc, and the permission has to be switched off and on again
after every build.

### Setting up another Mac

Clone the repository, then run these once on that Mac (each Mac makes its own certificate;
the private key never goes into git):

```bash
scripts/make-signing-cert.sh
```

```bash
scripts/build-app.sh
```

The first capture there asks for Screen Recording permission.

## What works in this first version

- Guides saved as `.stepguide` packages (JSON plus the original PNGs), with autosave and undo.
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
build/StepGuide.app/Contents/MacOS/StepGuide --render-test path/to/Guide.stepguide /tmp/out
```

Writes every export format and prints the VoiceOver description of each annotation.
