import AppKit
import SwiftUI

/// Development check: lists what VoiceOver is given in a document window, in order, for each
/// stage of making a guide. It uses a sample guide and stays behind your other windows.
///   StepGuide -ApplePersistenceIgnoreState YES --accessibility-order <image.png>
@MainActor
enum AccessibilityCheck {
    /// Counts as the active window while staying behind the others, so keyboard focus works.
    private final class SampleWindow: NSWindow {
        override var isKeyWindow: Bool { true }
        override var isMainWindow: Bool { true }
    }

    static func run(image: URL) async {
        NSApp.setActivationPolicy(.accessory)
        for w in NSApp.windows where w.isVisible { w.close() }
        guard let png = try? Data(contentsOf: image) else { print("Can't read \(image.path)"); return }

        let (window, editor) = await sampleWindow()
        dump(window, "New guide, no steps")
        let empty = captureMenu(window)

        editor.document.wrappedValue.guide.subject = "Sample guide"
        editor.addStep(title: "Text only")
        await pause(1)
        dump(window, "Step without an image")

        editor.receive(CapturedImage(data: png, title: "With a picture"), intent: .newStep)
        editor.place(.counter, at: CGRect(x: 200, y: 200, width: 60, height: 16))
        editor.place(.rectangle, at: CGRect(x: 60, y: 60, width: 60, height: 16))
        // One row: the right-hand one is a little higher, but the left-hand one should come first.
        editor.place(.ellipse, at: CGRect(x: 300, y: 300, width: 60, height: 16))
        editor.place(.highlight, at: CGRect(x: 60, y: 308, width: 60, height: 16))
        editor.receive(CapturedImage(data: png, title: nil), intent: .addImage)
        editor.arrangeImages(.sideBySide)
        editor.clearCanvasSelection()
        editor.tool = .select
        await pause(2)
        dump(window, "Step with a picture")
        let filled = captureMenu(window)
        // macOS greys out the items inside a submenu, not its title.
        let forStep = filled.keys.filter { $0.hasPrefix("Add Image to This Step ") || $0.hasPrefix("Replace This Step's Image ") }
        print(forStep.count == 12 && forStep.allSatisfy { empty[$0] == false && filled[$0] == true } && !filled.values.contains(false)
              ? "ok:" : "FAILED:", "Adding and replacing an image can be chosen once there's a step")

        await tabCheck(window, editor, "text above the picture")

        editor.swapMediaPosition()
        editor.documentDidChange()   // The sample binding doesn't report its own changes.
        await pause(1)
        await tabCheck(window, editor, "text below the picture")
        let annotations = editor.currentStep?.canvas.annotations ?? []
        editor.updateStep { $0.canvas.annotations = [] }
        editor.documentDidChange()
        await pause(0.5)
        await tabCheck(window, editor, "no annotations")
        editor.updateStep { $0.canvas.annotations = annotations }
        editor.documentDidChange()
        await pause(0.5)
        dump(window, "Step with the text on the other side")

        editor.selectedAnnotationID = editor.currentStep?.canvas.annotations.first?.id
        await pause(1)
        dump(window, "Annotation selected")

        editor.clearCanvasSelection()
        editor.showPlaceAtText = true
        await pause(1.5)
        if let sheet = window.attachedSheet { dump(sheet, "Add Annotation at Text") } else { print("\n=== No Add at Text sheet") }
        editor.showPlaceAtText = false
        await pause(0.7)

        // The first step has no picture and says "text above"; the pictured one says "text below".
        func layouts() -> String { editor.doc.guide.steps.map(\.mediaPosition.rawValue).joined(separator: ", ") }
        print("\nLayouts: \(layouts()); shown as \(editor.doc.guide.layoutForAllSteps?.displayName ?? "Mixed")")
        for p in [MediaPosition.textAbove, .textBelow] {
            editor.setLayoutForAllSteps(p)
            print("Set all to \(p.rawValue): \(layouts()); shown as \(editor.doc.guide.layoutForAllSteps?.displayName ?? "Mixed")")
        }

        let step = editor.selectedStepID
        editor.tool = .rectangle
        editor.select(step: EditorState.overviewID)
        await pause(1)
        dump(window, "Overview")
        editor.select(step: step)
        editor.tool = .rectangle
        editor.select(step: editor.doc.guide.steps.first?.id)
        print("\nTool after moving to another step: \(editor.tool.label)")
        await pause(0.7)
        dump(window, "Back on a step")

        // Everything in the header and footer settings, as the PDF preview's popover shows them.
        var hf = HeaderFooter()
        hf.custom = .footerLeft; hf.icon = .headerRight
        let savedSettings = UserDefaults.standard.data(forKey: HeaderFooter.key)
        UserDefaults.standard.set(hf.encoded, forKey: HeaderFooter.key)
        let form = NSWindow(contentViewController: NSHostingController(
            rootView: Form { HeaderFooterControls() }.formStyle(.grouped).frame(width: 400, height: 460)))
        form.orderBack(nil)
        await pause(0.7)
        dump(form, "Header and footer settings")
        form.close()
        await pause(0.3)
        UserDefaults.standard.set(savedSettings, forKey: HeaderFooter.key)

        for format in [ExportFormat.html, .pdf] {
            ExportPreview.show(format, editor: editor)
            await pause(2)
            guard let w = NSApp.windows.first(where: { $0.isVisible && $0.title.contains("Preview") }) else { print("FAILED: no preview"); continue }
            dump(w, "Export preview, \(format)")
            // The checkbox belongs to the guide, so it has to change there too.
            let before = editor.doc.guide.showsContents
            let pressed = press("Table of contents", in: w)
            await pause(0.7)
            print(pressed && editor.doc.guide.showsContents != before ? "ok:" : "FAILED:", "Table of contents changes the guide")
            if format == .pdf {
                let marked = press("Mark as draft", in: w)
                await pause(0.7)
                print(marked && editor.doc.guide.isDraft ? "ok:" : "FAILED:", "Mark as draft changes the guide")
            }
            w.close()
            await pause(0.3)
        }
        window.close()
    }

