import AppKit
import SwiftUI

enum Tool: String, CaseIterable, Identifiable {
    case select, arrow, rectangle, ellipse, highlight, text, counter, blur, spotlight, magnifier, crop
    var id: String { rawValue }

    var kind: AnnotationKind? { AnnotationKind(rawValue: rawValue) }

    var label: String {
        switch self {
        case .select: "Select"
        case .crop: "Crop"
        default: kind!.displayName
        }
    }

    var symbol: String {
        switch self {
        case .select: "cursorarrow"
        case .crop: "crop"
        default: kind!.symbol
        }
    }

    /// Single-key shortcut on the canvas.
    var key: Character {
        switch self {
        case .select: "v"
        case .arrow: "a"
        case .rectangle: "r"
        case .ellipse: "o"
        case .highlight: "h"
        case .text: "t"
        case .counter: "n"
        case .blur: "b"
        case .spotlight: "s"
        case .magnifier: "m"
        case .crop: "c"
        }
    }
}

enum CaptureIntent { case newStep, replaceImage, addImage }

/// Per-window editing state, plus every action that changes the document.
@MainActor @Observable
final class EditorState {
    static let overviewID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!

    var selectedStepID: UUID? = EditorState.overviewID
    var selectedAnnotationID: UUID?
    var selectedImageID: UUID?
    var tool: Tool = .select
    var showInspector = true
    /// How many annotation tools the toolbar has room for; the rest are in a menu beside them.
    var toolsShown = Tool.allCases.count
    @ObservationIgnored var toolbarSpace: CGFloat = 0
    @ObservationIgnored var toolbarSettling: Task<Void, Never>?
    var sidebar = NavigationSplitViewVisibility.automatic
    var showPreview = false
    var showPlaceAtText = false
    /// The stop of the tour being shown, if any.
    var tour: Tour?
    var focusAnnotationText = false
    /// The text annotation being typed into on the canvas, if any.
    var editingTextID: UUID?
    /// What's typed in the on-canvas text editor, kept here so it's saved however editing ends:
    /// Return, clicking elsewhere, starting another text box or choosing another step.
    var editingTextDraft = ""
    var presetNameRequest = false

    @ObservationIgnored var document: Binding<GuideDocument>!
    @ObservationIgnored var fileURL: URL?
    @ObservationIgnored weak var window: NSWindow?
    /// Bumped whenever the document changes (edits, undo, redo). The document lives in a
    /// binding that Observation can't see, so `doc` reads this to make views that show the
    /// document redraw when it changes.
    var revision = 0

    func documentDidChange() {
        revision &+= 1
        keepStepSelected()
    }

    /// The steps in order, as of the last change, to tell what Undo took away or brought back.
    @ObservationIgnored private var lastOrder: [UUID] = []

    /// Undo can take away the selected step, or bring back a deleted one. Selects the step before the one that
    /// went (or the one after, if it was first), so the next capture goes there and not to the end of the
    /// guide, and selects a step that came back.
    private func keepStepSelected() {
        let order = doc.guide.steps.map(\.id), old = lastOrder
        lastOrder = order
        guard let selected = selectedStepID, order != old else { return }
        if selected != Self.overviewID, !order.contains(selected) {
            let i = old.firstIndex(of: selected) ?? old.count
            select(step: old[..<i].last(where: order.contains) ?? old[i...].first(where: order.contains) ?? order.last ?? Self.overviewID)
        } else if !old.isEmpty, let back = order.first(where: { !old.contains($0) }), old.contains(selected) || selected == Self.overviewID {
            select(step: back)
        }
    }

    // MARK: Undo

    /// Title fields keep an Undo history of their own, which knows nothing about steps, so with the cursor in
    /// one, Undo wouldn't bring back a deleted step. In a guide, Undo always uses the guide's history, which
    /// includes typing. Text being typed on the picture isn't in the guide yet, so that has its own.
    static func undo(_ editor: EditorState?, redo: Bool) {
        if let editor, editor.editingTextID == nil, let window = editor.window, window.isKeyWindow, window.attachedSheet == nil,
           let manager = window.undoManager {
            guard redo ? manager.canRedo : manager.canUndo else { NSSound.beep(); return }
            if redo { manager.redo() } else { manager.undo() }
        } else if !NSApp.sendAction(Selector((redo ? "redo:" : "undo:")), to: nil, from: nil) {
            NSSound.beep()
        }
    }

    func attach(_ binding: Binding<GuideDocument>, fileURL: URL?) {
        document = binding
        self.fileURL = fileURL
    }

