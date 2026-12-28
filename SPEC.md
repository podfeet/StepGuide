# StepGuide — feature spec (draft)

Name: **StepGuide** (the successor to Clarify 2; see "Name" at the end).

This spec comes from Allison's ScreenCastsOnline tutorial for Clarify 2 (Blue Mango Learning,
clarify-it.com). Part 1 lists what the original did. Part 2 describes the new app.

---

## Part 1 — What Clarify 2 did (from the tutorial)

### Document model
- A document has a **Subject** (title), a **description** and an ordered list of **steps**.
- Each step has a **title**, **rich text** (paragraphs, numbered lists, links, inline and
  block code, indent and outdent), and **one or more images** on a shared canvas.
- Steps can be **nested** (Format ▸ Indent, ⌘]). With auto-numbering they show as 1., 2., 2.1, 2.2…
- Steps are reordered by dragging them in the sidebar.
- The default step title is the captured window's title (for example "All Contacts (3 cards)").
- Text sits **above or below** the image per step ("Swap step media position"). This also works
  on several selected steps at once.
- Saved as a `.clarify` document.

### Capture

- A camera button (and a global hotkey, default ⌘⇧8) adds a new step with a screenshot.
- A **delay** of 0, 2, 4, 6 or 8 s, with an on-screen countdown, for capturing menus.
- An overlay while capturing: **Space** switches between window and area mode, **R** reuses the
  previous capture area, **C** shows or hides the cursor, **Return** confirms.
- Other hotkeys: screenshot to clipboard, and repeat the last screenshot.
- **Replace step image** (the "switcheroo" camera) re-shoots a step when the UI has changed.
- **Add image** to an existing step, for several images in one step.
- Option: hide the app while capturing.

### Annotations
- Select/move tool, rectangle (corner radius, border, fill, opacity, shadow), ellipse,
  highlighter, **sequence/counter bubbles**, blur (for redaction), arrow (single-ended,
  double-ended or plain line; head size, thickness, color, shadow) and text callout.
- **Sequence bubbles renumber automatically** when one is deleted. "Start on sequence" sets the
  first number.
- **Presets**: save the current annotation style under a name ("Allison"), apply it to new
  annotations, or apply a preset to every annotation of that type.
- Each image can be selected, resized and given a border or drop shadow. The **canvas**
  around the images can be resized and colored, to make room for callouts.
- Copy the annotated step image to the clipboard; Option-click to save it as a file; drag it out.

### Document and step settings
- Document: auto-number steps, auto-scale images to a maximum width (for example 500 px), tags.
- Step: anchor name, exclude from auto-numbering, image border (line, picture frame, rounded),
  **image alt text**, export format, media position, canvas color.
- Preferences: hotkeys, editor text size (Small to Extra Large), hide during capture, default
  image format (PNG or JPEG), auto-generate alt text, auto-scale.

### Output
- PDF with templates (Basic, Black & White, Chrome, Corporate, or custom), HTML, Word, email,
  Dropbox, Evernote, WordPress, and clarify-it.com hosted sharing.
- After export, the file is shown in Finder.

---

## Part 2 — The new app

### Platform and stack
- macOS 15+ (macOS 26 features such as on-device Foundation Models are used when available).
- SwiftUI with AppKit where needed. **ScreenCaptureKit** for capture. Core Graphics for rendering.
- The document is a **package** (`.stepdoc` or similar): `document.json` plus the original
  `images/*.png`. Annotations stay as editable vector data; they are never burned into the
  original image. Works with iCloud Drive, versions and autosave (`ReferenceFileDocument`).

### Layout
- A three-column `NavigationSplitView`:
  1. **Sidebar**: an outline of the steps (drag to reorder, Tab and ⇧Tab or ⌘] and ⌘[ to nest),
     with auto-numbers.
  2. **Editor**: the step's title, its Markdown text and its canvas. A toolbar holds the
     annotation tools.
  3. **Inspector** (toggle with ⌥⌘I): settings for the step, image and annotation, and presets.
