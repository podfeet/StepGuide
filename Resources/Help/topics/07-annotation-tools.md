# Annotation Tools
Section: Annotating
Summary: Draw arrows, boxes, ovals, highlights, text, numbered counters, blur, spotlights and magnifiers on a screenshot. Each tool has a one-letter key.

![The toolbar. The tools are in the middle, from Select to Crop.](images/toolbar.png)

Choose a tool from the middle of the toolbar, or press its key. The keys work anywhere in the window except while you're typing. The tools appear when a step is selected, and each time you go to another step you start with **Select**.

- **Select** (V): Select, move and resize pictures and annotations
- **Arrow** (A): Drag from the arrow's tail to its point. Hold ⇧ Shift for a straight or 45° arrow.
- **Rectangle** (R): Drag out a box. Hold ⇧ Shift for a square.
- **Ellipse** (O): Drag out an oval. Hold ⇧ Shift for a circle.
- **Highlight** (H): Drag across text to highlight it, like a marker pen
- **Text** (T): Click to place text, then type
- **Counter** (N): Click to place a numbered circle: 1, 2, 3…
- **Blur** (B): Drag across anything private to blur it. Hold ⇧ Shift for a square.
- **Spotlight** (S): Drag around the part that matters to dim the rest of the picture. Hold ⇧ Shift for a square.
- **Magnifier** (M): Drag out a circle to enlarge what's inside it. It's always a perfect circle.
- **Crop** (C): Drag across the part of the picture to keep

If the window is too narrow for everything in the toolbar, the guide's name is hidden first. Then the last tools move into a menu: click the **double chevron** (») at the right end of the tools. The tool you're using always stays in view. The keys work as usual.

After you draw, the new annotation is selected, and you can drag its handles to adjust it with any tool. You can also drag any annotation to move it without changing tools: the pointer becomes an open hand over one you can move. Rectangles, ellipses, spotlights and magnifiers are picked up by their outline, so you can still draw inside them. With the Text tool, click text to edit it, or drag it to move it.

## Changing an annotation

- **Move:** drag it with any tool, or select it and press the arrow keys (hold ⇧ to move 10 points).
- **Resize:** drag its handles, or press ⌥ with the arrow keys. Hold ⇧ Shift as you drag for a square, a circle or a straight arrow.
- **Delete:** press Delete.
- **Style:** change its color, size and shadow in the inspector. See [Styling Annotations](help:styling).

## Spotlight

![A spotlight around the capture settings, with the rest of the screenshot dimmed.](images/spotlight.png)

Everything in the picture outside the spotlight is dimmed. While a spotlight is selected, or the Spotlight tool is chosen, press a number to set how much: **1** dims slightly, **5** is the usual amount and **9** is nearly black. The **Dimming** slider in the inspector does the same.

Draw more than one to light up several parts. All the spotlights in a step share the same dimming.

To outline the part that's lit, turn on **Border** in the inspector. Then choose its color, thickness, corner radius and shadow, and whether the line is solid, dashed or dotted. Each spotlight can have its own border.

Guides that use a spotlight need a version of StepGuide that has this tool; version 0.5 can't open them.

## Magnifier

![A magnifier over the capture shortcut, showing its keys larger inside a red circle.](images/magnifier.png)

A magnifier enlarges the part of the picture at its center. In the inspector, set the **Magnification**, from 1.25 to 3 times, and the line around the circle: its color, thickness, and whether it's solid, dashed or dotted.

The enlarged part covers a little of what's just around it, as a real magnifying glass does. If something under a magnifier is blurred, it stays blurred.

Guides that use a magnifier need a version of StepGuide that has this tool; version 0.8 can't open them.

## In front or behind

When annotations overlap, the newest is in front. To change that, select one and use the **Arrange** buttons in the inspector, or **Step > Arrange Annotation** in the menu bar:

- **Bring to Front** and **Send to Back** move it past all the others.
- **Bring Forward** and **Send Backward** move it past one at a time.

Counters keep their numbers when you do this.

A picture can cover annotations too: see [Working With Images](help:images). To get one back on top, press Tab until it's selected, then click **Bring to Front**.

Blur, spotlights and magnifiers always sit right on the picture, under every other annotation, so arrows and counters drawn over them stay sharp and bright.
