# Version Number Plan

Plan for [issue #6](https://github.com/podfeet/StepGuide/issues/6). Nothing is built yet.

You type the version once, on the guide itself, and it shows up in the footer of every PDF page from then on.

## What you'd do

1. Click the guide's name at the top of the sidebar to open the Overview.
2. In the inspector's Guide section, type in a new **Version** field, for example `1.2`.
3. Export to PDF. "Version 1.2" appears at the bottom left of every page, with the page number still at the bottom right.

When you revise the guide, you change that one field. StepGuide wouldn't raise the number for you, because only you know when an edit counts as a new version.

## Where each part is saved

| | Saved in | Why |
|---|---|---|
| The version itself | The guide | Each guide has its own, and it travels with the file |
| Where it appears on the page | StepGuide's settings | You choose once for all guides, as with the title and page number |

To move or hide it, you'd use a new **Version** menu beside the ones for Guide title and Page number. It would have the same choices: left, center or right of the header or footer, or "Don't show". That menu would appear in Settings and in the PDF preview's header and footer options.

## Details

- **Empty field:** nothing is printed, so existing guides would look exactly as they do now.
- **Wording:** if you type something starting with a digit, StepGuide adds the word "Version". Anything else prints as typed, so "v1.2", "Draft 3" or "December 2026" would all work.
- **Shared position:** if the version is in the same spot as something else, such as your own text, they share the line separated by a dot, as they do today.
- **VoiceOver:** the field and menu would be ordinary labeled controls.

## Open question: HTML and Markdown

These have no pages, so they have no footer to put the version in. The suggestion is to add it as a small line at the end of the document whenever the field is filled in. The original request only mentions a footnote, so this is an addition, and the feature could be PDF only.

**To decide:** include the version in HTML and Markdown too, or just in PDFs? The recommendation is all three, so a guide says which version it is however it's shared.