    // MARK: Lookups

    var doc: GuideDocument {
        _ = revision
        return document.wrappedValue
    }
    var stepIndex: Int? { doc.guide.steps.firstIndex { $0.id == selectedStepID } }
    var currentStep: Step? { stepIndex.map { doc.guide.steps[$0] } }
    var selectedAnnotation: Annotation? {
        currentStep?.canvas.annotations.first { $0.id == selectedAnnotationID }
    }

    func stepBinding(_ id: UUID) -> Binding<Step>? {
        guard doc.guide.steps.contains(where: { $0.id == id }) else { return nil }
        return Binding(
            get: { [weak self] in self?.doc.guide.steps.first { $0.id == id } ?? Step() },
            set: { [weak self] new in
                // A title field saves its text again when the cursor enters or leaves it. Saving what's there
                // already would be an Undo that does nothing.
                guard let self, let i = self.doc.guide.steps.firstIndex(where: { $0.id == id }), self.doc.guide.steps[i] != new else { return }
                self.document.wrappedValue.guide.steps[i] = new
                ActivityLog.compare(self, "typed in step \(ActivityLog.short(id))")
            })
    }

    /// For the guide's own text fields. Like `stepBinding`, leaves the guide alone when nothing changed.
    func guideText(_ path: WritableKeyPath<Guide, String>) -> Binding<String> {
        Binding(get: { [weak self] in self?.doc.guide[keyPath: path] ?? "" },
                set: { [weak self] new in
                    guard let self, self.doc.guide[keyPath: path] != new else { return }
                    self.document.wrappedValue.guide[keyPath: path] = new
                })
    }

    func updateStep(from caller: String = #function, _ body: (inout Step) -> Void) {
        defer { ActivityLog.compare(self, caller) }
        guard let i = stepIndex else { return }
        var s = doc.guide.steps[i]
        body(&s)
        if s != doc.guide.steps[i] { document.wrappedValue.guide.steps[i] = s }
    }

    /// Deselects the image or annotation, so the inspector shows the step's settings again.
    func clearCanvasSelection() {
        commitPendingTextEdit()
        selectedAnnotationID = nil
        selectedImageID = nil
    }

    func select(step id: UUID?) {
        commitPendingTextEdit()
        // Another step starts with the Select tool, so a click in its image doesn't draw with
        // whatever tool was used last.
        if id != selectedStepID {
            tool = .select
            // Otherwise the cursor would stay, and typing would go in the other step's title.
            if window?.firstResponder is NSText { window?.makeFirstResponder(nil) }
            ActivityLog.event("choosing step \(ActivityLog.short(id))", self)
        }
        selectedStepID = id
        selectedAnnotationID = nil
        selectedImageID = nil
    }

    // MARK: Steps

    func addStep(image: CapturedImage? = nil, title: String? = nil) {
        keepStepSelected()
        defer { endUndoStep() }
        var step = Step()
        step.title = title ?? image?.title ?? ""
        if let image, let placed = storeImage(image.data, at: .zero) {
            step.canvas.images = [placed]
            step.canvas.fitToContent()
        }
        if let i = stepIndex {
            step.level = doc.guide.steps[i].level
            document.wrappedValue.guide.steps.insert(step, at: i + 1)
        } else {
            document.wrappedValue.guide.steps.append(step)
        }
        select(step: step.id)
        announce(image == nil ? "Added a step" : "Added a step with a screenshot")
        if image != nil { autoDraftAltText(stepID: step.id) }
    }

    func deleteStep(_ id: UUID? = nil) {
        guard let id = id ?? selectedStepID, let i = doc.guide.steps.firstIndex(where: { $0.id == id }) else { return }
        document.wrappedValue.guide.steps.remove(at: i)
        endUndoStep()
        ActivityLog.compare(self, "deleteStep")
        let steps = doc.guide.steps
        select(step: steps.isEmpty ? Self.overviewID : steps[min(i, steps.count - 1)].id)
        announce("Step deleted. Command-Z undoes it.")
    }

    func duplicateStep() {
        guard let i = stepIndex else { return }
        var copy = doc.guide.steps[i]
        copy.id = UUID()
        copy.canvas.annotations = copy.canvas.annotations.map { var a = $0; a.id = UUID(); return a }
        let newIDs = Dictionary(uniqueKeysWithValues: copy.canvas.images.map { ($0.id, UUID()) })
        copy.canvas.images = copy.canvas.images.map { var p = $0; p.id = newIDs[p.id]!; return p }
        copy.canvas.annotations = copy.canvas.annotations.map { var a = $0; a.behindImage = a.behindImage.flatMap { newIDs[$0] }; return a }
        document.wrappedValue.guide.steps.insert(copy, at: i + 1)
        select(step: copy.id)
    }

