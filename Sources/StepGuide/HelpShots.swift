import AppKit
import SwiftUI

/// Development tool that makes the pictures in the help. It opens a real StepGuide window with
/// a small sample guide, sets it up for each picture and photographs the window with
/// /usr/sbin/screencapture. Run it from Finder's side so Screen Recording permission applies:
///   scripts/make-help-screenshots.sh   (--welcome-only for just the welcome window)
/// which keeps your open documents from reopening and shows the standard ⌘⇧4 shortcut.
@MainActor
enum HelpShots {
    private static var out = URL(fileURLWithPath: ".")

    static func run(output: URL) async {
        out = output
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        NSApp.appearance = NSAppearance(named: .aqua)   // Light pictures, whatever the Mac is set to.
        NSApp.activate()
        await pause(1)
        if let welcome = NSApp.windows.first(where: { $0.isVisible && $0.identifier?.rawValue.hasPrefix(WelcomeView.windowID) == true }) {
            _ = await shot(welcome, "welcome.png")
        } else { print("Couldn't find the welcome window.") }
        if CommandLine.arguments.contains("--welcome-only") { return }
        // Close anything the app opened at launch (the welcome window, an open panel or an untitled document).
        for w in NSApp.windows where w.isVisible { w.close() }
        await pause(0.5)

        // 1. Settings: a picture for the Settings topic, and the screenshot used in the sample guide.
        // Open Settings through its menu item (StepGuide ▸ Settings…, ⌘,).
        if let appMenu = NSApp.mainMenu?.items.first?.submenu,
           let i = appMenu.items.firstIndex(where: { $0.keyEquivalent == "," }) {
            appMenu.performActionForItem(at: i)
        }
        await pause(1.2)
        guard let settingsWindow = NSApp.windows.first(where: {
                  $0.isVisible && ($0.title.localizedCaseInsensitiveContains("settings")
                                   || $0.identifier?.rawValue.localizedCaseInsensitiveContains("settings") == true) }),
              let settingsPNG = await shot(settingsWindow, "settings.png")
        else {
            // Never fall back to another window: it could be one of the user's own documents.
            print("Couldn't find the Settings window; stopping."); return
        }
        settingsWindow.close()

        // 2. A document window driven through its editor.
        final class Box { var doc = GuideDocument() }
        let box = Box()
        let binding = Binding(get: { box.doc }, set: { box.doc = $0 })
        let editor = EditorState()
        let host = NSHostingController(rootView: DocumentView(document: binding, fileURL: nil, editor: editor))
        host.sceneBridgingOptions = .all
        let window = NSWindow(contentViewController: host)
        window.toolbarStyle = .unified
        window.title = "Capture Shortcut"
        window.setContentSize(NSSize(width: 1240, height: 800))
        window.center()
        window.makeKeyAndOrderFront(nil)
        await pause(1.5)
        window.setContentSize(NSSize(width: 1240, height: 800))
        await pause(0.5)
        _ = await shot(window, "new-document.png")

        // The sample guide.
        editor.document.wrappedValue.guide.subject = "Set Up Your Capture Shortcut"
        editor.document.wrappedValue.guide.summary = "Choose the keys that capture a screenshot from any app, and how each capture starts."
        editor.receive(CapturedImage(data: settingsPNG, title: "Open StepGuide Settings"), intent: .newStep)
        guard let step1 = editor.currentStep, let image1 = step1.canvas.images.first else { return }
        editor.updateStep {
            $0.title = "Open StepGuide Settings"
            $0.text = "1. Choose **StepGuide ▸ Settings…**\n2. Turn on **Capture from any app with the shortcut**.\n3. Click the shortcut and press the keys you want."
            $0.altText = "StepGuide's Settings window, with the Capture section at the top."
        }
        _ = await OCRStore.shared.recognizedTexts(for: image1.imageID, data: editor.doc.images[image1.imageID])
        let texts = OCRStore.shared.canvasTexts(editor.currentStep!.canvas, images: editor.doc.images)
        func find(_ s: String) -> CGRect? { texts.first { $0.text.localizedCaseInsensitiveContains(s) }?.rect }
        let size = editor.currentStep!.canvas.size
        editor.place(.counter, at: find("Capture from any app") ?? CGRect(x: size.width * 0.3, y: 90, width: 100, height: 16))
        editor.place(.counter, at: texts.first { $0.text.hasPrefix("Capture shortcut") }?.rect ?? CGRect(x: size.width * 0.3, y: 130, width: 100, height: 16))
        editor.place(.rectangle, at: find("Captures start") ?? CGRect(x: 40, y: 170, width: 200, height: 18))
        editor.place(.arrow, at: texts.first { $0.text == "Reset" }?.rect ?? CGRect(x: size.width - 90, y: 120, width: 50, height: 18))
        let arrowID = editor.currentStep!.canvas.annotations.last!.id
        editor.clearCanvasSelection()
        editor.tool = .select

        // Step 2: two pictures side by side, alt text missing.
        editor.receive(CapturedImage(data: settingsPNG, title: "Choose how captures start"), intent: .newStep)
        if let top = crop(settingsPNG, fraction: CGRect(x: 0, y: 0, width: 1, height: 0.45)) {
            editor.receive(CapturedImage(data: top, title: nil), intent: .addImage)
        }
        editor.arrangeImages(.sideBySide)
        editor.updateStep {
            $0.title = "Choose how captures start"
            $0.text = "Pick **An area** to drag out part of the screen, or **A window** to click one. Space switches while you choose."
        }
        let step2 = editor.currentStep!.id

        // Step 2.1: text only, indented.
        editor.addStep(title: "Try it")
        editor.updateStep { $0.text = "Press your shortcut in any app. The new step appears here, titled after the window you captured." }
        editor.indent(1)
        await pause(2.5)   // Let alt-text drafting finish, then clear step 2's to show the warning.
        if let i = editor.doc.guide.steps.firstIndex(where: { $0.id == step2 }) {
            editor.document.wrappedValue.guide.steps[i].altText = ""
        }

        // 3. The pictures.
        editor.select(step: EditorState.overviewID)
        await pause(1)
        _ = await shot(window, "overview.png")

        editor.select(step: step1.id)
        await pause(1.2)
        if let full = await shot(window, "window.png") {
            let bar = window.frame.height - window.contentLayoutRect.height
            save(crop(full, points: CGRect(x: 0, y: 0, width: window.frame.width, height: bar), window: window), "toolbar.png")
            save(crop(full, points: CGRect(x: 0, y: 0, width: 270, height: window.frame.height), window: window), "sidebar.png")
        }

        editor.selectedAnnotationID = arrowID
        await pause(1)
        if let full = await shot(window, "annotation-selected.png") {
            save(crop(full, points: CGRect(x: window.frame.width - 300, y: 0, width: 300, height: window.frame.height), window: window), "inspector-annotation.png")
        }

        // A spotlight, only for its own picture.
        let withoutSpotlight = editor.currentStep!.canvas
        editor.place(.spotlight, at: CGRect(x: 14, y: 50, width: size.width - 28, height: 138))
        editor.updateStep { $0.canvas.dimming = 5 }   // The standard amount, whatever yours is.
        editor.documentDidChange()   // The sample binding doesn't report its own changes.
        await pause(1)
        _ = await shot(window, "spotlight.png")
        editor.clearCanvasSelection()
        editor.updateStep { $0.canvas = withoutSpotlight }
        editor.documentDidChange()

        // Likewise a magnifier, around the shortcut's keys (level with its name), without the arrow in the way.
        editor.updateStep { $0.canvas.annotations.removeAll { $0.id == arrowID } }
        let keysY = texts.first { $0.text.hasPrefix("Capture shortcut") }?.rect.midY ?? 133
        editor.place(.magnifier, at: CGRect(x: size.width - 103, y: keysY - 12, width: 56, height: 24))
        editor.documentDidChange()
        await pause(1)
        _ = await shot(window, "magnifier.png")
        editor.clearCanvasSelection()
        editor.updateStep { $0.canvas = withoutSpotlight }
        editor.documentDidChange()

        editor.tool = .arrow
        await pause(1)
        if let full = await shot(window, "new-style.png") {
            save(crop(full, points: CGRect(x: window.frame.width - 300, y: 0, width: 300, height: window.frame.height), window: window), "inspector-new-style.png")
        }
        editor.tool = .select

        editor.showPreview = true
        await pause(1)
        _ = await shot(window, "markdown-preview.png")
        editor.showPreview = false

        editor.showPlaceAtText = true
        await pause(2)
        if let sheet = window.attachedSheet { _ = await shot(sheet, "place-at-text.png") }
        editor.showPlaceAtText = false
        await pause(0.8)

        editor.select(step: step2)
        await pause(1)
        _ = await shot(window, "alt-text.png")
        if let second = editor.currentStep?.canvas.images.last {
            editor.selectedImageID = second.id
            await pause(1)
            _ = await shot(window, "images.png")
        }
        editor.clearCanvasSelection()

        editor.select(step: step1.id)
        await pause(0.5)
        ExportPreview.show(.pdf, editor: editor)
        await pause(2.5)
        if let preview = NSApp.windows.first(where: { $0.isVisible && $0.title.hasPrefix("PDF Preview") }) {
            _ = await shot(preview, "export-preview.png")
            preview.close()
        }

        window.close()
        print("Help pictures written to \(out.path)")
    }

