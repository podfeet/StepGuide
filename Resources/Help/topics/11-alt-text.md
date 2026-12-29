# Alt Text
Section: Accessibility
Summary: Alt text describes each picture for people who can't see it. StepGuide drafts it from the screenshot, and reminds you when a step is missing it.

![A step with no alt text. The field under the picture is orange, and the step shows an orange ! in the sidebar.](images/alt-text.png)

Screen readers such as VoiceOver read alt text aloud in your HTML and Markdown exports. Every step's picture should have it.

Alt text stays on one line. In its box, Tab and ⇧Tab go to the next and previous fields, and Return does nothing.

## Writing alt text

Type it in the **Alt Text** field under the picture. Describe what the picture shows and why it matters to this step, in a sentence or two. The field grows as you type.

## Drafts

When you capture a screenshot, StepGuide writes a draft from the step's title and the text it can read in the picture. Check it and improve it; it's a starting point. Click **Draft from Screenshot** (or **Redraft**) to write a new one. You can turn drafts off in [Settings](help:settings).

To draft alt text for every step that has none, select **Overview** and click **Draft Alt Text for N Steps** in the inspector.

## Finding missing alt text

- Steps missing alt text show an orange **!** in the sidebar.
- The Overview's inspector counts them.
- Exporting to HTML or Markdown warns you if any are missing.