    func indent(_ delta: Int) {
        guard let i = stepIndex else { return }
        let maxLevel = i == 0 ? 0 : doc.guide.steps[i - 1].level + 1
        let new = max(0, min(maxLevel, doc.guide.steps[i].level + delta))
        guard new != doc.guide.steps[i].level else { NSSound.beep(); return }
        document.wrappedValue.guide.steps[i].level = new
        // Children of a step that is outdented come with it.
        announce("Level \(new + 1)")
    }

    func moveStep(_ delta: Int) {
        guard let i = stepIndex else { return }
        let j = i + delta
        guard doc.guide.steps.indices.contains(j) else { NSSound.beep(); return }
        document.wrappedValue.guide.steps.swapAt(i, j)
        announce("Moved to position \(j + 1)")
    }

    func moveSteps(from: IndexSet, to: Int) {
        document.wrappedValue.guide.steps.move(fromOffsets: from, toOffset: to)
        ActivityLog.compare(self, "moveSteps")
    }

    func swapMediaPosition() {
        updateStep { $0.mediaPosition = $0.mediaPosition == .textAbove ? .textBelow : .textAbove }
        if let s = currentStep { announce(s.mediaPosition.displayName) }
    }

    /// Gives every step the same layout, as one change (so one Undo).
    func setLayoutForAllSteps(_ position: MediaPosition) {
        var steps = doc.guide.steps
        for i in steps.indices { steps[i].mediaPosition = position }
        if steps != doc.guide.steps { document.wrappedValue.guide.steps = steps }
        announce("All steps: \(position.displayName)")
    }

    // MARK: Images

    private func storeImage(_ raw: Data, at origin: CGPoint) -> PlacedImage? {
        guard let data = ImageStore.normalized(raw), let size = ImageStore.pointSize(of: data) else { return nil }
        let id = UUID().uuidString
        document.wrappedValue.images[id] = data
        return PlacedImage(imageID: id, frame: CGRect(origin: origin, size: size))
    }

    /// - Parameter target: The step an added or replacement image is for: the one that was selected when
    ///   the capture began, even if another is selected by now.
    func receive(_ shot: CapturedImage, intent: CaptureIntent, target: UUID? = nil) {
        keepStepSelected()
        if intent != .newStep, let target, target != selectedStepID, doc.guide.steps.contains(where: { $0.id == target }) {
            select(step: target)
        }
        ActivityLog.event("picture arrived, \(intent), for \(ActivityLog.short(target))", self)
        defer { endUndoStep(); ActivityLog.compare(self, "after \(intent)") }
        switch intent {
        case .newStep:
            addStep(image: shot)
        case .addImage:
            guard currentStep != nil else { addStep(image: shot); return }
            let bottom = currentStep!.canvas.images.map(\.frame.maxY).max().map { $0 + 20 } ?? 0
            guard let placed = storeImage(shot.data, at: CGPoint(x: 0, y: bottom)) else { return }
            updateStep { $0.canvas.images.append(placed); $0.canvas.fitContent() }
            selectedImageID = placed.id
            announce("Image added")
            if let id = currentStep?.id { autoDraftAltText(stepID: id) }
        case .replaceImage:
            guard let step = currentStep, !step.canvas.images.isEmpty else { addStep(image: shot); return }
            let target = step.canvas.images.first { $0.id == selectedImageID } ?? step.canvas.images[0]
            guard let placed = storeImage(shot.data, at: target.frame.origin) else { return }
            updateStep { s in
                if let i = s.canvas.images.firstIndex(where: { $0.id == target.id }) {
                    s.canvas.images[i].imageID = placed.imageID
                    s.canvas.images[i].frame.size = placed.frame.size
                }
                s.canvas.fitToContent()
            }
            announce("Image replaced")
            if let id = currentStep?.id { autoDraftAltText(stepID: id) }
        }
    }

    /// Makes the next change a separate Undo. Changes are grouped until macOS handles an event, and
    /// several captures can arrive without one, so a single Undo would remove them all.
    private func endUndoStep() {
        guard let event = NSEvent.otherEvent(with: .applicationDefined, location: .zero, modifierFlags: [], timestamp: 0,
                                             windowNumber: 0, context: nil, subtype: 0, data1: 0, data2: 0) else { return }
        NSApp.postEvent(event, atStart: false)
    }