    /// Development check: photographs the Help window's topic list and some topics.
    static func checkHelp(output: URL) async {
        out = output
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        NSApp.activate()
        for w in NSApp.windows where w.isVisible { w.close() }
        let window = NSWindow(contentViewController: NSHostingController(rootView: HelpView()))
        window.styleMask.insert(.fullSizeContentView)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.setContentSize(NSSize(width: 820, height: 860))
        window.center()
        window.makeKeyAndOrderFront(nil)
        await pause(1.5)
        _ = await shot(window, "help-home.png")
        for id in ["getting-started", "annotation-tools", "styling", "voiceover"] {
            HelpNavigator.shared.open(id)
            await pause(1.2)
            _ = await shot(window, "help-\(id).png")
        }
        HelpNavigator.shared.history.removeAll()
        HelpNavigator.shared.query = "counter"
        await pause(1)
        _ = await shot(window, "help-search.png")
        HelpNavigator.shared.query = ""
        window.close()
    }

    private static func pause(_ seconds: Double) async {
        try? await Task.sleep(for: .seconds(seconds))
    }

    /// Photographs one window (without its shadow) and returns the PNG.
    private static func shot(_ w: NSWindow, _ name: String) async -> Data? {
        // Windows of an app that isn't in front are drawn gray, as if turned off.
        for _ in 0..<10 where !NSApp.isActive {
            NSRunningApplication.current.activate(options: [.activateAllWindows])
            await pause(0.3)
        }
        if !NSApp.isActive { print("Not in front, so gray: \(name)") }
        w.displayIfNeeded()
        await pause(0.3)
        let url = out.appendingPathComponent(name)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        p.arguments = ["-x", "-o", "-l\(w.windowNumber)", url.path]
        do { try p.run() } catch { return nil }
        while p.isRunning { await pause(0.05) }
        let data = try? Data(contentsOf: url)
        print(data == nil ? "Failed: \(name)" : "Wrote \(name)")
        return data
    }

    private static func save(_ data: Data?, _ name: String) {
        guard let data else { return }
        try? data.write(to: out.appendingPathComponent(name))
        print("Wrote \(name)")
    }

    /// Part of a window picture, given in the window's points from its top-left corner.
    private static func crop(_ png: Data, points r: CGRect, window: NSWindow) -> Data? {
        guard let cg = ImageStore.decode(png) else { return nil }
        let k = CGFloat(cg.width) / window.frame.width
        return crop(cg, CGRect(x: r.minX * k, y: r.minY * k, width: r.width * k, height: r.height * k))
    }

    private static func crop(_ png: Data, fraction f: CGRect) -> Data? {
        guard let cg = ImageStore.decode(png) else { return nil }
        let w = CGFloat(cg.width), h = CGFloat(cg.height)
        return crop(cg, CGRect(x: f.minX * w, y: f.minY * h, width: f.width * w, height: f.height * h))
    }

    private static func crop(_ cg: CGImage, _ r: CGRect) -> Data? {
        guard let part = cg.cropping(to: r.integral) else { return nil }
        return ImageStore.pngData(part, dpi: 144)
    }
}
