# Signing and Notarizing StepGuide

How StepGuide is signed with a Developer ID and notarized by Apple, so people can download it
and open it without a warning. This records what was done in December 2026, where each step
happened, and how to make each new release.

## The short version

- **Signing** happens on your Mac, with a *Developer ID Application* certificate in your login
  keychain. It proves the app comes from you and hasn't been changed.
- **Notarization** happens on Apple's servers. You upload the signed app, Apple checks it for
  malware, and returns a ticket that is *stapled* (attached) to the app.
- **`scripts/build-app.sh`** builds and signs. Run it after every `git pull` or change.
- **`scripts/release.sh`** builds, signs, notarizes and staples, then packs the app in a disk
  image. Run it only to make a copy to share. It makes `build/StepGuide-<version>.dmg`.

## What each piece is

| Piece | What it is | Where it lives |
|---|---|---|
| Developer ID Application certificate | Lets a Mac sign apps as you. Expires January 15, 2028. | Login keychain on each Mac; backup .p12 in 1Password |
| Its private key | The secret half of the certificate. Never goes in git. | Same places, inside the .p12 |
| Developer ID – G2 certificate | Apple's in-between certificate that links yours to Apple's root. Without it your certificate shows "not trusted". | Login keychain on each Mac |
| App-specific password | A password just for `notarytool`, separate from your Apple Account password. | Stored in each Mac's keychain under the profile name `StepGuide` |
| Team ID | `NR9H9B3S2Z`. Identifies your developer team; it is visible in every app you sign. | developer.apple.com/account ▸ Membership details |
| App ID (bundle identifier) | `com.podfeet.StepGuide`. How macOS tells StepGuide apart from other apps. | `Resources/Info.plist` |

## One-time setup (already done)

### 1. Accept the Program License Agreement

**Where:** developer.apple.com/account, in a web browser.

Xcode refused to make certificates until the updated agreement was accepted ("Unable to process
request - PLA Update available"). Sign in, click the banner about the agreement, and agree.
Apple sends an email, "Agreement signed: Apple Developer Program License Agreement".

### 2. Make the Developer ID Application certificate

**Where:** Keychain Access and developer.apple.com.

Xcode ▸ Settings ▸ Apple Accounts ▸ Manage Certificates kept failing with "This operation can
only be performed by the Account Holder" (Xcode showed the role as Admin, even though the
membership is Individual). The website worked instead:

1. **Keychain Access ▸ Certificate Assistant ▸ Request a Certificate From a Certificate
   Authority.** Enter your email address, choose **Saved to disk**, and save the
   `CertificateSigningRequest.certSigningRequest` file. This also creates the private key in
   your login keychain.
2. **developer.apple.com/account ▸ Certificates ▸ +**, choose **Developer ID Application**
   (under Software), keep **G2 Sub-CA**, and upload the request file.
3. Download `developerID_application.cer` and double-click it. It joins its private key in the
   login keychain.

The other certificates already listed there (Development, Distribution Managed, Mac Installer
Distribution Managed, and the Xcode Cloud ones) are for the App Store and Xcode. Leave them
alone; none of them can sign apps shared outside the App Store.

### 3. Install Apple's Developer ID – G2 certificate

**Where:** apple.com/certificateauthority.

Signing first failed with "unable to build chain to self-signed root". Under **Apple
Intermediate Certificates**, download **Developer ID - G2** (expiring 2031) and double-click
`DeveloperIDG2CA.cer`. Keychain Access ▸ My Certificates then shows the Developer ID
certificate as **Valid**.

### 4. Set up notarization

**Where:** account.apple.com, then Terminal.