    /// Goes through the welcome window and the tour by pressing their buttons, as VoiceOver would.
    static func tour() async {
        var ok = true
        func check(_ what: String, _ pass: Bool) { print(pass ? "ok:" : "FAILED:", what); if !pass { ok = false } }
        func visible(_ part: String) -> NSWindow? {
            NSApp.windows.first { $0.isVisible && ($0.className.contains(part) || $0.title.contains(part) || $0.identifier?.rawValue.contains(part) == true) }
        }
        await pause(1.5)
        guard let welcome = visible(WelcomeView.windowID) else { print("FAILED: no welcome window"); return }
        check("no file window", visible("OpenPanel") == nil)
        dump(welcome, "Welcome")
        check("pressed Take the Tour", press("Take the Tour", in: welcome))
        await pause(2.5)
        check("the welcome window closed", visible(WelcomeView.windowID) == nil)
        guard let editor = CaptureRouter.shared.activeEditor, let window = editor.window else { print("FAILED: no guide window"); return }
        check("the practice guide has its picture", editor.currentStep?.canvas.images.isEmpty == false)
        for stop in Tour.allCases {
            check("at \(stop.title)", editor.tour == stop)
            guard let bubble = visible("Popover") else { check("bubble for \(stop.title)", false); return }
            let anchor = window.convertPoint(fromScreen: NSPoint(x: bubble.frame.midX, y: bubble.frame.midY))
            print("bubble center \(Int(anchor.x)), \(Int(window.frame.height - anchor.y)) of \(Int(window.frame.width)) x \(Int(window.frame.height))")
            dump(bubble, stop.title)
            if stop == .steps {   // Going somewhere without tools or the inspector must not strand the tour.
                editor.select(step: EditorState.overviewID)
                editor.showInspector = false
                await pause(0.5)
            }
            check("pressed the button", press(stop.next == nil ? "Done" : "Next", in: bubble))
            await pause(1.2)
        }
        check("the tour ended", editor.tour == nil && visible("Popover") == nil)

        // File ▸ New Practice Guide: another fresh copy, without the tour.
        editor.document.wrappedValue.guide.subject = "Changed"
        let file = NSApp.mainMenu?.items.compactMap(\.submenu).first { $0.items.contains { $0.title == "New Practice Guide" } }
        print("File menu:", file?.items.map { $0.isSeparatorItem ? "-" : $0.title } ?? [])
        if let file, let i = file.items.firstIndex(where: { $0.title == "New Practice Guide" }) { file.performActionForItem(at: i) }
        await pause(2.5)
        let fresh = CaptureRouter.shared.activeEditor
        check("a new practice guide opened", fresh !== editor && fresh?.doc.guide.subject == "Practice Guide" && fresh?.doc.guide.steps.count == 3)
        check("without the tour", fresh?.tour == nil && visible("Popover") == nil)
        print(ok ? "OK" : "FAILED")
    }

    /// Presses the button with this label. Returns false if there isn't one.
    private static func press(_ label: String, in element: Any, depth: Int = 0) -> Bool {
        guard depth < 40, let o = element as? NSObject else { return false }
        func get(_ name: String) -> Any? {
            let s = NSSelectorFromString(name)
            return o.responds(to: s) ? o.perform(s)?.takeUnretainedValue() : nil
        }
        let press = NSSelectorFromString("accessibilityPerformPress")
        if ["AXButton", "AXCheckBox"].contains(get("accessibilityRole") as? String), o.responds(to: press),
           [get("accessibilityLabel"), get("accessibilityTitle")].contains(where: { $0 as? String == label }) {
            _ = o.perform(press)
            return true
        }
        return (get("accessibilityChildren") as? [Any] ?? []).contains { Self.press(label, in: $0, depth: depth + 1) }
    }

    /// Which items in the Capture menu can be chosen. (The Export menu is empty until it's opened.)
    private static func captureMenu(_ window: NSWindow) -> [String: Bool] { captureItems(window).mapValues(\.isEnabled) }

    private static func captureItems(_ window: NSWindow) -> [String: NSMenuItem] {
        var items: [String: NSMenuItem] = [:]
        func read(_ menu: NSMenu, _ parent: String = "") {
            menu.delegate?.menuNeedsUpdate?(menu)
            menu.delegate?.menuWillOpen?(menu)
            menu.update()
            for item in menu.items where !item.isSeparatorItem {
                items[parent + item.title] = item
                if let sub = item.submenu { read(sub, item.title + " ") }
            }
        }
        func search(_ view: NSView) {
            if let segments = view as? NSSegmentedControl {
                for i in 0..<segments.segmentCount { if let menu = segments.menu(forSegment: i) { read(menu) } }
            }
            view.subviews.forEach(search)
        }
        for item in window.toolbar?.items ?? [] { if let v = item.view { search(v) } }
        return items
    }

    private static func pause(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }

    /// Presses Tab, then Shift-Tab, starting on the canvas, and prints where each press goes.
    private static func sampleWindow() async -> (NSWindow, EditorState) {
        final class Box { var doc = GuideDocument() }
        let box = Box()
        let editor = EditorState()
        let host = NSHostingController(rootView: DocumentView(
            document: Binding(get: { box.doc }, set: { box.doc = $0 }), fileURL: nil, editor: editor))
        host.sceneBridgingOptions = .all
        let window = SampleWindow(contentViewController: host)
        window.toolbarStyle = .unified
        window.setContentSize(NSSize(width: 1240, height: 800))
        window.orderBack(nil)
        await pause(1.5)
        return (window, editor)
    }

