import AppKit
import SwiftUI

/// Marks the canvas's place in the window's Tab order. SwiftUI doesn't move focus when the canvas
/// passes on a Tab, and AppKit alone would start again from the top of the step, so Tab leaves
/// from this invisible view instead.
@MainActor
final class TabAnchor {
    fileprivate let view = NSView()

    func leave(backwards: Bool) {
        guard let window = view.window else { return }
        guard backwards else { window.selectKeyView(following: view); return }
        let canvas = window.firstResponder
        window.selectKeyView(preceding: view)
        // The canvas itself can be the stop just before this view; go on to the one before it. It may
        // be a different object from the one that had focus, so its height on the page counts too.
        // (Its left edge can't be trusted: it ignores the sidebar.)
        guard let stop = window.firstResponder as? NSView else { return }
        let here = view.convert(view.bounds, to: nil).insetBy(dx: 0, dy: -4), there = stop.convert(stop.bounds, to: nil)
        if stop === canvas || (!(stop is NSText) && here.minY <= there.minY && there.maxY <= here.maxY) {
            window.selectPreviousKeyView(nil)
        }
    }
}

private struct TabAnchorView: NSViewRepresentable {
    let anchor: TabAnchor
    func makeNSView(context: Context) -> NSView { anchor.view }
    func updateNSView(_ nsView: NSView, context: Context) {}
}

/// The picture's right-click menu. The canvas's drag gesture gets Control-clicks first and swallowed every
/// other one (with SwiftUI's own `contextMenu` too), so those are caught before they reach it.
private struct CanvasMenu: NSViewRepresentable {
    let editor: EditorState

    final class MenuView: NSView {
        var editor: EditorState?
        private var monitor: Any?

        /// Every click goes to the canvas, except those caught below.
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.rightMouseDown, .leftMouseDown]) { [weak self] event in
                guard let self, let window = self.window, event.window === window, window.attachedSheet == nil,
                      event.type == .rightMouseDown || event.modifierFlags.contains(.control),
                      self.editor?.editingTextID == nil,   // The text being typed has a menu of its own.
                      window.contentLayoutRect.contains(event.locationInWindow),   // Not the toolbar over it.
                      self.visibleRect.contains(self.convert(event.locationInWindow, from: nil)),
                      let menu = self.menu(for: event) else { return event }
                NSMenu.popUpContextMenu(menu, with: event, for: self)
                return nil
            }
        }

        override func menu(for event: NSEvent) -> NSMenu? {
            let menu = NSMenu()
            menu.addItem(withTitle: "Copy Image", action: #selector(copyImage), keyEquivalent: "").target = self
            return menu
        }

        @objc private func copyImage() { editor?.copyStepImage() }
    }

    func makeNSView(context: Context) -> MenuView { MenuView() }
    func updateNSView(_ view: MenuView, context: Context) { view.editor = editor }
}

/// The step's image canvas: draws with the shared renderer, handles mouse and keyboard editing,
/// and exposes every annotation to VoiceOver as its own element.
struct CanvasView: View {
    let step: Step
    @Bindable var editor: EditorState
    let availableWidth: CGFloat

    @State private var draft: StepCanvas?
    @State private var drag: DragMode?
    /// The step being dragged in and its canvas when the drag began. If either has changed since (a new
    /// screenshot arrived, or another step was chosen), the drag is dropped rather than saved over it.
    @State private var dragBase: DragBase?
    @GestureState private var pressing = false
    @State private var hoveringMovable = false
    @FocusState private var focused: Bool
    @FocusState private var textEditorFocused: Bool
    @State private var baseLayer = BaseLayerCache()
    @State private var tabAnchor = TabAnchor()
    @Environment(\.displayScale) private var displayScale

    private enum DragMode {
        /// Pressed with a shape's tool, but not dragged yet (the distance that counts as dragging).
        case waiting(Annotation, CGFloat)
        case create(UUID)
        case move(UUID, Annotation)
        case resize(Annotation, Int)
        case moveImage(UUID, CGRect, [Annotation])
        /// Dragging an image's corner handle: original frame, which corner, annotations on it.
        case resizeImage(UUID, CGRect, Int, [Annotation])
        case crop(CGRect)
        case none
    }

