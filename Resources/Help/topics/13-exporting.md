# Exporting
Section: Sharing
Summary: Share a guide as a PDF, a web page (a folder or a single file), Markdown, or one annotated picture, or copy it to paste into an email. Preview the PDF or web page before saving.

![The PDF preview, with page settings at the top.](images/export-preview.png)

Choose **File ▸ Export**, or click the **Export** button in the toolbar:

- **Preview PDF…** and **Preview HTML…** show the result before you save. Change the settings at the top and the preview updates. Click **Refresh** to show changes you've made to the guide since opening the preview. The preview closes once you save.
- **Export as PDF…** saves a PDF.
- **Export as HTML Folder…** saves a folder with `index.html` and an `images` folder. It's small and easy to edit, or to post to a website such as WordPress.
- **Export as Single HTML File…** saves one file with the pictures inside it. It's easy to send, but large.
- **Export as Markdown…** saves a folder with a Markdown file and its pictures.
- **Copy to Clipboard** copies the whole guide, with its pictures and their alt text, to paste into an email or a document. Apps that take only text get the words without the pictures.
- **Copy Step Image** (⌥⌘C) and **Save Step Image…** give you just the current step's annotated picture.

## PDF and HTML settings

At the top of the preview window:

- **PDF page**: Portrait or Landscape.
- **Keep each step's image on the same page as its text** starts a new page rather than splitting a step across two.
- **Largest image width** limits how wide pictures are shown, in the PDF and the web page. Drag the slider from 2 inches up to **Page width**, which lets pictures be as wide as the page. It applies only to what you save from that preview, and each preview starts at the page width.

StepGuide remembers the first two for every guide, and they're also in [Settings](help:settings).

## Table of contents

For a long guide, turn on **Table of contents** in the preview window, or select **Overview** and turn on **Table of contents in exports** in the inspector. PDF, HTML and Markdown exports then start with a list of the steps. Click a step in the list to go to it. PDFs show each step's page number too.

StepGuide saves this choice in the guide, so you can have a table of contents in one guide and not in another. Copy to Clipboard leaves it out, because links within an email often don't work.

## Version number

To show which version of a guide someone has, select **Overview** and type it in **Version** in the inspector. It appears at the bottom left of every PDF page, and as a small line at the end of HTML and Markdown exports.

If it starts with a number, such as 1.2, StepGuide adds the word "Version" in front. Anything else appears as you typed it, such as **v1.2**, **Draft 3** or **December 2026**. Leave it empty to show nothing.

StepGuide saves the version in the guide and doesn't change it for you, so update it when you revise the guide. To move it on PDF pages, or leave it out of them, use **Version** under Headers and footers, below. Copy to Clipboard doesn't include it.

## Drafts

To show that a guide isn't finished, turn on **Mark as draft** in the PDF preview, or select **Overview** and turn on **Mark PDFs as a draft** in the inspector. PDFs then have a large, faint DRAFT across every page, and the word DRAFT above the title, where VoiceOver reads it. StepGuide saves this choice in the guide. Web pages, Markdown and Copy to Clipboard don't show it.

## Page design in PDFs

In the PDF preview, click **Page Design…** and the pages update as you make changes. The same choices are in [Settings](help:settings). StepGuide remembers them for every guide.

### Title block

- **Color** changes the block behind the guide's title. The title is white or black, whichever is easier to read on your color. **Reset** goes back to dark gray.
- **Headings match this color** uses it for the steps' headings too. Light colors are darkened for headings, so they can be read on a white page. Turn this off for blue headings.
- **Logo or icon**: choose any picture, such as your logo. StepGuide keeps its own copy, so you can move or delete the original.
- **Show the logo beside the title** puts it in the title block.

### Headers and footers

For each of these, choose a place (left, center or right, in the header or the footer) or **Don't show**:

- **Guide title**
- **Page number**, as 1, Page 1, 1 of 5, or Page 1 of 5
- **Version**: the one you typed in the guide's inspector, if it has one
- **Your own text**, such as your name or website
- **Logo**: the picture you chose under Title Block

Things in the same place go side by side, with the logo first. Text that doesn't fit is cut short.

The first page already shows the guide's title in large type, so the header starts on page 2. Turn on **Show the header on the first page** to have it there too.

## Alt text

HTML and Markdown exports, and Copy to Clipboard, warn you if any step is missing alt text. See [Alt Text](help:alt-text).