    /// Checks that every toolbar button stays in the toolbar however narrow the window gets, and
    /// pictures the toolbar at some widths. It needs a real document window: the toolbar of one made
    /// by hand (`sampleWindow`) runs over the sidebar, so it has more room.
    static func toolbar(output: URL) async {
        NSApp.setActivationPolicy(.accessory)
        try? FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        await pause(1)
        let file = NSApp.mainMenu?.items.compactMap(\.submenu).first { $0.items.contains { $0.title == "New Practice Guide" } }
        if let file, let i = file.items.firstIndex(where: { $0.title == "New Practice Guide" }) { file.performActionForItem(at: i) }
        await pause(2)
        guard let editor = CaptureRouter.shared.activeEditor, let window = editor.window else { print("FAILED: no guide window"); return }
        var ok = true
        func check(_ what: String) {
            let missing = ToolbarFit.missing(window).map(\.label)
            // Buttons can all be there and still be drawn over each other, or squeezed.
            let frames = (window.toolbar?.visibleItems ?? []).compactMap { item in
                item.view.map { (item.label, $0.convert($0.bounds, to: nil), $0.fittingSize.width) }
            }.sorted { $0.1.minX < $1.1.minX }
            var crowded = zip(frames, frames.dropFirst()).filter { $0.1.maxX > $1.1.minX + 1 }.map { "\($0.0) over \($1.0)" }
            crowded += frames.filter { $0.1.width < $0.2 - 1 }.map { "\($0.0) squeezed" }
            // The title isn't one of the buttons, but needs its own room.
            if window.titleVisibility == .visible, let camera = frames.first(where: { $0.0 == "Capture" }),
               let tool = frames.first(where: { $0.0 == "Tool" }), tool.1.minX - camera.1.maxX < 80 { crowded.append("Tool over the title") }
            let where_ = frames.map { "\($0.0) \(Int($0.1.minX))-\(Int($0.1.maxX))/\(Int($0.2))" }
            let tools = ToolPicker.shown(editor.toolsShown, using: editor.tool)
            let title = (window.titleVisibility == .hidden) == (editor.toolbarSpace < ToolbarFit.titleNeeds)
            let good = missing.isEmpty && crowded.isEmpty && title && tools.count == min(editor.toolsShown, ToolbarFit.toolsShown(in: editor.toolbarSpace)) && (window.toolbar?.items.count ?? 0) > 5 && tools.contains(editor.tool)
            if !good { ok = false }
            print(good ? "ok:" : "FAILED:", "\(what): window \(Int(window.frame.width)), room \(Int(editor.toolbarSpace)), \(tools.count) tools\(window.titleVisibility == .hidden ? ", no title" : "")", missing, crowded, good ? "" : "\(where_)")
        }
        func picture(_ name: String) {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            p.arguments = ["-x", "-o", "-l\(window.windowNumber)", output.appendingPathComponent(name + ".png").path]
            try? p.run(); p.waitUntilExit()
        }
        func resize(_ width: CGFloat) { window.setFrame(NSRect(x: 60, y: 100, width: width, height: 600), display: true) }
        editor.select(step: EditorState.overviewID)
        await pause(0.5)
        editor.select(step: editor.doc.guide.steps[0].id)
        for sidebar in [true, false] {
            editor.sidebar = sidebar ? .all : .detailOnly
            await pause(0.8)
            var narrowest: CGFloat { max(window.minSize.width, window.contentMinSize.width) }
            print("--- sidebar \(sidebar ? "shown" : "hidden"), narrowest \(Int(narrowest))")
            for tool in [Tool.select, .crop] {
                editor.tool = tool
                // As when dragging the window's edge, checking along the way.
                var width: CGFloat = 1300, step = 0
                while width >= narrowest {
                    resize(width); width -= 10; step += 1
                    await pause(0.017)
                    if step % 7 == 0 { await pause(0.12); check("dragging, \(tool.label)") }
                }
                resize(narrowest); await pause(0.3); check("narrowest, \(tool.label)")
                while width < 1300 {
                    resize(width); width += 10; step += 1
                    await pause(0.017)
                    if step % 7 == 0 { await pause(0.05); check("dragging wider, \(tool.label)") }
                }
                resize(narrowest); await pause(0.3)
                if tool == .crop { picture(sidebar ? "narrowest-sidebar" : "narrowest") }
            }
            // All at once, as when tiling windows.
            for jump: CGFloat in [1300, 700, 990, 1200, narrowest, 850] {
                resize(jump); await pause(1); check("jumping")
                if jump == 990 { picture(sidebar ? "990-sidebar" : "990") }
            }
        }
        for width: CGFloat in [1100, 900, 700] {
            editor.sidebar = .detailOnly
            resize(width); await pause(1)
            editor.sidebar = .all
            await pause(1.3); check("showing the sidebar")
        }
        resize(800)
        editor.select(step: EditorState.overviewID); await pause(0.6)
        editor.select(step: editor.doc.guide.steps[0].id); await pause(1); check("from the Overview to a step")
        editor.showInspector.toggle(); await pause(1); check("inspector hidden")
        editor.showInspector.toggle(); await pause(1); check("inspector shown")
        let counts = stride(from: ToolbarFit.narrowest, through: 1400, by: 5).map { ToolbarFit.toolsShown(in: $0) }
        let grows = zip(counts, counts.dropFirst()).allSatisfy { $0 <= $1 }
        if !grows { ok = false }
        print(grows ? "ok:" : "FAILED:", "a wider window never shows fewer tools")
        editor.sidebar = .all
        resize(1150); await pause(1); check("title and every tool"); picture("1150-sidebar")
        print(ok ? "OK" : "FAILED")
        window.close()
    }

    /// Where the canvas is on screen.
    private static func canvas(_ e: Any, _ depth: Int = 0) -> NSRect? {
        guard depth < 40, let o = e as? NSObject else { return nil }
        func get(_ n: String) -> Any? { let s = NSSelectorFromString(n); return o.responds(to: s) ? o.perform(s)?.takeUnretainedValue() : nil }
        if get("accessibilityRole") as? String == "AXGroup", get("accessibilityLabel") as? String == "Canvas" {
            return (o.value(forKey: "accessibilityFrame") as? NSValue)?.rectValue
        }
        let ordered = get("accessibilityChildrenInNavigationOrder") as? [Any]
        for c in (ordered?.isEmpty == false ? ordered : get("accessibilityChildren") as? [Any]) ?? [] {
            if let r = canvas(c, depth + 1) { return r }
        }
        return nil
    }

    private static func actActive(_ window: NSWindow) {
        // The first click in an inactive window only activates it. Act as if it's active, rather than
        // taking the keyboard from whoever is using the Mac.
        let yes: @convention(block) (AnyObject) -> Bool = { _ in true }
        for (c, name) in [(type(of: window) as AnyClass, "isKeyWindow"), (type(of: window), "isMainWindow"), (type(of: NSApp!), "isActive")] {
            class_replaceMethod(c, NSSelectorFromString(name), imp_implementationWithBlock(yes), "B@:")
        }
    }