    private struct DragBase: Equatable { var step: UUID; var canvas: StepCanvas }

    private var canvas: StepCanvas {
        guard let draft, dragBase == DragBase(step: step.id, canvas: step.canvas) else { return step.canvas }
        return draft
    }
    private var zoom: CGFloat {
        guard canvas.size.width > 0 else { return 1 }
        return min(1, max(0.1, availableWidth / canvas.size.width))
    }

    var body: some View {
        let c = canvas
        let z = zoom
        let texts = OCRStore.shared.canvasTexts(step.canvas, images: editor.doc.images)

        ZStack(alignment: .topLeading) {
            // The background, images, blur, spotlights and magnifiers are drawn once into a cached picture at screen
            // resolution; only the annotations are redrawn while one is being dragged.
            let base = baseLayer.image(step: step, canvas: c, images: editor.doc.images, pixelScale: z * displayScale)
            Canvas { ctx, _ in
                ctx.scaleBy(x: z, y: z)
                // The annotation being typed into is drawn by the text field instead.
                var shown = c
                if let id = editor.editingTextID { shown.annotations.removeAll { $0.id == id } }
                let renderer = CanvasRenderer(step: step, canvas: shown, images: editor.doc.images, screenScale: z * displayScale)
                ctx.withCGContext { cg in
                    if let base {
                        CanvasRenderer.drawImage(base, in: CGRect(origin: .zero, size: c.size), ctx: cg)
                    } else {
                        renderer.drawBase(in: cg)
                    }
                    renderer.drawAnnotations(in: cg)
                }
            }
            .frame(width: c.size.width * z, height: c.size.height * z)
            .accessibilityHidden(true)

            selectionOverlay(c, zoom: z)
            cropOverlay(zoom: z)
            imageAccessibilityElements(c, zoom: z)
            accessibilityElements(c, zoom: z, texts: texts)
        }
        .frame(width: c.size.width * z, height: c.size.height * z, alignment: .topLeading)
        .clipShape(Rectangle())
        .overlay(Rectangle().strokeBorder(focused ? Color.accentColor : Color.secondary.opacity(0.3), lineWidth: focused ? 2 : 1))
        .contentShape(Rectangle())
        .gesture(dragGesture(zoom: z))
        .overlay { CanvasMenu(editor: editor).accessibilityHidden(true) }
        // A drag that's interrupted never ends properly; don't leave its unfinished canvas behind.
        .onChange(of: pressing) { if !pressing { draft = nil; drag = nil; dragBase = nil } }
        .onContinuousHover { phase in
            // An open hand over an annotation shows it can be dragged, whichever tool is chosen.
            guard case let .active(loc) = phase, editor.tool != .crop, drag == nil else {
                if hoveringMovable { NSCursor.arrow.set(); hoveringMovable = false }
                return
            }
            let p = CGPoint(x: loc.x / z, y: loc.y / z)
            let over = CanvasGeometry.hitTest(p, in: c, tolerance: 5 / z, outlineOnly: editor.tool != .select) != nil
            if over { NSCursor.openHand.set() } else if hoveringMovable { NSCursor.arrow.set() }
            hoveringMovable = over
        }
        .background(TabAnchorView(anchor: tabAnchor).accessibilityHidden(true))
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        .onDeleteCommand { editor.deleteSelection() }
        .onMoveCommand { dir in
            let flags = NSEvent.modifierFlags
            let amount: CGFloat = flags.contains(.shift) ? 10 : 1
            var dx: CGFloat = 0, dy: CGFloat = 0
            switch dir {
            case .left: dx = -amount
            case .right: dx = amount
            case .up: dy = -amount
            case .down: dy = amount
            @unknown default: break
            }
            editor.nudge(dx: dx, dy: dy, resize: flags.contains(.option))
        }
        // Shift-Tab arrives as its own character ("back tab"), not as Tab.
        .onKeyPress(keys: [.tab, "\u{19}"]) { press in
            let backwards = press.key != .tab || press.modifiers.contains(.shift)
            // After the last annotation (or before the first, with Shift) Tab leaves the canvas,
            // so nobody using only the keyboard gets stuck here.
            if !editor.cycleSelection(backwards: backwards) { tabAnchor.leave(backwards: backwards) }
            return .handled
        }
        .onKeyPress(.escape) {
            if editor.selectedAnnotationID != nil || editor.selectedImageID != nil {
                editor.selectedAnnotationID = nil; editor.selectedImageID = nil
            } else { editor.tool = .select }
            return .handled
        }
        .onKeyPress(.return) {
            // Return edits a selected text annotation…
            if editor.tool == .select, let a = editor.selectedAnnotation, a.kind == .text {
                editor.beginEditingText(a.id)
                return .handled
            }
            // …or places the current tool's annotation in the middle, ready to nudge with the arrow keys.
            guard let kind = editor.tool.kind else { return .ignored }
            let mid = CGPoint(x: c.size.width / 2, y: c.size.height / 2)
            editor.place(kind, at: CGRect(x: mid.x - 50, y: mid.y - 15, width: 100, height: 30))
            return .handled
        }
        .onKeyPress { press in
            guard press.modifiers.isEmpty || press.modifiers == .shift,
                  let ch = press.characters.lowercased().first else { return .ignored }
            return editor.pressedKey(ch) ? .handled : .ignored
        }
        // Outside the canvas's key handlers, so typing goes to the text field, not the tool keys.
        .overlay(alignment: .topLeading) { textEditor(c, zoom: z) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Canvas")
        .accessibilityValue("\(c.images.count) image\(c.images.count == 1 ? "" : "s"), \(c.annotations.count) annotation\(c.annotations.count == 1 ? "" : "s"). Tool: \(editor.tool.label)")
        .accessibilityHint("Tab moves between annotations. Arrow keys move the selection; Option-arrow resizes. Return adds the current tool's annotation.")
    }

    // MARK: Overlays

    @ViewBuilder
    private func textEditor(_ c: StepCanvas, zoom z: CGFloat) -> some View {
        if let id = editor.editingTextID, let a = c.annotations.first(where: { $0.id == id }) {
            let b = CanvasGeometry.bounds(of: a)
            TextField("Type text", text: $editor.editingTextDraft, axis: .vertical)
                .textFieldStyle(.plain)
                // Same size and weight as the drawn text, at the canvas's zoom.
                .font(.system(size: max(11, a.style.fontSize * z), weight: .semibold))
                .padding(CanvasGeometry.textPadding * z)
                .frame(minWidth: max(140, b.width * z), alignment: .topLeading)
                .fixedSize(horizontal: true, vertical: true)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 4))
                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color.accentColor, lineWidth: 2))
                .offset(x: b.minX * z, y: b.minY * z)
                .focused($textEditorFocused)
                .onSubmit { commitTextEdit() }
                .onExitCommand { commitTextEdit() }
                .onChange(of: textEditorFocused) { if !textEditorFocused { commitTextEdit() } }
                .onAppear { textEditorFocused = true }
                .accessibilityLabel("Text annotation")
                .accessibilityHint("Type the text. Return saves it; Option-Return adds a new line.")
                .id(id)
        }
    }

    private func commitTextEdit() {
        guard editor.editingTextID != nil else { return }
        editor.commitPendingTextEdit()
        focused = true
    }

    @ViewBuilder
    private func selectionOverlay(_ c: StepCanvas, zoom z: CGFloat) -> some View {
        if let a = c.annotations.first(where: { $0.id == editor.selectedAnnotationID }) {
            let b = CanvasGeometry.bounds(of: a)
            Rectangle()
                .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                .frame(width: b.width * z + 8, height: b.height * z + 8)
                .offset(x: b.minX * z - 4, y: b.minY * z - 4)
                .allowsHitTesting(false)
            ForEach(Array(CanvasGeometry.handles(of: a).enumerated()), id: \.offset) { _, p in
                Circle().fill(.white).overlay(Circle().stroke(Color.accentColor, lineWidth: 1.5))
                    .frame(width: 10, height: 10)
                    .offset(x: p.x * z - 5, y: p.y * z - 5)
                    .allowsHitTesting(false)
            }
        } else if let img = c.images.first(where: { $0.id == editor.selectedImageID }) {
            Rectangle()
                .strokeBorder(Color.accentColor, lineWidth: 2)
                .frame(width: img.frame.width * z, height: img.frame.height * z)
                .offset(x: img.frame.minX * z, y: img.frame.minY * z)
                .allowsHitTesting(false)
            ForEach(Array(Self.corners(of: img.frame).enumerated()), id: \.offset) { _, p in
                Rectangle().fill(.white).overlay(Rectangle().stroke(Color.accentColor, lineWidth: 1.5))
                    .frame(width: 10, height: 10)
                    .offset(x: p.x * z - 5, y: p.y * z - 5)
                    .allowsHitTesting(false)
            }
        }
    }

    @ViewBuilder
    private func cropOverlay(zoom z: CGFloat) -> some View {
        if case let .crop(r) = drag, r.width > 0 {
            Rectangle()
                .fill(Color.accentColor.opacity(0.12))
                .overlay(Rectangle().strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 1.5, dash: [6, 4])))
                .frame(width: r.width * z, height: r.height * z)
                .offset(x: r.minX * z, y: r.minY * z)
                .allowsHitTesting(false)
        }
    }

    /// The images, before the annotations on them, so VoiceOver can select one and reach its
    /// settings in the right sidebar.
    private func imageAccessibilityElements(_ c: StepCanvas, zoom z: CGFloat) -> some View {
        ForEach(Array(c.images.enumerated()), id: \.element.id) { i, img in
            Rectangle()
                .fill(Color.white.opacity(0.001))
                .frame(width: max(4, img.frame.width * z), height: max(4, img.frame.height * z))
                .offset(x: img.frame.minX * z, y: img.frame.minY * z)
                .allowsHitTesting(false)
                .accessibilityElement()
                .accessibilityLabel(c.images.count == 1 ? "Image" : "Image \(i + 1) of \(c.images.count)")
                .accessibilityHint("Selects the image and shows its settings in the inspector")
                .accessibilityAddTraits(img.id == editor.selectedImageID ? [.isButton, .isSelected] : .isButton)
                .accessibilityAction {
                    editor.commitPendingTextEdit()
                    editor.selectedAnnotationID = nil
                    editor.selectedImageID = img.id
                    focused = true
                }
                .accessibilitySortPriority(Double(c.annotations.count + c.images.count - i))
        }
    }

    private func accessibilityElements(_ c: StepCanvas, zoom z: CGFloat, texts: [(text: String, rect: CGRect)]) -> some View {
        ForEach(Array(CanvasGeometry.readingOrder(c.annotations).enumerated()), id: \.element.id) { i, a in
            let b = CanvasGeometry.bounds(of: a)
            let selected = a.id == editor.selectedAnnotationID
            Rectangle()
                .fill(Color.white.opacity(0.001))
                .frame(width: max(4, b.width * z), height: max(4, b.height * z))
                .offset(x: b.minX * z, y: b.minY * z)
                .allowsHitTesting(false)
                .accessibilityElement()
                .accessibilityLabel(AnnotationDescriber.describe(a, step: step, texts: texts))
                .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
                .accessibilityAction { select(a) }
                .accessibilityAction(named: "Delete") { select(a); editor.deleteSelection() }
                .accessibilityAction(named: "Move left 10 points") { select(a); editor.nudge(dx: -10, dy: 0) }
                .accessibilityAction(named: "Move right 10 points") { select(a); editor.nudge(dx: 10, dy: 0) }
                .accessibilityAction(named: "Move up 10 points") { select(a); editor.nudge(dx: 0, dy: -10) }
                .accessibilityAction(named: "Move down 10 points") { select(a); editor.nudge(dx: 0, dy: 10) }
                .accessibilityAction(named: "Make larger") { select(a); editor.nudge(dx: 8, dy: 8, resize: true) }
                .accessibilityAction(named: "Make smaller") { select(a); editor.nudge(dx: -8, dy: -8, resize: true) }
                .modifier(LayerActions(canArrange: !a.kind.isPictureEffect && c.arrangeable.count > 1, editor: editor, select: { select(a) }))
                .modifier(TextActions(isText: a.kind == .text, edit: { editor.beginEditingText(a.id) }))
                .modifier(CounterActions(isCounter: a.kind == .counter, editor: editor, select: { select(a) }))
                .accessibilitySortPriority(Double(c.annotations.count - i))
        }
    }

    private func select(_ a: Annotation) {
        editor.selectedAnnotationID = a.id
        editor.selectedImageID = nil
        focused = true
    }

    // MARK: Mouse

    private func dragGesture(zoom z: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($pressing) { _, pressing, _ in pressing = true }
            .onChanged { v in
                let start = CGPoint(x: v.startLocation.x / z, y: v.startLocation.y / z)
                let cur = CGPoint(x: v.location.x / z, y: v.location.y / z)
                if drag == nil { begin(at: start, zoom: z) }
                update(start: start, current: cur)
            }
            .onEnded { v in
                let start = CGPoint(x: v.startLocation.x / z, y: v.startLocation.y / z)
                let cur = CGPoint(x: v.location.x / z, y: v.location.y / z)
                finish(start: start, current: cur)
            }
    }

    /// Top left, top right, bottom left, bottom right.
    static func corners(of r: CGRect) -> [CGPoint] {
        [CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.minX, y: r.maxY), CGPoint(x: r.maxX, y: r.maxY)]
    }

    private func begin(at p: CGPoint, zoom z: CGFloat) {
        // Clicking anywhere on the canvas saves text being typed first, and the drag then starts
        // from the saved canvas, so the typed text isn't overwritten by the old "Text".
        editor.commitPendingTextEdit()
        focused = true
        var c = editor.currentStep?.canvas ?? step.canvas
        dragBase = DragBase(step: editor.currentStep?.id ?? step.id, canvas: c)
        // The handles of the selected annotation can be dragged whichever tool is chosen, so a
        // just-drawn arrow can be adjusted without switching to the Select tool.
        if editor.tool != .crop, let sel = c.annotations.first(where: { $0.id == editor.selectedAnnotationID }),
           let h = CanvasGeometry.handles(of: sel).firstIndex(where: { hypot($0.x - p.x, $0.y - p.y) <= 8 / z }) {
            drag = .resize(sel, h)
            draft = c
            return
        }
        // Likewise the corner handles of the selected image resize it.
        if editor.tool != .crop, let img = c.images.first(where: { $0.id == editor.selectedImageID }),
           let corner = Self.corners(of: img.frame).firstIndex(where: { hypot($0.x - p.x, $0.y - p.y) <= 8 / z }) {
            let riders = c.annotationIDs(on: img.id)
            drag = .resizeImage(img.id, img.frame, corner, c.annotations.filter { riders.contains($0.id) })
            draft = c
            return
        }
        switch editor.tool {
        case .select:
            if let id = CanvasGeometry.hitTest(p, in: c, tolerance: 5 / z),
                      let a = c.annotations.first(where: { $0.id == id }) {
                if a.kind == .text, (NSApp.currentEvent?.clickCount ?? 1) >= 2 {
                    editor.beginEditingText(id)
                    drag = DragMode.none
                    return
                }
                editor.selectedAnnotationID = id
                editor.selectedImageID = nil
                drag = .move(id, a)
            } else if let img = c.images.last(where: { $0.frame.contains(p) }) {
                editor.selectedAnnotationID = nil
                editor.selectedImageID = img.id
                let riders = c.annotationIDs(on: img.id)
                drag = .moveImage(img.id, img.frame, c.annotations.filter { riders.contains($0.id) })
            } else {
                editor.selectedAnnotationID = nil
                editor.selectedImageID = nil
                drag = DragMode.none
            }
        case .crop:
            drag = .crop(.zero)
        default:
            guard let kind = editor.tool.kind else { return }
            // Pressing on an annotation that's already there moves it, whichever tool is chosen,
            // so there's no need to switch to the Select tool. A click on text without dragging
            // edits it (handled in finish).
            if let id = CanvasGeometry.hitTest(p, in: c, tolerance: 5 / z, outlineOnly: true),
               let a = c.annotations.first(where: { $0.id == id }) {
                if a.kind == .text, (NSApp.currentEvent?.clickCount ?? 1) >= 2 {
                    editor.beginEditingText(id)
                    drag = DragMode.none
                    return
                }
                editor.selectedAnnotationID = id
                editor.selectedImageID = nil
                drag = .move(id, a)
                draft = c
                return
            }
            var a = Annotation(kind: kind, start: p, end: p, style: PresetStore.shared.style(for: kind))
            if kind == .text { a.text = "Text" }
            // Only text and counters are added with a click. Everything else has to be dragged out.
            guard kind == .text || kind == .counter else {
                editor.selectedAnnotationID = nil
                editor.selectedImageID = nil
                drag = .waiting(a, 4 / z)
                draft = c
                return
            }
            c.annotations.append(a)
            editor.selectedAnnotationID = a.id
            editor.selectedImageID = nil
            drag = .create(a.id)
        }
        draft = c
    }

    private func update(start: CGPoint, current: CGPoint) {
        guard var c = draft, var mode = drag else { return }
        let d = CGSize(width: current.x - start.x, height: current.y - start.y)
        if case let .waiting(a, distance) = mode {
            guard hypot(d.width, d.height) >= distance else { return }
            c.annotations.append(a)
            editor.selectedAnnotationID = a.id
            mode = .create(a.id)
            drag = mode
        }
        let shift = NSEvent.modifierFlags.contains(.shift)
        switch mode {
        case let .create(id):
            if let i = c.annotations.firstIndex(where: { $0.id == id }) {
                if [.counter, .text].contains(c.annotations[i].kind) { c.annotations[i].start = current }
                else { c.annotations[i].end = shift || c.annotations[i].kind.isAlwaysEven ? CanvasGeometry.constrained(from: start, to: current, kind: c.annotations[i].kind) : current }
            }
        case let .move(id, original):
            if let i = c.annotations.firstIndex(where: { $0.id == id }) {
                var a = original; a.offset(by: d); c.annotations[i] = a
            }
        case let .resize(original, h):
            // Always from the original, so the opposite corner stays put even when dragged past.
            if let i = c.annotations.firstIndex(where: { $0.id == original.id }) {
                var a = original
                CanvasGeometry.moveHandle(h, of: &a, to: current, constrain: shift)
                c.annotations[i] = a
            }
        case let .moveImage(id, frame, riders):
            if let i = c.images.firstIndex(where: { $0.id == id }) {
                c.images[i].frame = frame.offsetBy(dx: d.width, dy: d.height)
            }
            // Annotations on the image move with it.
            for original in riders {
                if let j = c.annotations.firstIndex(where: { $0.id == original.id }) {
                    var a = original; a.offset(by: d); c.annotations[j] = a
                }
            }
        case let .resizeImage(id, frame, corner, riders):
            // Keep the picture's proportions; the opposite corner stays put.
            let anchor = Self.corners(of: frame)[3 - corner]
            let k = max(40, abs(current.x - anchor.x)) / max(frame.width, 1)
            let size = CGSize(width: frame.width * k, height: frame.height * k)
            let origin = CGPoint(x: corner == 0 || corner == 2 ? anchor.x - size.width : anchor.x,
                                 y: corner == 0 || corner == 1 ? anchor.y - size.height : anchor.y)
            if let i = c.images.firstIndex(where: { $0.id == id }) { c.images[i].frame = CGRect(origin: origin, size: size) }
            func scaled(_ p: CGPoint) -> CGPoint {
                CGPoint(x: origin.x + (p.x - frame.minX) * k, y: origin.y + (p.y - frame.minY) * k)
            }
            for original in riders {
                if let j = c.annotations.firstIndex(where: { $0.id == original.id }) {
                    c.annotations[j].start = scaled(original.start)
                    c.annotations[j].end = scaled(original.end)
                }
            }
        case .crop:
            drag = .crop(CGRect(x: min(start.x, current.x), y: min(start.y, current.y),
                                width: abs(d.width), height: abs(d.height)))
        case .waiting, .none: break
        }
        draft = c
    }

    /// A spotlight drawn past the edge stops at the edge, where its handles can be reached.
    private func keepOnCanvas(_ a: inout Annotation, _ c: StepCanvas) {
        guard a.kind == .spotlight else { return }
        let r = a.rect.intersection(CGRect(origin: .zero, size: c.size))
        guard !r.isNull, r.width > 4, r.height > 4 else { return }
        a.start = r.origin; a.end = CGPoint(x: r.maxX, y: r.maxY)
    }

    private func finish(start: CGPoint, current: CGPoint) {
        defer { draft = nil; drag = nil; dragBase = nil }
        guard var c = draft, let mode = drag, let now = editor.currentStep,
              dragBase == DragBase(step: now.id, canvas: now.canvas) else { return }
        switch mode {
        case let .create(id):
            guard let i = c.annotations.firstIndex(where: { $0.id == id }) else { return }
            var a = c.annotations[i]
            // Dragged out and back again: nothing to add.
            if a.kind != .text, a.kind != .counter, hypot(current.x - start.x, current.y - start.y) < 4 {
                editor.selectedAnnotationID = nil
                return
            }
            keepOnCanvas(&a, c)
            c.annotations.remove(at: i)
            editor.updateStep { $0.canvas = c }
            editor.addAnnotation(a)
            return
        case let .crop(r):
            editor.crop(to: r)
            return
        case .waiting, .none:
            return
        case let .move(id, original):
            // With the Text tool, a click on text (no drag) edits it, as it did before text could be moved.
            if editor.tool == .text, original.kind == .text, hypot(current.x - start.x, current.y - start.y) < 3 {
                editor.beginEditingText(id)
                return
            }
        case let .resize(original, _):
            if let i = c.annotations.firstIndex(where: { $0.id == original.id }) { keepOnCanvas(&c.annotations[i], c) }
        default:
            break
        }
        // The canvas grows or shrinks to fit what was moved.
        c.fitContent()
        if c != now.canvas { editor.updateStep { $0.canvas = c } }
    }
}

