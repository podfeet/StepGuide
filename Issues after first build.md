## High priority to fix:

Before starting a project, text in sidebar is cut off, where it shows the keystroke and the capture/add step buttons

- [ ] Adding images
  - [ ] Should be an option under the camera icon
  - [ ] Need to be able to paste a new image into an existing one - example, two steps with images where I want to copy one of the images into the previous step.
- [x] Deleted steps should have an undo (way back)
- [x] Changes to a step name should be reflected in the sidebar immediately
- [x] Still to fix
  - [x] Can't type in Alt Text field, and tapping draft from screenshot text keeps the words "describe the image for people who can't see it"
  - [x] opening screen - capture button lets me capture a screenshot but it doesn't go anywhere - doesn't create a step. camera button in menu bar doesn't start it either. just pretends to take the screenshot
  - [x] If I use the rectangle in one step, and then move to the next step, the rectangle tool stays selected, which means if I click in the image it plops in a rectangle. I think it would be better if selecting a new step would switch automatically to the selection tool no matter what was selected.
  - [x] When on Overview page, tools shouldn't show and right sidebar associated with last selected tool shouldn't show either
  - [x] Step numbers should be 1. 2. 3.  Looks funny as 1 2 3 with substeps as 1.1 1.2
- [x] App still doesn't come back to the foreground after taking a snapshot

* Alt Text
  - [x] Spec says alt text should be suggested automatically by the screenshot
  
  - [x] No alt text was applied. 
  
  - [x] Every step says "missing alt text 0"
  
  - [x] Export to HTML says 15 steps have no alt text
  
  - [x] I don't see how to add alt text
  
  - [x] I see a red i in a circle next to each step - is that telling me there's no alt text? 
  
  - [x] s/b a tool tip
  
  - [x] Text annotation drops in a rectangle with the word "Text" but you can't edit the text
* Accessibility
  * [x] not sure the order makes sense. Work on how someone would walk through using the app with a cursor, it should follow that order for a screenreader
  * [x] Annotations toolbar is listed as "annotation tool" - should be plural
* [x] the DMG should have an icon
* [x] entering text annotation is still weird. I click, type in the text, tap away and the bubble says "Text" instead of what I wrote. I have to hit Enter for it to stick
* [x] Splash Screen onboarding
  * [x] Make the popups a pale yellow
  * [x] 1 of 6: it says ⇧⌘2, which is what I've chosen, but didn't you set the default to ⇧⌘4?
  * [x] 2 of 6: I'm not sure it's clear what you mean by "click the guide's name" when we're looking at Steps. Took me a minute to figure out you mean to tap on Practice Guide (in this guide). Think of another way to say that to make it more obvious.
  * [x] 3 of 6: 
    * [x] remove "in the middle of the toolbar". maybe that was there for VoiceOver to read?
    * [x] you list 3 letter keys but that's not all, and there's no "e.g.". Maybe better to say "Hover over each tool to learn its single letter key to choose that tool". You could add "e.g. N for numbered counters"
  * [x] 4 of 6: Instructions
    * [ ] change to "Add any written instructions that will be displayed above (or below) the screenshot. You can also add numbered lists to correspond to any numbered counters you've added to the screenshot."
  * [x] 5 of 6: perfect
  * [x] 6 of 6: perfect

## Lower Priority to fix:

- [x] description box at the top level word wraps with it's only 60% full. And the description box doesn't expand vertically so text falls outside of it down below

- [x] don't like how typing a number (like 1) jumps to that step

- [x] If I type 1. that means I'm starting a Markdown list, so hitting enter should create 2. Same thing with bullets, enter should start a line with a bullet. two enters should stop bullets

- [x] Choose File should also let you drag an image in from the finder

- [x] The largest image width on export should be a slider, not a dropdown

- [x] change keystroke to ⌘⇧4 and option to change in settings

- [x] StepGuide should be invisible during timed screenshots
  - [x] toggle in settings

* [x] Annotations

  - [x] Need to be able to change format — thickness and color of lines, size of text, type of arrows, highlight color, how blurred
  - [x] presets, change for all

* [x] Export:

  - [x] Settings need an option to keep images on the same page as their text
  - [x] Settings needs max image width
  - [x] Settings needs landscape vs portrait

  - [x] Want a preview option before saving complex export

  - [x] Offer the ability to add header and/or footer
    - [x] Page number with various options. E.g. Page 1, 1, 1 of x
    - [x] Branding with an icon
    - [x] Saving these options

* [x] Delete step - minus button works, but ⌘delete should work too

  - [x] Should be an undo after delete

* [x] Adding a second image isn't an independent element that can be moved around.

  - [x] If it was a timed image, it can't be independently cropped. 
  - [x] Need to be able to overlap it, or put the images side-by-side, not just above and below. Means being able to expand the canvas.
  - [x] once two images are moved around, canvas needs to shrink to fit
  - [x] Explain what smaller/larger does
    - [x] I see the explanation but why not just have grab handles to shrink and grow the images?

* [x] After taking a screenshot, I think the app should come forward. we might revisit this to have a tool where you can take 10 screenshots one after another but I don't think we're there yet

* [x] Annotations

  * [x] After adding an annotation, like an arrow, it shows the two grab handles on the ends, but I can't move them unless I switch back to the select tool. If the grab handles are on an annotation, I should be able to drag them with that type of tool selected
  * [x] I should be able to change tool without selecting the canvas first. This is problematic if I switch away from the app with a tool like arrow selected. I have to tap in the image to switch tools but that will put in an arrow
  * [x] dragging on handles for annotations is slow to update graphically

* [x] HTML export has thousands of gibberish looking lines to create the document. is that the only way to do it? SUPER slow to work with, say embedding in WordPress

## Enhancements

- [x] change size & direction of shadow on text. default shouldn't be light from below, s/b light from upper left putting shadows lower right
- [x] Newly opened documents are a pretty small window size. maybe it should default to bigger or the previous size
- [x] Alt text jumps from being in the right sidebar to being below the image if the image is selected. This is confusing. I don't know how to get it back to the right sidebar. Good that you have a way to show it, but maybe there's a better way
- [x] Alt text window at bottom needs to be able to show multiple lines of text as necessary. could be a grab handle if needed. take out the alt text from the right sidebar
- [x] I liked instructions in the right sidebar. Everything in the right sidebar looks like it could be in settings. 
  - [x] move annotations settings to the right sidebar and get rid of the smaller/larger/actual size buttons (and underlying functionality)
- [x] After selecting a screenshot (blue border) I can't get back to what the right sidebar originally looks like when selecting a step



## Other notes no action required

Signed developer

Love that N is for counters
Love List items for counters
the OCR thing to accessibly add annotations by found text is ingenious

Works:
	Markdown
		View: edit vs. preview
	Annotations:	blur, numbers, arrows, crop
	find text and put an annotation near it
	timed screenshots (annoying they're full screen)
	swaperoo camera
	Indenting steps to get 6.1 6.2 etc
	Add step from Clipboard