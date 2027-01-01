# StepGuide

A modern macOS app for making step-by-step screenshot guides, built to replace Blue Mango
Learning's abandoned Clarify 2. See [SPEC.md](SPEC.md) for the full feature list.

I may at some point change my mind, but for now, this project is **not open source**. That's why you don't see a license explaining what you're allowed to do with it.

## Build and run

Needs Xcode installed (the command-line tools alone lack SwiftUI's macros).

```bash
scripts/build-app.sh
```

```bash
open build/StepGuide.app
```

The first capture asks for Screen Recording permission (System Settings ▸ Privacy & Security).

macOS ties that permission to the app's signature. The build script signs with a certificate
that stays the same between builds, so the permission survives rebuilds. It uses, in order:
`STEPGUIDE_SIGN_IDENTITY` if set, a "Developer ID Application" certificate (with the hardened
runtime), or "StepGuide Local Signing" from `scripts/make-signing-cert.sh`. Switching from one
to another asks for the permission once more. Without one it signs ad hoc, and the permission has to be switched off and on again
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

### Releasing a signed, notarized copy

For each release, raise `CFBundleShortVersionString` in `Resources/Info.plist`, then run:

```bash
scripts/release.sh
```

It signs with your Developer ID, sends the app to Apple for notarization, staples the ticket,
and makes `build/StepGuide-<version>.dmg`, a disk image that opens on any Mac without a warning.

The one-time setup (certificate, Apple's G2 certificate, notarization login) and how to set up
another Mac are in [Signing and Notarizing.md](Signing%20and%20Notarizing.md).

## What works

- Guides saved as `.stepguide` packages (JSON plus the original PNGs), with autosave and undo.
- Capture: ⌘⇧4 from any app adds a step, titled after the captured window, and copies the
  screenshot to the clipboard. Like macOS's own ⌘⇧4
  it starts by dragging out an area, and Space switches to clicking a window (Settings can make
  window the starting mode). The shortcut can be changed in Settings; using
  ⌘⇧4 means turning off macOS's own ⌘⇧4 in Keyboard Shortcuts ▸ Screenshots. A 2–8 second delay
  with a spoken countdown takes the whole screen so open menus stay visible; crop afterwards.
  StepGuide's windows stay out of every capture. Replace image, add image to a step, paste, or
  open a file.
- Several images per step: drag them anywhere (overlapping is fine; the canvas grows and shrinks
  to fit), arrange them side by side or stacked, resize or crop one on its own, bring to front
  or send to back.
- Steps: sidebar outline with auto-numbering (1., 2., 2.1), indent ⌘] / outdent ⌘[, drag to
  reorder, delete with ⌘⌫ (Edit ▸ Undo brings it back), text above or below the image.
- Markdown text with a Markdown menu (⌘B, ⌘I, ⌘E code, ⌘K link, ⌘⇧7 numbered list) and a preview.
- Annotations: arrow, rectangle, ellipse, highlight, text, counter, blur, spotlight, magnifier, crop. Counters
  renumber themselves, can start at any number, use 1/A/a styles, and pair with the step's
  numbered list. The right sidebar sets color, thickness, size, arrow style and ends, solid, dashed or dotted lines, fill, blur
  amount and shadow (size and direction, lower right by default) for the selected annotation,
  or for the next one a tool draws. Text annotations are typed right on the image. Style
  presets, "use for new", and "apply to all".
- Export: PDF; HTML as a folder (index.html plus an images folder, small and easy to edit or post
  to WordPress) or as one self-contained file (images embedded as base64 text, so large); a
  Markdown folder; the whole guide copied to the clipboard, to paste into an email or a document;
  and the single annotated image (copy or save). Preview PDF and Preview HTML show the result before saving. Settings
  (also in the preview window): portrait or landscape PDF pages, and keeping each step's image on the
  same page as its text. The preview also has a largest image width, for that export only. PDF, HTML and
  Markdown exports can start with a table of contents that links to each step; it's saved in the guide. PDFs can be
  marked as a draft (a faint DRAFT across every page, also saved in the guide), and their title block can have
  your own color and logo. PDF headers and footers can show the guide title, page
  number (1, Page 1, 1 of 5, Page 1 of 5), the guide's version, your own text and the logo, each left, center or
  right. HTML and Markdown exports show the version in a small line at the end.

- A welcome window at launch (until it's turned off) with a tour: bubbles that point out the
  parts of the window in a practice guide. `StepGuide --tour-check` goes through both.

## VoiceOver and keyboard

- Each annotation is its own VoiceOver element, described in words using text found in the
  screenshot (for example “Counter 2, near ‘All Contacts’. List item: Tap mobile”), with
  actions to move, resize, delete and renumber.
- Tool keys V A R O H T N B S C work anywhere in the window except while typing. On the canvas: Return adds the current tool's annotation; Tab
  goes through the annotations, then leaves the canvas; arrows move (⇧ for 10 points); ⌥-arrows resize; Delete removes.
- **Add Annotation at Text…** (⌥⌘F) places a counter, box, arrow or other annotation next to
  any text found in the screenshot, without pointing.
- Alt text per step, in a field under each image. New screenshots get a draft from their
  title and the text read reliably from them (a setting); the guide's inspector drafts it for
  every step missing it. HTML and Markdown export warn when it's missing.

## Help

**Help ▸ StepGuide Help** opens a searchable help window. Its topics are Markdown files in
`Resources/Help/topics` (a `# Title`, then `Section:` and `Summary:` lines; files are listed in
name order; link between topics with `help:topic-name`). Its pictures are in
`Resources/Help/images` and are made from a real StepGuide window by
`scripts/make-help-screenshots.sh`, which puts windows on screen for about half a minute.

## Developer check

```bash
build/StepGuide.app/Contents/MacOS/StepGuide --render-test path/to/Guide.stepguide /tmp/out
```

Writes every export format and prints the VoiceOver description of each annotation.

```bash
build/StepGuide.app/Contents/MacOS/StepGuide -ApplePersistenceIgnoreState YES --accessibility-order Resources/Help/images/settings.png
```

Lists what VoiceOver is given, in order, at each stage of making a sample guide, and where Tab and ⇧Tab go from the picture.

```bash
build/StepGuide.app/Contents/MacOS/StepGuide --header-footer-test icon/StepGuide-G-macos.png /tmp/out
```

Writes PDFs with different headers and footers and checks their page numbers, and the guide's version in each kind of export.

```bash
build/StepGuide.app/Contents/MacOS/StepGuide --contents-test /tmp/out
```

Exports a long guide with a table of contents and checks that its links and page numbers go to the right steps.

```bash
build/StepGuide.app/Contents/MacOS/StepGuide --page-design-test icon/StepGuide-G-macos.png /tmp/out
```

Checks the title block's color and logo, and the DRAFT mark.