private struct TextActions: ViewModifier {
    let isText: Bool
    let edit: () -> Void
    func body(content: Content) -> some View {
        if isText { content.accessibilityAction(named: "Edit text", edit) } else { content }
    }
}

private struct LayerActions: ViewModifier {
    let canArrange: Bool
    let editor: EditorState
    let select: () -> Void
    func body(content: Content) -> some View {
        if canArrange {
            content
                .accessibilityAction(named: "Bring to front") { select(); editor.moveSelectedAnnotation(.front) }
                .accessibilityAction(named: "Bring forward") { select(); editor.moveSelectedAnnotation(.forward) }
                .accessibilityAction(named: "Send backward") { select(); editor.moveSelectedAnnotation(.backward) }
                .accessibilityAction(named: "Send to back") { select(); editor.moveSelectedAnnotation(.back) }
        } else {
            content
        }
    }
}

private struct CounterActions: ViewModifier {
    let isCounter: Bool
    let editor: EditorState
    let select: () -> Void
    func body(content: Content) -> some View {
        if isCounter {
            content
                .accessibilityAction(named: "Move earlier in sequence") { select(); editor.moveCounter(-1) }
                .accessibilityAction(named: "Move later in sequence") { select(); editor.moveCounter(1) }
        } else {
            content
        }
    }
}