    /// Where screenshots taken with the shortcut, and step images, are copied, and pictures pasted from. Tests use one of their own.
    @ObservationIgnored static var clipboard = NSPasteboard.general

    /// - Parameter copies: Also puts the screenshot on the clipboard, ready to paste in another app.
    func capture(_ mode: CaptureMode, intent: CaptureIntent, delay: Int = 0, copies: Bool = false) {
        let router = CaptureRouter.shared
        guard !router.isCapturing else { return }
        router.isCapturing = true
        let target = currentStep?.id
        ActivityLog.compare(self, "before capture")
        ActivityLog.event("capture began, \(intent)\(copies ? ", shortcut" : ""), StepGuide \(NSApp.isActive ? "in front" : "behind")", self)
        Task {
            let shot = await CaptureService.take(mode, delay)
            router.isCapturing = false
            if shot == nil { ActivityLog.event("capture canceled", self) }
            if let shot {
                if copies {
                    Self.clipboard.clearContents()
                    Self.clipboard.setData(shot.data, forType: .png)
                }
                receive(shot, intent: intent, target: target)
                // Come forward to show the new step, even when the shortcut was pressed in
                // another app (Settings can turn this off).
                if UserDefaults.standard.object(forKey: "activateAfterCapture") as? Bool ?? true {
                    await bringForward()
                }
            }
        }
    }