- A modern toolbar holds: Capture ▾ (Window / Area / Full screen / Repeat last), a Delay menu,
  Replace image, Add image, and Export.

### Capture flow (the core loop)
- A global hotkey captures a new step from **any app** without switching back.
- The capture overlay keeps Clarify's keys (Space, R, C, Return, Esc) and also announces itself
  with VoiceOver.
- **Rapid mode**: each hotkey press appends a step instantly; you annotate later.
- The step title defaults to the window title (and the app name).
- Optional: on-device OCR (Vision) to suggest a step title and alt text.

### Annotations
- Arrow, rectangle, ellipse, highlight, text, **counter bubble**, blur or pixelate, and a
  magnifier/spotlight (dims everything except a region).
- **Counter bubbles** are the hero feature:
  - They number themselves automatically in creation order, can be reordered in the inspector,
    and close gaps when one is deleted. They can start at any number.
  - Styles: numbers, letters (A, B, C), or a sub-step style ("2.1").
  - **They link to the step's Markdown list**: a numbered list in the step text can be tied to
    the bubbles, so item 3 and bubble 3 stay in sync. Clicking either one highlights the other.
- Style presets work as before, including "apply to all", plus a document-wide default style.
- The canvas can be extended or padded and its color set. Several images per step can be
  arranged freely, with optional borders and shadows.

### Text: Markdown
- Step text is stored as **Markdown** (CommonMark plus GitHub-style tables and task lists).
- The editor shows styled text as you type, with a source view toggle. Shortcuts: ⌘B, ⌘I, ⌘K
  (link), ⌘E (inline code), and fenced code blocks.
- Steps paste and export cleanly as Markdown.

### Export and sharing
- **PDF** (templates, page numbers, a title page), **HTML** (one self-contained file, or a folder),
  **Markdown + images** folder (good for blogs, GitHub, WordPress import), DOCX, the annotated
  **single image** (copy, save or drag), and the macOS **Share** menu.
- Images carry their alt text into HTML, Markdown and tagged PDF.
- Hosted sharing (clarify-it.com style) is out of scope for v1.

### Accessibility (VoiceOver), a first-class requirement
- Every control is labeled. The step list is a real outline (level, "step 2.1 of 5").
- **The canvas is fully accessible**: each annotation is its own accessibility element, for
  example "Counter bubble 2, near 'Mobile' field, top right". Actions are available from the
  VO actions menu (delete, change number, edit text, change style).
- **Every annotation can be made and edited from the keyboard**: choose a tool, then place it at
  a point (arrow keys move a cursor; ⇧ plus arrows moves in bigger steps). Arrow keys nudge the
  selected annotation; ⌥ plus arrows resizes it. Tab and ⇧Tab go through the annotations, then leave the canvas.
- "Place near…": after OCR, VoiceOver users can choose a text element found in the screenshot
  (for example "Custom…" menu item) to anchor an arrow, box or counter to it, with no pointing
  needed.
- Alt text is required on export (with a warning), and can be drafted by OCR or on-device AI.
- Supports Dynamic Type style text size, Reduce Motion, Increase Contrast, and color choices
  that are not told apart by color alone.

### Non-goals for v1
- Cloud hosting service, WordPress and Evernote integrations, collaboration, video capture.

---

## Name

**StepGuide**, chosen in December 2026. A saved guide is a `.stepguide` package. Apps and the
file type use the identifiers `com.podfeet.StepGuide` and `com.podfeet.stepguide.guide`
(they were `app.stepguide.*` before the first release; settings saved under the old ID are
copied over on first launch).

Checked against the Mac and iOS App Stores: no app uses "StepGuide". The closest is the Mac app
"StepGrab – Step-by-Step Guides", which makes the same kind of guide. Trademarks are not checked.

Names considered and dropped: ShowMe and Walkthru (apps with the same purpose already use them),
Stepwise and Breadcrumbs (crowded), Lucid (Lucid Software), Waymark, Signpost, StepGuides.