/// The last rendered base layer (background, images, blur, spotlights, magnifiers) of a canvas, reused until one of
/// those changes. A class, so filling it while SwiftUI draws doesn't count as a state change.
final class BaseLayerCache {
    private struct Key: Hashable {
        var size: CGSize
        var background: RGBA
        var images: [PlacedImage]
        var effects: [Annotation]
        var pixelScale: CGFloat
    }
    private var key: Key?
    private var cached: CGImage?

    func image(step: Step, canvas: StepCanvas, images: [String: Data], pixelScale: CGFloat) -> CGImage? {
        let k = Key(size: canvas.size, background: canvas.background, images: canvas.images,
                    effects: canvas.annotations.filter(\.kind.isPictureEffect), pixelScale: pixelScale)
        if k == key, let cached { return cached }
        let w = Int(ceil(canvas.size.width * pixelScale)), h = Int(ceil(canvas.size.height * pixelScale))
        guard w > 0, h > 0, w * h < 40_000_000,
              let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        ctx.translateBy(x: 0, y: CGFloat(h))
        ctx.scaleBy(x: pixelScale, y: -pixelScale)
        ctx.interpolationQuality = .high
        CanvasRenderer(step: step, canvas: canvas, images: images, screenScale: pixelScale).drawBase(in: ctx)
        key = k
        cached = ctx.makeImage()
        return cached
    }
}