1. **account.apple.com ▸ Sign-In and Security ▸ App-Specific Passwords**, make one named
   "notarytool". (Apple's page rejected the correct password several times before it worked.)
2. Store it in the keychain. Paste the app-specific password when asked:

   ```bash
   xcrun notarytool store-credentials StepGuide --apple-id <your Apple ID email> --team-id NR9H9B3S2Z
   ```

   It answers "Success. Credentials validated."

The alternative, an App Store Connect API key, was set aside: it needs a separate access request
with its own terms, and isn't necessary.

### 5. Change the app ID

**Where:** `Resources/Info.plist` and the code (done by Claude).

The ID changed from `app.stepguide.StepGuide` to `com.podfeet.StepGuide` before the first copy
was shared, and the file type from `app.stepguide.guide` to `com.podfeet.stepguide.guide`.
Changing it after people have the app would reset their permissions and settings. StepGuide
copies settings saved under the old ID the first time it opens.

Afterwards, macOS still had two deleted old builds registered for `.stepguide` files, so guides
wouldn't open ("There is no application set to open the document"). Removing those entries from
macOS's app list and registering the current build fixed it. It only affects Macs that had a
build with the old ID.

### 6. The scripts

**Where:** `scripts/` in this repository (written by Claude).

- **`build-app.sh`** signs with, in order: `$STEPGUIDE_SIGN_IDENTITY` if set, a Developer ID
  Application certificate (with the hardened runtime that notarization requires), or the
  "StepGuide Local Signing" certificate from `make-signing-cert.sh`.
- **`release.sh`** stops if there's no Developer ID certificate. Otherwise it:
  1. builds with a secure timestamp, then notarizes the app (sent as a temporary zip with
     `notarytool --keychain-profile StepGuide --wait`) and staples its ticket, so the app opens
     without a warning after it's copied out of the disk image, even offline;
  2. makes a disk image with the app, a link to Applications and StepGuide's icon on the disk
     (`scripts/make-dmg.sh`), and gives the .dmg file the icon too (`scripts/set-file-icon.sh`);
  3. signs the disk image, notarizes it too, staples it, and checks both with `stapler validate`
     and `spctl`.

  That's two submissions to Apple, so a release takes a few minutes longer than one.
  Releases 0.1 and the first 0.2 were zips; from 0.2 on they are disk images.

## Setting up another Mac

**Where:** Keychain Access on both Macs, then Terminal on the new one.

1. **On the Mac that has the certificate:** Keychain Access ▸ **login** ▸ **My Certificates**,
   right-click **Developer ID Application: Allison Sheridan (NR9H9B3S2Z)** (the certificate row,
   not the key under it) ▸ **Export**. Save as .p12 and set a password for the file.
2. **Move the .p12 safely**, with AirDrop, a USB drive or 1Password. Not email, and not the
   project folder.
3. **On the new Mac:** Keychain Access ▸ select **login** ▸ **File ▸ Import Items…** and choose
   the .p12. Double-clicking it failed with "OSStatus -26276", because it tried the iCloud
   keychain, which can't hold certificates. If Keychain Access refuses, use Terminal:

   ```bash
   security import <path to file>.p12 -k ~/Library/Keychains/login.keychain-db -T /usr/bin/codesign
   ```

4. **Install `DeveloperIDG2CA.cer`** from apple.com/certificateauthority. It appears under the
   **Certificates** tab, not My Certificates. The Developer ID certificate should then say
   **Valid**.
5. **Check it:**

   ```bash
   security find-identity -v -p codesigning
   ```

   It should list "Developer ID Application: Allison Sheridan (NR9H9B3S2Z)".
6. **Build:** `git pull`, then `scripts/build-app.sh`. Its last line names the Developer ID
   certificate. If macOS asks to let codesign use the key, click **Always Allow**.
7. **To make releases from that Mac too,** run the `notarytool store-credentials` command there.
   The same app-specific password works.

iCloud Keychain does not sync certificates or private keys, so the .p12 is the only way to move
them.

## Making a release

1. Raise `CFBundleShortVersionString` in `Resources/Info.plist` (for example 0.1 to 0.2).
2. Run:

   ```bash
   scripts/release.sh
   ```

   Uploading and Apple's check usually take a few minutes. It ends with
   "source=Notarized Developer ID" and "Ready to share: build/StepGuide-<version>.dmg".
3. Share the disk image. `build/` is ignored by git, so it never goes to GitHub.

The first release, 0.1, was accepted by Apple on the first try. A copy unzipped and marked as
downloaded passed Gatekeeper as "Notarized Developer ID".

## What testers do

1. Open the disk image and drag StepGuide onto the Applications folder beside it (choose
   **Replace** if they have an older version). Then eject the disk image.
2. Open it. macOS asks once whether to open an app downloaded from the internet. There is no
   "could not verify" warning, because it's notarized.
3. On the first capture, allow Screen Recording in System Settings ▸ Privacy & Security, then
   reopen StepGuide.

## Keeping things safe

- **The .p12 and its password** are in 1Password ("Apple Developer ID Application certificate
  (StepGuide signing)"). Anyone with both could sign apps as you. Don't leave the .p12 on the
  Desktop, which syncs to iCloud.
- **Files no longer needed:** the certificate signing request, `developerID_application.cer` and
  `DeveloperIDG2CA.cer`. All can be downloaded again.
- **Nothing secret is in this repository.** The scripts refer to the keychain profile by name only.
- **Screen Recording permission** is tied to the signature and app ID. Changing either asks for
  the permission again, which is why both were settled before the first release.

## When the certificate expires (January 15, 2028)

Copies already notarized keep working, because the signature has a secure timestamp. To make new
releases, repeat steps 2 and 3 of the one-time setup on one Mac, then export a new .p12 for the
other Mac and 1Password.
