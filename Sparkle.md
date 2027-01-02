# Sparkle

Notes for [issue #19](https://github.com/podfeet/StepGuide/issues/19), keeping users' copies of StepGuide up to date. Not started yet.

[Sparkle](https://sparkle-project.org) is a free, open-source updater that lives inside a Mac app. Most Mac apps that aren't from the App Store and show a "A new version is available" window use it.

## How it works for someone using StepGuide

1. StepGuide checks a small file on the web, once a day by default.
2. If that file lists a newer version, a window shows the release notes, with buttons to install, skip or be reminded later.
3. If they click **Install**, Sparkle downloads the update, checks that it's really from you, replaces the app and reopens it.

There would also be a **Check for Updates…** item in the StepGuide menu. By default, Sparkle asks permission for automatic checks the second time the app opens.

## The moving pieces

| Piece | What it is | Where it lives |
|---|---|---|
| Sparkle framework | The code that checks, downloads and installs | Inside StepGuide.app |
| Appcast | The small file listing your versions, notes and download links | Your website |
| The download | The DMG you already make | GitHub Releases, as now |
| Public key | Recognizes your signature | Inside StepGuide.app |
| Private key | Signs each update | Your Mac's keychain, plus a safe backup |

The keys are separate from Apple's notarization, which is still needed. If the private key leaked, someone would have one of the things needed to fake an update, so it never goes on GitHub.

## Setting it up, once

**Allison:**

- [ ] Choose the appcast's permanent address. Every copy of StepGuide has it built in, so changing it later is a nuisance.
- [ ] Create the keys with Sparkle's tool (one command) and back up the private one, for example in 1Password.

**Claude:**

- [ ] Add Sparkle, the menu item and an on/off setting for automatic checks.
- [ ] Change the build script to include and sign Sparkle's parts.
- [ ] Change the release script to sign the DMG and write the appcast.
- [ ] Test a real update from a pretend old version to a pretend new one before anyone else gets it.

## Each release after that

1. Claude builds the DMG and the appcast together.
2. Allison publishes the DMG on GitHub, as now.
3. Allison uploads the appcast **last**, because that's what announces the update.

## Things to know

- **0.10 and earlier can't update themselves.** Those users must download the first Sparkle version by hand.
- **The build number must go up every release.** It's the hidden number that Sparkle compares, not the version people see. 0.9 was build 9, and 0.10 is build 10.
- **0.10 won't look older than 0.9 to Sparkle,** because build 10 is higher than build 9.
- **The attached file must match the appcast exactly.** A different file, such as a zip in place of the DMG, would fail the check.
- **The landing page can wait.** Only the appcast has to be online.

## The first version with Sparkle

0.10 was made without Sparkle, so the next release can be the first to have it. Everyone on 0.10 or earlier has to download that one by hand, once.

## To decide

1. **Is this address all right for the appcast?** `https://stepguide.podfeet.com/appcast.xml` is the suggestion. You control it, so you could move the site to another host later without breaking updates.
2. **Where should it be hosted?** Either GitHub Pages or wherever podfeet.com is now.

## Sparkle's own documentation

- [Setting it up](https://sparkle-project.org/documentation/)
- [Publishing an update](https://sparkle-project.org/documentation/publishing/)
- [Settings](https://sparkle-project.org/documentation/customization/)
