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
        dump(window, "New guide, no steps")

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

        ExportPreview.show(.html, editor: editor)
        await pause(2)
        if let w = NSApp.windows.first(where: { $0.isVisible && $0.title.contains("Preview") }) {
            dump(w, "Export preview")
            w.close()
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
        if get("accessibilityRole") as? String == "AXButton", o.responds(to: press),
           [get("accessibilityLabel"), get("accessibilityTitle")].contains(where: { $0 as? String == label }) {
            _ = o.perform(press)
            return true
        }
        return (get("accessibilityChildren") as? [Any] ?? []).contains { Self.press(label, in: $0, depth: depth + 1) }
    }

    private static func pause(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }

    /// Presses Tab, then Shift-Tab, starting on the canvas, and prints where each press goes.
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
        func text(_ name: String) -> String { (get(name) as? String) ?? "" }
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
