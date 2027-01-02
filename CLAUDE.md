# StepGuide: notes for Claude

Claude Code reads this file at the start of every session, on every Mac. Claude's own memory doesn't
sync between Macs, so anything the next session needs to know belongs here. **Keep "Where things
stand" up to date**, and commit it with the work it describes. This repository is public: no email
addresses, passwords, keys or other private details in it.

StepGuide is a SwiftUI macOS app for making step-by-step screenshot guides, a successor to Clarify 2.
Allison designs it, tests it and publishes the releases; Claude writes the code.

## Where things stand (January 1, 2027)

- **0.10 (build 10) is published**, tag `v0.10.0` on 7b10577. The version in `Resources/Info.plist`
  is still 0.10. Ask Allison for the next version number before changing it.
- **Next: Sparkle (#19)**, automatic updates. Explained in [Sparkle.md](Sparkle.md), **not started**.
  Don't start until Allison says go. Two answers are needed first: whether
  `https://stepguide.podfeet.com/appcast.xml` is all right as the appcast's address, and where it will
  be hosted. Allison creates the signing keys and backs up the private one.
- **#16, a picture added to a step ended up alone in a new step at the end.** Related bugs were
  fixed, but this one was never reproduced and its cause is unproven. If it happens again, commit
  3e27a9d has a temporary activity log that can be brought back. Remove it before any release.
- **#20** (Add Image under the camera) shipped in 0.10. The issue can be closed.
- **#21** (saved formatting settings) and **#15** (fonts) are open. Neither has been discussed; only
  start them when asked.
- **Help pictures** still show the old "Add Image" button. Retake them only when Allison says so.

## Starting on a Mac

1. `git fetch`, then `git status -sb`. If the folder is behind and has no changes of its own,
   `git pull --ff-only`. If it has changes or has diverged, tell Allison before doing anything.
2. Xcode must be installed. On a new Mac, follow "Setting up another Mac" in
   [Signing and Notarizing.md](Signing%20and%20Notarizing.md).
3. `security find-identity -v -p codesigning` shows whether the Developer ID certificate is there.
   Without it, StepGuide can be built and tried but not released. Allison enters all passwords.

## Working with Allison

- **Commit finished, tested work to `main` without asking.** If Allison was given a build to try,
  wait for their verdict first. **Never push**: Allison pushes, and adds tags, with GitKraken.
- Commit only files you changed. Allison keeps their own notes here, such as
  `Issues after first build.md`; leave their edits alone unless asked.
- **After every build, end the message with a button that opens it**: a `bash` code block holding one
  line, using this checkout's full path. Find it with `git rev-parse --show-toplevel`. For example:

  ```bash
  open /full/path/to/StepGuide/build/StepGuide.app
  ```

- **Never quit Allison's copy of StepGuide**, and never rebuild `build/StepGuide.app` while it's
  running. Check, then ask Allison to quit it:
  `ps -axo comm= | grep "build/StepGuide.app/Contents/MacOS/StepGuide$"`
- When asked to explain or propose something, don't build it until Allison says go.
- **No new help pictures until Allison has tested the features** and asks for them.
- **Never control, open or read Mail**, and don't ask to. Allison tests anything involving it.
- **Never put Allison's email address, name or other personal information in any request to an outside
  service**, including the User-Agent, even if the service asks for contact details.
- `gh` may not be installed. Read issues from `https://api.github.com/repos/podfeet/StepGuide/issues`
  with a generic User-Agent. Allison closes issues.

## Building

- `scripts/build-app.sh` makes `build/StepGuide.app`. Run that, not the plain `.build` binary: the
  script records the real SDK version, without which macOS gives the app the old flat look.
- If a Swift command fails because only the command-line tools are selected, first run
  `export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`.
- `build/` isn't in git, so each Mac builds its own copy.

## Code map (`Sources/StepGuide`)

| File | What's in it |
|---|---|
| `App.swift` | App, menus, command-line options |
| `Model.swift` | Guide, steps, pictures, annotations, and how they're saved |
| `EditorState.swift` | Everything that changes a guide; Undo |
| `DocumentView.swift` | The window, toolbar, sidebar and steps |
| `CanvasView.swift`, `Renderer.swift` | Editing a picture; drawing pictures and annotations |
| `InspectorView.swift`, `NewStyleSection.swift` | The right sidebar |
| `Services.swift`, `HotKey.swift` | Screen capture, text recognition, the keyboard shortcut |
| `MarkdownEditor.swift`, `Markdown.swift` | Step text |
| `Export.swift`, `ExportPreview.swift`, `HeaderFooter.swift`, `ClipboardExport.swift` | Exports |
| `Welcome.swift`, `Help.swift`, `HelpShots.swift` | Welcome and tour, help, help pictures |
| `RenderTest.swift`, `AccessibilityCheck.swift` | Tests, run with the options below |

Help text is in `Resources/Help/topics`. Update it, and [README.md](README.md), with each feature.

## Rules for the app

- **VoiceOver and the keyboard must work for every feature.**
- **Old guides must keep opening.** New saved fields need defaults. Say in the release notes when older
  versions of StepGuide can't open or fully show a new guide.
- A guide has **one Undo history**, including title and step text.
- Camera, Add at Text, Export and Inspector are **always visible**. In a narrow window only the
  annotation tools shrink, into a » menu that never changes.
- Only text and counters are added with a click. Everything else is dragged out; Return still adds
  one from the keyboard, for VoiceOver.
- Blur and spotlight stay at the bottom layer. Bring to Front on a picture covers annotations, but
  never blur, spotlights or magnifiers: covering a blur could reveal what it hides.
- Magnifier is its own tool, always round. Arrows are solid only.
- The only watermark is DRAFT, in PDFs. No custom or ownership watermark, ever.
- The largest image width belongs to one export, never a setting. There's no Mail export; Copy to
  Clipboard replaced it.

## Testing

Tests are options of the app itself. An unknown option just opens the app, so check the spelling.

These need no window and can run at the same time:

```
build/StepGuide.app/Contents/MacOS/StepGuide --handle-test      (also --layer-test, --spotlight-test)
```

These open a window. Run **one at a time**, each with a new log file, since logs are added to:

```
open -g -n -W --stdout <new log file> build/StepGuide.app --args -ApplePersistenceIgnoreState YES -activateAfterCapture NO --click-test
```

- With no value: `--click-test`, `--delete-step-test`, `--add-image-test`, `--tour-check`
- With a value: `--toolbar-test <folder>` (look at its pictures too), `--accessibility-order <image>`,
  `--alt-text-test <image>`

A pass prints `ok:` lines, then `OK`. README.md lists the export checks.

If Allison has StepGuide open, test a separate copy: `swift build -c release`, copy `build/StepGuide.app`
to a temporary folder, replace its program and help using the `vtool` line from `build-app.sh`, and sign
it again. Stop only copies you started.

## Releasing (only when asked)

1. Remove any temporary logging. Check both numbers in `Resources/Info.plist`, and edit them with `sed`:
   PlistBuddy reformats the file. **`CFBundleVersion` must go up every release**; 0.10 was 10.
2. Run the tests and commit.
3. Run `scripts/release.sh` in the background; notarizing takes a few minutes. It replaces
   `build/StepGuide.app` and makes `build/StepGuide-<version>.dmg`.
4. Check that the app inside the disk image has the right version and opens as "Notarized Developer ID".
5. Give Allison the commit to tag (`v<version>.0`, such as `v0.10.0`), release notes to paste, and the
   button that opens the app. Remind them to attach the **DMG**: 0.9 went out with a zip instead.
6. Allison pushes, tags and publishes. Afterwards, check that the published file's SHA-256 matches the
   DMG, and update "Where things stand".