    /// Since macOS 14 an app can't push itself in front of the app you're using just by asking
    /// (NSApp.activate is a polite request that the front app may ignore), so after a capture taken
    /// from another app, StepGuide asks Launch Services to open it, the way the Dock and Finder do.
    private func bringForward() async {
        NSApp.unhide(nil)
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
        try? await Task.sleep(for: .milliseconds(150))
        guard !NSApp.isActive else { return }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        _ = try? await NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: config)
        window?.makeKeyAndOrderFront(nil)
    }

    func pasteImage(intent: CaptureIntent = .newStep) {
        let pb = Self.clipboard
        let data = pb.data(forType: .png) ?? pb.data(forType: .tiff)
            ?? (pb.readObjects(forClasses: [NSURL.self]) as? [URL])?.first.flatMap { try? Data(contentsOf: $0) }
        guard let data, ImageStore.decode(data) != nil else { NSSound.beep(); return }
        receive(CapturedImage(data: data, title: nil), intent: intent)
    }

    func importImageFiles(intent: CaptureIntent = .newStep) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = intent == .newStep
        guard panel.runModal() == .OK else { return }
        importImages(panel.urls, intent: intent)
    }

    /// Adds image files, from the open panel or dragged in from Finder. Returns false (and
    /// beeps) if none of them is an image.
    @discardableResult
    func importImages(_ urls: [URL], intent: CaptureIntent) -> Bool {
        var added = 0
        for url in urls {
            guard let data = try? Data(contentsOf: url), ImageStore.decode(data) != nil else { continue }
            receive(CapturedImage(data: data, title: url.deletingPathExtension().lastPathComponent), intent: intent)
            added += 1
        }
        if added == 0 { NSSound.beep() }
        return added > 0
    }

    func removeSelectedImage() {
        guard let id = selectedImageID else { return }
        updateStep { $0.canvas.removeImage(id) }
        selectedImageID = nil
        announce("Image removed")
    }

    /// Crops one image, leaving the rest of the canvas as it is.
    func cropImage(_ imageID: UUID, to rect: CGRect) {
        guard let step = currentStep, let img = step.canvas.images.first(where: { $0.id == imageID }),
              let cg = ImageStore.cgImage(id: img.imageID, data: doc.images[img.imageID]) else { return }
        let overlap = img.frame.intersection(rect).integral
        guard !overlap.isNull, overlap.width > 8, overlap.height > 8 else { NSSound.beep(); return }
        let sx = CGFloat(cg.width) / img.frame.width, sy = CGFloat(cg.height) / img.frame.height
        let px = CGRect(x: (overlap.minX - img.frame.minX) * sx, y: (overlap.minY - img.frame.minY) * sy,
                        width: overlap.width * sx, height: overlap.height * sy).integral
        guard let cropped = cg.cropping(to: px), let data = ImageStore.pngData(cropped, dpi: 72 * sx) else { return }
        let id = UUID().uuidString
        document.wrappedValue.images[id] = data
        updateStep { s in
            guard let i = s.canvas.images.firstIndex(where: { $0.id == imageID }) else { return }
            s.canvas.images[i].imageID = id
            s.canvas.images[i].frame = overlap
        }
        tool = .select
        announce("Image cropped")
    }

    /// Image stacking order: the last image in the list is drawn on top. Bringing one to the front
    /// also puts it over the annotations already there.
    func moveSelectedImage(toFront: Bool) {
        guard let id = selectedImageID, var canvas = currentStep?.canvas else { return }
        guard canvas.moveImage(id, toFront: toFront) else {
            NSSound.beep()
            announce(toFront ? "Already at the front" : "Already at the back")
            return
        }
        updateStep { $0.canvas = canvas }
        announce(toFront ? "Brought to front" : "Sent to back")
    }

    func arrangeImages(_ how: StepCanvas.Arrangement) {
        updateStep { $0.canvas.arrange(how) }
        announce(how == .sideBySide ? "Images side by side" : "Images stacked")
    }

    /// Crops the whole canvas (images and annotations) to a rectangle.
    func crop(to rect: CGRect) {
        guard let step = currentStep else { return }
        if let sel = selectedImageID, step.canvas.images.count > 1 { cropImage(sel, to: rect); return }
        let r = rect.intersection(CGRect(origin: .zero, size: step.canvas.size)).integral
        guard r.width > 8, r.height > 8 else { return }
        var canvas = step.canvas
        var newImages: [PlacedImage] = []
        for var img in canvas.images {
            let overlap = img.frame.intersection(r)
            guard !overlap.isNull, overlap.width > 1, overlap.height > 1,
                  let cg = ImageStore.cgImage(id: img.imageID, data: doc.images[img.imageID]) else { continue }
            let sx = CGFloat(cg.width) / img.frame.width, sy = CGFloat(cg.height) / img.frame.height
            let px = CGRect(x: (overlap.minX - img.frame.minX) * sx, y: (overlap.minY - img.frame.minY) * sy,
                            width: overlap.width * sx, height: overlap.height * sy).integral
            guard let cropped = cg.cropping(to: px), let data = ImageStore.pngData(cropped, dpi: 72 * sx) else { continue }
            let id = UUID().uuidString
            document.wrappedValue.images[id] = data
            img.imageID = id
            img.frame = CGRect(x: overlap.minX - r.minX, y: overlap.minY - r.minY, width: overlap.width, height: overlap.height)
            newImages.append(img)
        }
        for img in canvas.images where !newImages.contains(where: { $0.id == img.id }) { canvas.removeImage(img.id) }
        canvas.images = newImages
        canvas.annotations = canvas.annotations.map { var a = $0; a.offset(by: CGSize(width: -r.minX, height: -r.minY)); return a }
        canvas.size = r.size
        updateStep { $0.canvas = canvas }
        tool = .select
        announce("Cropped")
    }

    // MARK: Annotations

    /// Handles a key pressed while not typing: a letter chooses a tool, and 1 to 9 set how dark a
    /// spotlight makes the rest of the picture. Returns false if the key means nothing here.
    func pressedKey(_ ch: Character) -> Bool {
        if let n = ch.wholeNumberValue, (1...9).contains(n) {
            guard selectedAnnotation.map({ $0.kind == .spotlight }) ?? (tool == .spotlight) else { return false }
            setDimming(n)
            announce("Dimming \(n) of 9")
            return true
        }
        guard let t = Tool.allCases.first(where: { $0.key == ch }) else { return false }
        tool = t
        announce("\(t.label) tool")
        return true
    }

    /// The step's spotlight dimming, or what its first spotlight will have.
    var dimming: Int { currentStep?.canvas.dimming ?? PresetStore.shared.style(for: .spotlight).dimming }

    /// Changes every spotlight in the step, and the next one drawn.
    func setDimming(_ n: Int) {
        updateStep { $0.canvas.dimming = n }
        var style = PresetStore.shared.style(for: .spotlight)
        style.dimming = n
        PresetStore.shared.setDefault(style, for: .spotlight)
    }

    func addAnnotation(_ new: Annotation) {
        var a = new
        // Another spotlight matches the ones already in the step.
        if a.kind == .spotlight { a.style.dimming = dimming }
        updateStep { $0.canvas.annotations.append(a) }
        selectedAnnotationID = a.id
        selectedImageID = nil
        announceAdded(a)
        if a.kind == .text { beginEditingText(a.id) }
    }

    /// Opens the on-canvas editor for a text annotation.
    func beginEditingText(_ id: UUID) {
        if editingTextID != id { commitPendingTextEdit() }
        selectedAnnotationID = id
        selectedImageID = nil
        let current = currentStep?.canvas.annotations.first(where: { $0.id == id })?.text ?? ""
        editingTextDraft = current == "Text" ? "" : current
        editingTextID = id
    }

    /// Saves the text being typed, if any, and closes the editor.
    func commitPendingTextEdit() {
        guard let id = editingTextID else { return }
        finishEditingText(id, text: editingTextDraft)
    }

    /// Saves typed text. Text that's left empty deletes the annotation.
    func finishEditingText(_ id: UUID, text: String) {
        if editingTextID == id { editingTextID = nil }
        if text.isBlank {
            updateStep { $0.canvas.annotations.removeAll { $0.id == id } }
            if selectedAnnotationID == id { selectedAnnotationID = nil }
            announce("Empty text annotation removed")
        } else {
            updateAnnotation(id) { $0.text = text }
        }
    }

    func announceAdded(_ a: Annotation) {
        guard let step = currentStep else { return }
        let label = a.kind == .counter ? "Counter \(step.counterLabel(for: a.id) ?? "")" : a.kind.displayName
        announce("Added \(label)")
    }

    func updateAnnotation(_ id: UUID, _ body: (inout Annotation) -> Void) {
        updateStep { s in
            if let i = s.canvas.annotations.firstIndex(where: { $0.id == id }) { body(&s.canvas.annotations[i]) }
        }
    }

    func deleteSelection() {
        if let id = selectedAnnotationID {
            let wasCounter = selectedAnnotation?.kind == .counter
            updateStep { $0.canvas.annotations.removeAll { $0.id == id } }
            selectedAnnotationID = nil
            announce(wasCounter ? "Counter deleted. Counters renumbered" : "Annotation deleted")
        } else if selectedImageID != nil {
            removeSelectedImage()
        }
    }

    func nudge(dx: CGFloat, dy: CGFloat, resize: Bool = false) {
        guard let id = selectedAnnotationID else {
            if let img = selectedImageID {
                updateStep { s in
                    if let i = s.canvas.images.firstIndex(where: { $0.id == img }) {
                        s.canvas.images[i].frame = s.canvas.images[i].frame.offsetBy(dx: dx, dy: dy)
                    }
                }
            }
            return
        }
        updateAnnotation(id) { a in
            if resize {
                switch a.kind {
                case .counter: a.style.size = max(8, a.style.size + (dx + dy) / 2)
                case .text: a.style.fontSize = max(8, a.style.fontSize + (dx + dy) / 2)
                case .magnifier:
                    let size = max(20, a.rect.width + dx + dy)
                    a.start = a.rect.origin
                    a.end = CGPoint(x: a.start.x + size, y: a.start.y + size)
                default:
                    a.end.x += a.end.x >= a.start.x ? dx : -dx
                    a.end.y += a.end.y >= a.start.y ? dy : -dy
                }
            } else {
                a.offset(by: CGSize(width: dx, height: dy))
            }
        }
    }

    /// Selects the next or previous annotation in reading order. Returns false, leaving the
    /// selection as it is, when there are no more that way, so Tab can move on to the next control.
    func cycleSelection(backwards: Bool) -> Bool {
        guard let all = currentStep?.canvas.annotations, !all.isEmpty else { return false }
        let anns = CanvasGeometry.readingOrder(all)
        let i = anns.firstIndex { $0.id == selectedAnnotationID }
        let next: Int
        if let i { next = i + (backwards ? -1 : 1) } else { next = backwards ? anns.count - 1 : 0 }
        guard anns.indices.contains(next) else { return false }
        selectedAnnotationID = anns[next].id
        selectedImageID = nil
        if let step = currentStep {
            announce(AnnotationDescriber.describe(anns[next], step: step,
                                                   texts: OCRStore.shared.canvasTexts(step.canvas, images: doc.images)))
        }
        return true
    }

    /// Whether the selected annotation can be moved in front of or behind others.
    var canArrangeSelection: Bool {
        guard let id = selectedAnnotationID else { return false }
        return currentStep?.canvas.canArrange(id) ?? false
    }

    /// Moves the selected annotation in front of or behind the others. Counters keep their numbers.
    func moveSelectedAnnotation(_ move: LayerMove) {
        guard canArrangeSelection, let id = selectedAnnotationID, var canvas = currentStep?.canvas else { return }
        guard canvas.moveLayer(of: id, move) else {
            NSSound.beep()
            announce(move == .front || move == .forward ? "Already at the front" : "Already at the back")
            return
        }
        updateStep { $0.canvas = canvas }
        let order = canvas.arrangeable
        let place = "Layer \((order.firstIndex { $0.id == id } ?? 0) + 1) of \(order.count)"
        switch move {
        case .front: announce("Brought to front")
        case .forward: announce("Brought forward. \(place)")
        case .backward: announce("Sent backward. \(place)")
        case .back: announce("Sent to back")
        }
    }

    /// Moves a counter one place earlier or later in the numbering.
    func moveCounter(_ delta: Int) {
        guard let id = selectedAnnotationID, let step = currentStep else { return }
        let anns = step.canvas.annotations
        let counterPositions = anns.indices.filter { anns[$0].kind == .counter }
        guard let ci = counterPositions.firstIndex(where: { anns[$0].id == id }) else { return }
        let cj = ci + delta
        guard counterPositions.indices.contains(cj) else { NSSound.beep(); return }
        updateStep { s in
            let layers = s.canvas.arrangeable.map(\.id)   // Renumbering doesn't change what's in front.
            s.canvas.annotations.swapAt(counterPositions[ci], counterPositions[cj])
            s.canvas.setLayers(layers)
        }
        if let label = currentStep?.counterLabel(for: id) { announce("Now counter \(label)") }
    }

    /// Adds numbered list items to the step text so each counter has a matching instruction.
    func addListItemsForCounters() {
        guard let step = currentStep else { return }
        let counters = step.canvas.annotations.filter { $0.kind == .counter }.count
        let existing = step.orderedListItems.count
        guard counters > existing else { announce("Every counter already has a list item"); return }
        var text = step.text
        if !text.isEmpty, !text.hasSuffix("\n") { text += "\n" }
        if existing == 0, !text.isEmpty { text += "\n" }
        for n in (existing + 1)...counters { text += "\(n). \n" }
        updateStep { $0.text = text }
        announce("Added \(counters - existing) list items")
    }

    /// Places an annotation of the current tool's kind against recognized text.
    func place(_ kind: AnnotationKind, at r: CGRect) {
        guard let step = currentStep else { return }
        var a = Annotation(kind: kind, start: .zero, end: .zero, style: PresetStore.shared.style(for: kind))
        let size = step.canvas.size
        switch kind {
        case .rectangle, .ellipse, .highlight, .blur, .spotlight:
            let box = r.insetBy(dx: kind == .highlight ? -2 : -6, dy: kind == .highlight ? -1 : -5)
            a.start = box.origin; a.end = CGPoint(x: box.maxX, y: box.maxY)
        case .magnifier:
            // Centered on the text, big enough to show it enlarged, without hanging over the edge.
            let edge = 2 * min(r.midX, r.midY, size.width - r.midX, size.height - r.midY)
            let wide = max(80, min(240, r.width * a.style.magnification + 20, edge - a.style.lineWidth))
            a.start = CGPoint(x: r.midX - wide / 2, y: r.midY - wide / 2)
            a.end = CGPoint(x: r.midX + wide / 2, y: r.midY + wide / 2)
        case .counter:
            let rad = a.style.size
            let left = r.minX - rad - 6
            a.start = CGPoint(x: left > rad ? left : min(size.width - rad, r.maxX + rad + 6), y: r.midY)
        case .arrow:
            a.end = CGPoint(x: r.minX - 4, y: r.midY)
            a.start = CGPoint(x: max(4, a.end.x - 90), y: min(size.height - 4, a.end.y + 70))
            if a.end.x < 40 {
                a.end = CGPoint(x: r.midX, y: r.maxY + 4)
                a.start = CGPoint(x: a.end.x + 60, y: min(size.height - 4, a.end.y + 80))
            }
        case .text:
            a.text = "Text"
            a.start = CGPoint(x: r.minX, y: min(size.height - 40, r.maxY + 10))
        }
        addAnnotation(a)
    }

    func applyStyleToAll(_ style: AnnotationStyle, kind: AnnotationKind, wholeDocument: Bool) {
        let indices = wholeDocument ? Array(doc.guide.steps.indices) : (stepIndex.map { [$0] } ?? [])
        for i in indices {
            for j in doc.guide.steps[i].canvas.annotations.indices where doc.guide.steps[i].canvas.annotations[j].kind == kind {
                document.wrappedValue.guide.steps[i].canvas.annotations[j].style = style
            }
        }
        announce("Style applied")
    }

    // MARK: Alt text

    /// Drafts alt text for the current step from the text found in its screenshot.
    func draftAltText() {
        guard let id = currentStep?.id else { return }
        Task {
            await draftAltText(stepID: id, onlyIfEmpty: false)
            announce("Alt text drafted. Review and edit it.")
        }
    }

    /// Drafts alt text for every step with an image and no alt text.
    func draftMissingAltText() {
        let ids = doc.guide.steps.filter { !$0.canvas.images.isEmpty && $0.altText.isBlank }.map(\.id)
        guard !ids.isEmpty else { return }
        Task {
            for id in ids { await draftAltText(stepID: id, onlyIfEmpty: true) }
            announce("Drafted alt text for \(ids.count) step\(ids.count == 1 ? "" : "s"). Review and edit it.")
        }
    }

    /// Called when a step gets a new image: fills in alt text once text recognition finishes,
    /// if the step has none and the setting is on.
    func autoDraftAltText(stepID: UUID) {
        guard UserDefaults.standard.object(forKey: "autoAltText") as? Bool ?? true else { return }
        Task { await draftAltText(stepID: stepID, onlyIfEmpty: true) }
    }

    private func draftAltText(stepID: UUID, onlyIfEmpty: Bool) async {
        guard let step = doc.guide.steps.first(where: { $0.id == stepID }) else { return }
        var texts: [RecognizedText] = []
        for img in step.canvas.images {
            texts += await OCRStore.shared.recognizedTexts(for: img.imageID, data: doc.images[img.imageID])
        }
        // The step may have been edited or deleted while text recognition ran.
        guard let i = doc.guide.steps.firstIndex(where: { $0.id == stepID }) else { return }
        let current = doc.guide.steps[i]
        if onlyIfEmpty && !current.altText.isBlank { return }
        let draft = Self.altTextDraft(title: current.title, labels: Self.reliableLabels(texts),
                                      counters: current.canvas.annotations.filter { $0.kind == .counter }.count)
        document.wrappedValue.guide.steps[i].altText = draft
    }

    static func altTextDraft(title: String, labels: [String], counters: Int) -> String {
        var s = title.isBlank ? "Screenshot." : "Screenshot of “\(title.trimmingCharacters(in: .whitespacesAndNewlines))”."
        if !labels.isEmpty { s += " Visible text includes " + labels.map { "“\($0)”" }.joined(separator: ", ") + "." }
        if counters > 0 { s += " \(counters) numbered marker\(counters == 1 ? "" : "s")." }
        return s
    }

    /// Text from a screenshot that is worth quoting: read with good confidence and made of real
    /// words, largest (titles, headings) first. Small or blurry text often comes back as
    /// gibberish, which is worse than leaving it out.
    static func reliableLabels(_ texts: [RecognizedText], limit: Int = 6) -> [String] {
        let checker = NSSpellChecker.shared
        var seen = Set<String>()
        var result: [String] = []
        for t in texts.sorted(by: { $0.rect.height > $1.rect.height }) where t.confidence >= 0.5 {
            let s = t.string.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
            guard (3...40).contains(s.count) else { continue }
            let words = s.split(whereSeparator: { !$0.isLetter }).map(String.init).filter { $0.count >= 2 }
            guard !words.isEmpty else { continue }
            let real = words.filter { checker.checkSpelling(of: $0, startingAt: 0).location == NSNotFound }.count
            guard Double(real) / Double(words.count) >= 0.75, seen.insert(s.lowercased()).inserted else { continue }
            result.append(s)
            if result.count == limit { break }
        }
        return result
    }

    // MARK: Step image output

    func copyStepImage() {
        commitPendingTextEdit()
        guard let step = currentStep, let png = CanvasRenderer(step: step, images: doc.images).pngData() else { NSSound.beep(); return }
        Self.clipboard.clearContents()
        Self.clipboard.setData(png, forType: .png)
        announce("Step image copied")
    }

    func saveStepImage() {
        guard let step = currentStep, let png = CanvasRenderer(step: step, images: doc.images).pngData() else { NSSound.beep(); return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = (step.title.isEmpty ? "Step" : step.title) + ".png"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try png.write(to: url)
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } catch { NSAlert(error: error).runModal() }
    }

    // MARK: Misc

    func announce(_ s: String) {
        AccessibilityNotification.Announcement(s).post()
    }
}

// MARK: - Focused value so menu commands reach the front window

struct EditorKey: FocusedValueKey { typealias Value = EditorState }
extension FocusedValues {
    var editor: EditorState? {
        get { self[EditorKey.self] }
        set { self[EditorKey.self] = newValue }
    }
}

extension String {
    var isBlank: Bool { trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
}