    /// StepGuide --add-image-test: pictures added to a step stay in it, whatever happens next, in a real
    /// document window that's saved along the way.
    static func addImage() async {
        setvbuf(stdout, nil, _IOLBF, 0)   // So a crash doesn't lose what came before it.
        NSApp.setActivationPolicy(.accessory)
        await pause(1)
        let file = NSApp.mainMenu?.items.compactMap(\.submenu).first { $0.items.contains { $0.title == "New Practice Guide" } }
        if let file, let i = file.items.firstIndex(where: { $0.title == "New Practice Guide" }) { file.performActionForItem(at: i) }
        await pause(2)
        guard let editor = CaptureRouter.shared.activeEditor, let window = editor.window else { print("FAILED: no guide window"); return }
        window.setFrame(NSRect(x: 60, y: 60, width: 1250, height: 800), display: true)
        var ok = true
        func check(_ what: String, _ pass: Bool) { print(pass ? "ok:" : "FAILED:", what); if !pass { ok = false } }
        func shot(_ gray: CGFloat, _ w: Int = 600, _ h: Int = 300) -> CapturedImage {
            let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.setFillColor(CGColor(red: gray, green: 0.5, blue: 1 - gray, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
            return CapturedImage(data: ImageStore.pngData(ctx.makeImage()!, dpi: 72)!, title: "New release")
        }
        func images(_ id: UUID) -> Int { editor.doc.guide.steps.first { $0.id == id }?.canvas.images.count ?? -1 }
        /// As a capture does: the windows leave the screen and come back.
        func capture(_ s: CapturedImage, _ intent: CaptureIntent) async {
            let windows = NSApp.windows.filter(\.isVisible)
            windows.forEach { $0.orderOut(nil) }
            await pause(0.35)
            windows.forEach { $0.orderFront(nil) }
            editor.receive(s, intent: intent)
            await pause(0.3)
        }
        UserDefaults.standard.register(defaults: ["activateAfterCapture": false])
        func save() async {
            guard let doc = NSDocumentController.shared.documents.first(where: { $0.windowControllers.contains { $0.window === window } }) else { check("found the document", false); return }
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("add-image-test.stepguide")
            let type = doc.fileType ?? "com.podfeet.stepguide.guide"
            let error: Error? = await withCheckedContinuation { c in doc.save(to: url, ofType: type, for: .saveAsOperation) { c.resume(returning: $0) } }
            check("saved", error == nil)
            await pause(0.5)
        }

        // Capture, Add Image, several more captures, and back.
        await capture(shot(0.1), .newStep)
        let first = editor.selectedStepID!
        await capture(shot(0.2), .addImage)
        check("Add Image puts the picture in the step", images(first) == 2)
        for i in 3...6 {
            if i == 4 { await save() }
            check("the window still has its editor", CaptureRouter.shared.activeEditor === editor)
            await capture(shot(CGFloat(i) / 10), .newStep)
        }
        editor.select(step: first); await pause(0.5)
        check("both pictures are there after four more captures and a save", images(first) == 2)

        // The mouse is down on the canvas when a picture arrives.
        actActive(window)
        func send(_ type: NSEvent.EventType, _ p: NSPoint) async {
            if let e = NSEvent.mouseEvent(with: type, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                          windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { NSApp.sendEvent(e) }
            await pause(0.08)
        }
        guard let screen = canvas(window) else { print("FAILED: no canvas"); return }
        let r = window.convertFromScreen(screen), p = NSPoint(x: r.midX, y: r.maxY - 40), q = NSPoint(x: p.x + 30, y: p.y - 10)
        await send(.leftMouseDown, p); await send(.leftMouseUp, p); await pause(0.3)   // A first click, to select the picture.
        let before = editor.currentStep!.canvas
        await send(.leftMouseDown, p); await send(.leftMouseDragged, q); await send(.leftMouseUp, q); await pause(0.3)
        check("dragging a picture moves it", editor.currentStep!.canvas != before)
        editor.updateStep { $0.canvas = before }; await pause(0.3)
        await send(.leftMouseDown, p); await send(.leftMouseDragged, q)
        editor.receive(shot(0.7), intent: .addImage); await pause(0.3)
        await send(.leftMouseUp, q); await pause(0.3)
        check("a picture added during a drag stays", images(first) == 3)

        editor.select(step: first); await pause(0.4)
        await send(.leftMouseDown, p); await send(.leftMouseDragged, q)
        let arriving = shot(0.8, 500, 200)
        editor.receive(arriving, intent: .newStep); await pause(0.3)
        let newest = editor.selectedStepID!
        await send(.leftMouseDragged, p); await send(.leftMouseUp, p); await pause(0.3)
        check("a new step that arrives during a drag keeps its own picture", images(newest) == 1 && editor.currentStep?.canvas.size == CGSize(width: 500, height: 200))
        check("and the step being dragged in keeps its pictures", images(first) == 3)

        // Another step is chosen during a drag.
        let last = editor.doc.guide.steps.last!
        editor.select(step: first); await pause(0.3)
        await send(.leftMouseDown, p); await send(.leftMouseDragged, q)
        editor.select(step: last.id); await pause(0.3)
        await send(.leftMouseDragged, p); await send(.leftMouseUp, q); await pause(0.3)
        check("choosing another step during a drag leaves its picture alone", editor.currentStep?.canvas == last.canvas)
        check("and the first step's", images(first) == 3)

        // The whole way through a capture, with made-up screenshots and a clipboard of its own.
        let clipboard = NSPasteboard(name: NSPasteboard.Name("StepGuide test"))
        clipboard.clearContents()
        EditorState.clipboard = clipboard
        let made = shot(0.9)
        CaptureService.take = { _, _ in try? await Task.sleep(for: .milliseconds(300)); return made }
        editor.select(step: first); await pause(0.3)
        editor.capture(.interactive, intent: .addImage)
        await pause(0.1); editor.select(step: EditorState.overviewID); await pause(0.7)
        check("Add Image goes to the step it was started from", images(first) == 4 && editor.selectedStepID == first)
        check("Add Image leaves the clipboard alone", clipboard.data(forType: .png) == nil)
        var count = editor.doc.guide.steps.count
        CaptureRouter.shared.hotKeyPressed(); await pause(0.8)
        check("the shortcut adds a step", editor.doc.guide.steps.count == count + 1 && images(first) == 4)
        check("and copies the screenshot", clipboard.data(forType: .png) == made.data)

        // What the window really shows when a picture is brought in front of an arrow.
        func red(_ x: CGFloat, _ y: CGFloat) async -> Bool {
            await pause(0.5)
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("add-image-test.png")
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            p.arguments = ["-x", "-o", "-l\(window.windowNumber)", file.path]
            try? p.run(); p.waitUntilExit()
            defer { try? FileManager.default.removeItem(at: file) }
            guard let data = try? Data(contentsOf: file), let rep = NSBitmapImageRep(data: data), let screen = canvas(window) else { check("took a picture of the window", false); return false }
            let c = window.convertFromScreen(screen), zoom = c.width / editor.currentStep!.canvas.size.width
            let k = CGFloat(rep.pixelsWide) / window.frame.width
            let at = NSPoint(x: c.minX + x * zoom, y: window.frame.height - c.maxY + y * zoom)
            guard let color = rep.colorAt(x: Int(at.x * k), y: Int(at.y * k))?.usingColorSpace(.sRGB) else { return false }
            return color.redComponent > 0.7 && color.greenComponent < 0.4 && color.blueComponent < 0.4
        }
        editor.receive(shot(0.1, 600, 400), intent: .newStep)
        editor.receive(shot(0.1, 200, 100), intent: .addImage)
        editor.updateStep { s in
            s.canvas.images[1].frame.origin = CGPoint(x: 200, y: 150)
            s.canvas.annotations = [Annotation(kind: .arrow, start: CGPoint(x: 40, y: 200), end: CGPoint(x: 560, y: 200), style: .builtInDefault(for: .arrow))]
            s.canvas.fitContent()
        }
        let overBoth = await red(300, 200), beside = await red(100, 200)
        check("the window shows the arrow over both pictures", overBoth && beside)
        editor.selectedAnnotationID = nil
        editor.selectedImageID = editor.currentStep!.canvas.images[1].id
        editor.moveSelectedImage(toFront: true)
        let hidden = await !red(300, 200), stillBeside = await red(100, 200)
        check("after Bring to Front, the window shows the picture over the arrow", hidden && stillBeside)
        editor.deleteStep(); await pause(0.3)

        // The menu beside the camera.
        var asked: (mode: CaptureMode, delay: Int)?
        CaptureService.take = { mode, delay in asked = (mode, delay); return made }
        func choose(_ title: String) async {
            guard let item = captureItems(window)[title], let menu = item.menu else { check("the camera's menu has \(title)", false); return }
            asked = nil
            menu.performActionForItem(at: menu.index(of: item))
            await pause(0.6)
        }
        func keepFour() { editor.updateStep { $0.canvas.images = Array($0.canvas.images.prefix(4)) } }
        editor.select(step: first); await pause(0.3)
        count = editor.doc.guide.steps.count
        await choose("Add Image to This Step Capture Area or Window")
        check("the camera's menu adds an image to the step", images(first) == 5 && asked?.mode == .interactive && asked?.delay == 0)
        keepFour(); await pause(0.3)
        for seconds in [2, 4, 6, 8] {
            await choose("Add Image to This Step Capture Full Screen After \(seconds) Seconds")
            check("and after \(seconds) seconds", images(first) == 5 && asked?.mode == .fullScreen && asked?.delay == seconds)
            keepFour(); await pause(0.3)
        }
        clipboard.clearContents(); clipboard.setData(made.data, forType: .png)
        await choose("Add Image to This Step From Clipboard")
        check("and from the clipboard", images(first) == 5 && asked == nil)
        keepFour(); await pause(0.3)
        let pictures = editor.currentStep!.canvas.images.map(\.imageID)
        await choose("Replace This Step's Image Capture Area or Window")
        check("it replaces the step's image", images(first) == 4 && asked?.mode == .interactive && editor.currentStep!.canvas.images.map(\.imageID) != pictures)
        await choose("Replace This Step's Image Capture Full Screen After 4 Seconds")
        check("and after 4 seconds", images(first) == 4 && asked?.mode == .fullScreen && asked?.delay == 4)
        check("none of these adds a step", editor.doc.guide.steps.count == count)

        // One Undo takes back one capture.
        editor.select(step: first)
        await pause(0.3)
        editor.receive(shot(0.3), intent: .addImage); await pause(0.2)
        count = editor.doc.guide.steps.count
        editor.receive(shot(0.4), intent: .newStep); await pause(0.2)
        editor.receive(shot(0.5), intent: .newStep); await pause(0.2)
        let undo = window.undoManager
        var states = [[2, 5]]   // Steps added since, and pictures in the first step.
        var undone = 0
        while states.count < 4, undone < 8 {   // Three captures, and any alt text drafted for them since.
            undone += 1
            undo?.undo(); await pause(0.25)
            let now = [editor.doc.guide.steps.count - count, images(first)]
            if now != states.last { states.append(now) }
        }
        check("each Undo takes back one capture", states == [[2, 5], [1, 5], [0, 5], [0, 4]])
        for _ in 0..<undone { undo?.redo(); await pause(0.1) }
        check("Redo brings them back", editor.doc.guide.steps.count == count + 2 && images(first) == 5)
        try? FileManager.default.removeItem(at: FileManager.default.temporaryDirectory.appendingPathComponent("add-image-test.stepguide"))

        print(ok ? "OK" : "FAILED")
    }

    /// StepGuide --delete-step-test: Undo brings back deleted steps, however they were deleted and whatever
    /// has the keyboard, in a real document window.
    static func deleteStep() async {
        setvbuf(stdout, nil, _IOLBF, 0)
        NSApp.setActivationPolicy(.accessory)
        await pause(1)
        let file = NSApp.mainMenu?.items.compactMap(\.submenu).first { $0.items.contains { $0.title == "New Practice Guide" } }
        if let file, let i = file.items.firstIndex(where: { $0.title == "New Practice Guide" }) { file.performActionForItem(at: i) }
        await pause(2)
        guard let editor = CaptureRouter.shared.activeEditor, let window = editor.window else { print("FAILED: no guide window"); return }
        window.setFrame(NSRect(x: 60, y: 60, width: 1250, height: 800), display: true)
        actActive(window)
        var ok = true
        func check(_ what: String, _ pass: Bool) { print(pass ? "ok:" : "FAILED:", what); if !pass { ok = false } }
        func editable(_ v: NSView?) -> [NSView] {
            guard let v else { return [] }
            return (((v as? NSTextField)?.isEditable ?? false) || v is MarkdownTextView ? [v] : []) + v.subviews.flatMap(editable)
        }
        /// As if something was clicked: what's done next is another Undo.
        func event() async {
            if let e = NSEvent.otherEvent(with: .applicationDefined, location: .zero, modifierFlags: [], timestamp: 0,
                                          windowNumber: 0, context: nil, subtype: 0, data1: 0, data2: 0) { NSApp.postEvent(e, atStart: false) }
            await pause(0.15)
        }
        func undo() async { EditorState.undo(editor, redo: false); await event() }
        func redo() async { EditorState.undo(editor, redo: true); await event() }
        enum Place: String, CaseIterable { case nothing, title, instructions }
        func focus(_ place: Place) async {
            window.makeFirstResponder(nil)
            let fields = editable(window.contentView)
            if place == .title, let f = fields.first(where: { $0 is NSTextField }) { window.makeFirstResponder(f) }
            if place == .instructions, let f = fields.first(where: { $0 is MarkdownTextView }) { window.makeFirstResponder(f) }
            await pause(0.1)
            if place != .nothing { check("the cursor is in the \(place.rawValue)", window.firstResponder is NSTextView) }
        }
        func type() async {
            (window.firstResponder as? NSTextView)?.insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0))
            await event()
        }
        var guide: Guide { editor.doc.guide }
        let edit = NSApp.mainMenu?.items.compactMap(\.submenu).flatMap(\.items) ?? []
        for name in ["Undo", "Redo"] { check("one \(name) in the menus", edit.filter { $0.title.hasPrefix(name) }.count == 1) }
        await event()
        for i in 1...4 { editor.addStep(title: "Step \(i)"); editor.updateStep { $0.text = "Text \(i)" }; await event() }
        let ids = guide.steps.map(\.id)
        let whole = guide

        for before in Place.allCases {
            for after in Place.allCases {
                editor.select(step: ids[2]); await pause(0.2)
                await focus(before)
                if before != .nothing { await type() }
                let typed = guide
                check("typing in the \(before.rawValue) changes only that step", before == .nothing || (typed != whole && zip(typed.steps, whole.steps).filter { $0 != $1 }.count == 1))
                editor.deleteStep(); await event()
                check("deleting lets go of the text being edited", !(window.firstResponder is NSText))
                await focus(after)
                await undo()
                check("cursor in \(before.rawValue), then \(after.rawValue): one Undo brings the step back, selected", guide == typed && editor.selectedStepID == ids[2])
                await redo()
                check("Redo deletes it again", guide.steps.map(\.id) == ids.filter { $0 != ids[2] } && editor.currentStep != nil)
                await undo()
                for _ in 0..<4 where guide != whole { await undo() }
                check("more Undo takes back the typing", guide == whole)
            }
        }

        // Back as far as it goes: every step deleted, then all of them back.
        for id in [ids[4], ids[0], ids[1], ids[5], ids[2], ids[3]] + ids.dropFirst(6) { editor.deleteStep(id); await event() }
        check("every step is deleted", guide.steps.isEmpty && editor.selectedStepID == EditorState.overviewID)
        for n in 1...ids.count { await undo(); if guide.steps.count != n { check("Undo \(n) brings back one step", false) } }
        check("Undo brings back every step, in order", guide == whole)

        // Undoing a new step leaves the one before it selected, so the next capture goes there.
        editor.select(step: ids[1]); await event()
        editor.addStep(title: "New"); await event()
        await undo()
        check("undoing a new step selects the one before it", guide == whole && editor.selectedStepID == ids[1])
        editor.addStep(title: "Next"); await event()
        check("and the next one goes there, not at the end", guide.steps.count == ids.count + 1 && guide.steps[2].title == "Next")
        await undo()
        // The same without waiting for the window to catch up, as when it's hidden for a capture.
        editor.addStep(title: "New"); await event()
        window.undoManager?.undo(); editor.addStep(title: "Next")
        check("nor when it comes at once", guide.steps.count == ids.count + 1 && guide.steps[2].title == "Next")
        await event(); await undo()

        // The guide's own title on the Overview.
        editor.deleteStep(ids[2]); await event()
        editor.select(step: EditorState.overviewID); await pause(0.3)
        await focus(.title)
        await undo()
        check("with the cursor in the guide's title, one Undo brings a step back", guide == whole && editor.selectedStepID == ids[2])
        editor.select(step: EditorState.overviewID); await pause(0.3)
        await focus(.title); await type()
        check("typing changes the guide's title", guide.subject != whole.subject)
        await undo()
        check("and Undo takes it back", guide == whole)

        // Undo in the middle of the text.
        editor.select(step: ids[3]); await pause(0.2)
        await focus(.instructions)
        if let text = window.firstResponder as? NSTextView {
            text.setSelectedRange(NSRange(location: 2, length: 0)); await type()
            await undo()
            check("Undo leaves the cursor where the text changed", guide == whole && text.string == "Text 1" && text.selectedRange() == NSRange(location: 2, length: 0))
        }

        // Typing that's undone after choosing another step.
        editor.select(step: ids[0]); await pause(0.2)
        await focus(.instructions); await type()
        editor.select(step: ids[3]); await pause(0.3); await event()
        for _ in 0..<3 where guide != whole {
            await undo()
            check("undoing typing leaves the other steps' text alone", Array(guide.steps.dropFirst()) == Array(whole.steps.dropFirst()))
        }
        check("and takes back the typing", guide == whole)
        print(ok ? "OK" : "FAILED")
    }

    /// Clicks and drags on the picture with every tool, using real mouse events.
    static func clicks(picture output: URL?) async {
        setvbuf(stdout, nil, _IOLBF, 0)
        NSApp.setActivationPolicy(.accessory)
        await pause(1)
        let file = NSApp.mainMenu?.items.compactMap(\.submenu).first { $0.items.contains { $0.title == "New Practice Guide" } }
        if let file, let i = file.items.firstIndex(where: { $0.title == "New Practice Guide" }) { file.performActionForItem(at: i) }
        await pause(2)
        guard let editor = CaptureRouter.shared.activeEditor, let window = editor.window else { print("FAILED: no guide window"); return }
        window.setFrame(NSRect(x: 60, y: 60, width: 1250, height: 800), display: true)
        editor.select(step: editor.doc.guide.steps[0].id)
        editor.updateStep { $0.canvas.annotations = [] }
        await pause(1)
        guard let screen = canvas(window) else { print("FAILED: no canvas"); return }
        actActive(window)
        let r = window.convertFromScreen(screen)
        var ok = true
        func check(_ what: String, _ pass: Bool) { print(pass ? "ok:" : "FAILED:", what); if !pass { ok = false } }
        func send(_ type: NSEvent.EventType, _ p: NSPoint) async {
            if let e = NSEvent.mouseEvent(with: type, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                          windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { NSApp.sendEvent(e) }
            await pause(0.06)
        }
        let from = NSPoint(x: r.midX - 60, y: r.midY + 20)
        func drag(to ends: [CGSize]) async {
            await send(.leftMouseDown, from)
            for d in ends { await send(.leftMouseDragged, NSPoint(x: from.x + d.width, y: from.y - d.height)) }
            let last = ends.last ?? .zero
            await send(.leftMouseUp, NSPoint(x: from.x + last.width, y: from.y - last.height))
            await pause(0.15)
        }
        var all: [Annotation] { editor.currentStep?.canvas.annotations ?? [] }
        func clear() async { editor.commitPendingTextEdit(); editor.selectedAnnotationID = nil; editor.updateStep { $0.canvas.annotations = [] }; await pause(0.15) }
        for tool in Tool.allCases {
            guard let kind = tool.kind else { continue }
            editor.tool = tool
            await clear()
            let clickAdds = kind == .text || kind == .counter
            await drag(to: [])
            check("\(tool.label): a click adds \(clickAdds ? "one" : "nothing")", all.count == (clickAdds ? 1 : 0))
            await clear()
            if !clickAdds {
                await drag(to: [CGSize(width: 2, height: 1)])
                check("\(tool.label): a slightly shaky click adds nothing", all.isEmpty && editor.selectedAnnotationID == nil)
                await clear()
                await drag(to: [CGSize(width: 40, height: 30), CGSize(width: 1, height: 0)])
                check("\(tool.label): dragging out and back adds nothing", all.isEmpty && editor.selectedAnnotationID == nil)
                await clear()
            }
            await drag(to: [CGSize(width: 2, height: 2), CGSize(width: 30, height: 20), CGSize(width: 90, height: 50)])
            check("\(tool.label): a drag adds one, selected", all.count == 1 && all.first?.kind == kind && editor.selectedAnnotationID == all.first?.id)
        }

        // The spotlight's border, through the inspector's own switch.
        let saved = PresetStore.shared.defaults[.spotlight]
        PresetStore.shared.resetDefault(for: .spotlight)
        editor.tool = .spotlight
        await clear()
        await drag(to: [CGSize(width: 30, height: 20), CGSize(width: 170, height: 90)])
        await pause(0.4)
        check("Spotlight: no border to begin with", all.first?.style.lineWidth == 0)
        func picture(_ url: URL?) {
            guard let url else { return }
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            p.arguments = ["-x", "-o", "-l\(window.windowNumber)", url.path]
            try? p.run(); p.waitUntilExit()
        }
        /// Clicks the first switch in the inspector, which is Border while a spotlight is selected.
        func clickSwitch(_ view: NSView? = nil) -> Bool {
            guard let view = view ?? window.contentView else { return false }
            if let s = view as? NSSwitch { s.performClick(nil); return true }
            return view.subviews.contains { clickSwitch($0) }
        }
        let pressed = clickSwitch()
        await pause(0.6)
        check("Spotlight: the Border switch adds one", pressed && all.first?.style.lineWidth == 4)
        picture(output)
        check("Spotlight: and takes it away", clickSwitch())
        await pause(0.4)
        check("Spotlight: it's gone", all.first?.style.lineWidth == 0)
        if let saved { PresetStore.shared.setDefault(saved, for: .spotlight) } else { PresetStore.shared.resetDefault(for: .spotlight) }

        // Right-click and Control-click: Copy Image, whichever tool is chosen, and nothing drawn.
        let clipboard = NSPasteboard(name: NSPasteboard.Name("StepGuide test"))
        EditorState.clipboard = clipboard
        var menu: [String] = []
        let watcher = NotificationCenter.default.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil) { note in
            MainActor.assumeIsolated {
                guard let m = note.object as? NSMenu else { return }
                // Once it's really open; before that, closing it does nothing.
                let choose = Timer(timeInterval: 0.1, repeats: false) { _ in
                    MainActor.assumeIsolated {
                        menu = m.items.map(\.title)
                        m.cancelTrackingWithoutAnimation()
                        if let i = m.items.firstIndex(where: { $0.title == "Copy Image" }) { m.performActionForItem(at: i) }
                    }
                }
                RunLoop.main.add(choose, forMode: .common)
            }
        }
        for tool in [Tool.select, .arrow, .counter, .text, .crop, .counter, .text] {
            for control in [false, true] {
                await clear()
                editor.tool = tool
                clipboard.clearContents()
                menu = []
                let before = editor.currentStep!.canvas
                for type in control ? [NSEvent.EventType.leftMouseDown, .leftMouseUp] : [.rightMouseDown, .rightMouseUp] {
                    if let e = NSEvent.mouseEvent(with: type, location: from, modifierFlags: control ? .control : [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                  windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { NSApp.postEvent(e, atStart: false) }
                    await pause(0.25)
                }
                let expected = CanvasRenderer(step: editor.currentStep!, images: editor.doc.images).pngData()
                check("\(tool.label): \(control ? "Control" : "right")-click copies the image", menu == ["Copy Image"] && expected != nil && clipboard.data(forType: .png) == expected)
                check("\(tool.label): and changes nothing", editor.currentStep!.canvas == before && editor.tool == tool && editor.editingTextID == nil)
            }
        }
        NotificationCenter.default.removeObserver(watcher)
        // In this test's background window, the first click after a menu does nothing.
        await send(.leftMouseDown, from); await send(.leftMouseUp, from)
        editor.tool = .arrow
        await clear()
        await drag(to: [CGSize(width: 30, height: 20), CGSize(width: 90, height: 50)])
        check("drawing still works afterward", all.count == 1)

        // The guide's version, typed in the Overview's inspector.
        editor.select(step: EditorState.overviewID)
        await pause(0.8)
        func field(_ view: NSView? = nil) -> NSTextField? {
            guard let view = view ?? window.contentView else { return nil }
            // The first field in the inspector, on the right.
            if let f = view as? NSTextField, f.isEditable, f.convert(f.bounds, to: nil).minX > window.frame.width - 290 { return f }
            for v in view.subviews { if let f = field(v) { return f } }
            return nil
        }
        picture(output.map { $0.deletingLastPathComponent().appendingPathComponent("version-empty.png") })
        /// Whether macOS has hover text waiting at this spot, and what it says. (Showing it takes the real pointer.)
        func hoverText(at p: NSPoint, in view: NSView) -> String? {
            if let tip = view.toolTip, view.convert(view.visibleRect, to: nil).contains(p),
               view.trackingAreas.contains(where: { ($0.owner as? NSObject)?.className == "NSToolTipManager" }) { return tip }
            for v in view.subviews { if let s = hoverText(at: p, in: v) { return s } }
            return nil
        }
        if let content = window.contentView, let f = field() {
            let box = f.convert(f.bounds, to: nil)
            for (name, x) in [("the box", box.midX), ("its left edge", box.minX - 4), ("the word Version", window.frame.width - 230)] {
                check("Version: hover text over \(name)", hoverText(at: NSPoint(x: x, y: box.midY), in: content)?.hasPrefix("Type a version number") == true)
            }
            // The hover text lies over the box, so make sure a click still gets through, even at the edge.
            await send(.leftMouseDown, NSPoint(x: box.minX - 4, y: box.midY))
            await send(.leftMouseUp, NSPoint(x: box.minX - 4, y: box.midY))
            await pause(0.3)
            check("Version: clicking the edge of the box starts typing", (window.firstResponder as? NSTextView)?.isFieldEditor == true)
        }
        if let f = field(), window.makeFirstResponder(f), let text = window.firstResponder as? NSTextView {
            text.insertText("1.2", replacementRange: NSRange(location: NSNotFound, length: 0))
            await pause(0.4)
            window.makeFirstResponder(nil)
            await pause(0.4)
            check("Version: what's typed is saved in the guide", editor.doc.guide.version == "1.2")
        } else { check("Version: there's a field", false) }
        picture(output.map { $0.deletingLastPathComponent().appendingPathComponent("version.png") })
        window.appearance = NSAppearance(named: .darkAqua)
        await pause(0.5)
        picture(output.map { $0.deletingLastPathComponent().appendingPathComponent("version-dark.png") })
        print(ok ? "OK" : "FAILED")
        window.close()
    }

    /// Tab, Shift-Tab, Return and pasting in the alt text box, and that the instructions still take them.
    static func altText(image: URL) async {
        NSApp.setActivationPolicy(.accessory)
        for w in NSApp.windows where w.isVisible { w.close() }
        guard let png = try? Data(contentsOf: image) else { print("Can't read \(image.path)"); return }
        let (window, editor) = await sampleWindow()
        editor.receive(CapturedImage(data: png, title: "With a picture"), intent: .newStep)
        await pause(1.5)
        window.makeKey()
        func box(_ label: String, in view: NSView? = nil) -> MarkdownTextView? {
            guard let view = view ?? window.contentView else { return nil }
            if let t = view as? MarkdownTextView, t.accessibilityLabel()?.hasPrefix(label) == true { return t }
            for v in view.subviews { if let t = box(label, in: v) { return t } }
            return nil
        }
        func press(_ key: String, code: UInt16, shift: Bool = false) async {
            for type in [NSEvent.EventType.keyDown, .keyUp] {
                if let e = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: shift ? .shift : [],
                                            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                            context: nil, characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: code) {
                    NSApp.sendEvent(e)
                }
            }
            await pause(0.2)
        }
        var ok = true
        func check(_ what: String, _ good: Bool, _ detail: String) {
            print(good ? "ok:" : "FAILED:", what, "|", detail)
            if !good { ok = false }
        }
        for position in [MediaPosition.textBelow, .textAbove] {
            editor.updateStep { $0.mediaPosition = position }
            editor.documentDidChange()
            await pause(0.8)
            guard let alt = box("Alt text") else { check("find the alt text box", false, "\(position)"); continue }
            func start(_ text: String) {
                alt.string = text
                alt.didChangeText()
                editor.documentDidChange()   // The sample binding doesn't report its own changes.
                window.makeFirstResponder(alt)
                alt.setSelectedRange(NSRange(location: (text as NSString).length, length: 0))
            }
            start("A menu")
            await press("\t", code: 48)
            check("Tab leaves, \(position)", window.firstResponder !== alt && window.firstResponder !== window && alt.string == "A menu", "\(alt.string.debugDescription), focus \(focus(window))")
            start("A menu")
            await press("\u{19}", code: 48, shift: true)
            check("Shift-Tab leaves, \(position)", window.firstResponder !== alt && window.firstResponder !== window && alt.string == "A menu", "\(alt.string.debugDescription), focus \(focus(window))")
            start("A menu")
            await press("\r", code: 36)
            check("Return adds nothing, \(position)", window.firstResponder === alt && alt.string == "A menu", alt.string.debugDescription)
            for (pasted, want) in [("one\n\ttwo\n", "one two"), (" and more", " and more"), ("\n", "")] {
                start("A menu")
                let pasteboard = NSPasteboard.withUniqueName()
                pasteboard.clearContents()
                pasteboard.setString(pasted, forType: .string)
                _ = alt.readSelection(from: pasteboard)
                pasteboard.releaseGlobally()
                check("paste \(pasted.debugDescription)", alt.string == "A menu" + want && editor.currentStep?.altText == alt.string, alt.string.debugDescription)
            }
            guard let text = box("Step instructions") else { check("find the instructions", false, "\(position)"); continue }
            window.makeFirstResponder(text)
            text.string = "1. One"
            text.didChangeText()
            text.setSelectedRange(NSRange(location: 6, length: 0))
            await press("\r", code: 36)
            check("Return in the instructions starts an item", text.string == "1. One\n2. ", text.string.debugDescription)
        }
        print(ok ? "OK" : "FAILED")
        window.makeFirstResponder(nil)
    }

    private static func tabCheck(_ window: NSWindow, _ editor: EditorState, _ title: String) async {
        window.makeKey()   // Key presses only reach the key window.
        func findCanvasImage(_ e: Any, _ depth: Int = 0) -> NSObject? {
            guard depth < 40, let o = e as? NSObject else { return nil }
            let label = NSSelectorFromString("accessibilityLabel"), kids = NSSelectorFromString("accessibilityChildren")
            if o.responds(to: label), (o.perform(label)?.takeUnretainedValue() as? String) == "Image 1 of 2" { return o }
            let ordered = NSSelectorFromString("accessibilityChildrenInNavigationOrder")
            for s in [ordered, kids] where o.responds(to: s) {
                for k in o.perform(s)?.takeUnretainedValue() as? [Any] ?? [] {
                    if let f = findCanvasImage(k, depth + 1) { return f }
                }
            }
            return nil
        }
        for shift in [false, true] {
            print("\n=== \(shift ? "Shift-Tab" : "Tab") from the canvas, \(title)")
            editor.clearCanvasSelection()
            let press = NSSelectorFromString("accessibilityPerformPress")
            if let image = findCanvasImage(window), image.responds(to: press) { _ = image.perform(press) }
            else { print("Couldn't press the image") }
            await pause(0.4)
            print("start: image selected \(editor.selectedImageID != nil), focus \(focus(window))")
            for n in 1...6 where !(window.firstResponder is NSText) {
                for type in [NSEvent.EventType.keyDown, .keyUp] {
                    if let e = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: shift ? .shift : [],
                                                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                                context: nil, characters: shift ? "\u{19}" : "\t",
                                                charactersIgnoringModifiers: shift ? "\u{19}" : "\t", isARepeat: false, keyCode: 48) {
                        NSApp.sendEvent(e)
                    }
                }
                await pause(0.15)
                print("\(n): \(editor.selectedAnnotation?.kind.displayName ?? "no annotation"), focus \(focus(window))")
            }
            // Without annotations or with four, six presses are enough to get out.
            print(window.firstResponder is NSText ? "ok:" : "FAILED:", "\(shift ? "Shift-Tab" : "Tab") leaves the picture, \(title)")
        }
        window.makeFirstResponder(nil)
        editor.clearCanvasSelection()
    }

    private static func focus(_ w: NSWindow) -> String {
        guard let r = w.firstResponder else { return "none" }
        let name = (r as? NSView)?.accessibilityLabel() ?? ""
        return (name.isEmpty ? String(r.className.prefix(30)) : name) + (w.isKeyWindow ? "" : " (window isn't key)")
    }

    private static func dump(_ window: NSWindow, _ title: String) {
        print("\n=== \(title)")
        walk(window, depth: 0)
    }

    private static func walk(_ element: Any, depth: Int) {
        guard depth < 40, let e = element as? NSObject else { return }
        func get(_ name: String) -> Any? {
            let s = NSSelectorFromString(name)
            if e.responds(to: s) { return e.perform(s)?.takeUnretainedValue() }
            // List rows are stand-ins that only answer the older attribute calls.
            let old = NSSelectorFromString("accessibilityAttributeValue:")
            guard e.responds(to: old) else { return nil }
            let key = name == "accessibilityLabel" ? "AXDescription" : name.replacingOccurrences(of: "accessibility", with: "AX")
            return e.perform(old, with: key)?.takeUnretainedValue()
        }
        func text(_ name: String) -> String {
            let v = get(name)
            return v as? String ?? (v as? NSAttributedString)?.string ?? ""   // Some names are styled text.
        }
        let role = text("accessibilityRole").replacingOccurrences(of: "AX", with: "")
        let label = [text("accessibilityLabel"), text("accessibilityTitle")].filter { !$0.isEmpty }.joined(separator: " / ")
        let value = get("accessibilityValue").map { "\($0)".prefix(70) } ?? ""
        if role != "Unknown" || !label.isEmpty {
            print(String(repeating: "  ", count: depth) + "\(role.isEmpty ? e.className : role) \"\(label)\"" + (value.isEmpty ? "" : " = \(value)"))
        }
        let ordered = get("accessibilityChildrenInNavigationOrder") as? [Any]
        let children = (ordered?.isEmpty == false ? ordered : get("accessibilityChildren") as? [Any]) ?? []
        // Menus' contents and scroll bars only add noise.
        if role == "ScrollBar" || role == "MenuButton" || role == "PopUpButton" { return }
        for c in children { walk(c, depth: depth + 1) }
    }
}
