import AppKit
import Carbon.HIToolbox
import SwiftUI
import Vision

// MARK: - Text recognition (for "place at text", descriptions and alt-text drafts)

struct RecognizedText: Hashable, Identifiable {
    var id: String { "\(string)-\(rect.minX)-\(rect.minY)" }
    let string: String
    /// Normalized to the image, origin top-left.
    let rect: CGRect
    /// Vision's confidence in the reading, 0 to 1.
    var confidence: Float = 1
}

@MainActor @Observable
final class OCRStore {
    static let shared = OCRStore()
    private(set) var results: [String: [RecognizedText]] = [:]
    private var pending: Set<String> = []

    func texts(for imageID: String, data: Data?) -> [RecognizedText] {
        if let r = results[imageID] { return r }
        guard let data, !pending.contains(imageID) else { return [] }
        pending.insert(imageID)
        Task.detached(priority: .utility) {
            let found = Self.recognize(data)
            await MainActor.run {
                self.results[imageID] = found
                self.pending.remove(imageID)
            }
        }
        return []
    }

    /// Waits for text recognition of one image, running it if it hasn't run yet.
    func recognizedTexts(for imageID: String, data: Data?) async -> [RecognizedText] {
        if let r = results[imageID] { return r }
        guard let data else { return [] }
        let found = await Task.detached(priority: .utility) { Self.recognize(data) }.value
        results[imageID] = found
        pending.remove(imageID)
        return found
    }

    nonisolated static func recognize(_ data: Data) -> [RecognizedText] {
        guard let cg = ImageStore.decode(data) else { return [] }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        try? VNImageRequestHandler(cgImage: cg).perform([request])
        return (request.results ?? []).compactMap { obs in
            guard let c = obs.topCandidates(1).first else { return nil }
            let b = obs.boundingBox
            return RecognizedText(string: c.string, rect: CGRect(x: b.minX, y: 1 - b.maxY, width: b.width, height: b.height),
                                  confidence: c.confidence)
        }
    }

    /// Recognized text across a canvas, in canvas coordinates.
    func canvasTexts(_ canvas: StepCanvas, images: [String: Data]) -> [(text: String, rect: CGRect)] {
        canvas.images.flatMap { img in
            texts(for: img.imageID, data: images[img.imageID]).map { t in
                (t.string, CGRect(x: img.frame.minX + t.rect.minX * img.frame.width,
                                  y: img.frame.minY + t.rect.minY * img.frame.height,
                                  width: t.rect.width * img.frame.width,
                                  height: t.rect.height * img.frame.height))
            }
        }
    }
}

// MARK: - Describing annotations in words (VoiceOver labels)

enum AnnotationDescriber {
    static func region(_ p: CGPoint, in size: CGSize) -> String {
        guard size.width > 0, size.height > 0 else { return "" }
        let v = p.y < size.height / 3 ? "top" : p.y > size.height * 2 / 3 ? "bottom" : "middle"
        let h = p.x < size.width / 3 ? "left" : p.x > size.width * 2 / 3 ? "right" : "center"
        if v == "middle" && h == "center" { return "in the center" }
        return v == "middle" ? "at the \(h)" : "at the \(v) \(h)"
    }

    static func nearestText(to p: CGPoint, texts: [(text: String, rect: CGRect)], within: CGFloat = 90) -> String? {
        texts.map { t -> (String, CGFloat) in
            let dx = max(t.rect.minX - p.x, 0, p.x - t.rect.maxX)
            let dy = max(t.rect.minY - p.y, 0, p.y - t.rect.maxY)
            return (t.text, hypot(dx, dy * 1.5))
        }
            .filter { $0.1 < within }
            .min { $0.1 < $1.1 }?.0
    }

    static func containedText(in r: CGRect, texts: [(text: String, rect: CGRect)]) -> String? {
        let inside = texts.filter { r.insetBy(dx: -4, dy: -4).contains(CGPoint(x: $0.rect.midX, y: $0.rect.midY)) }.map(\.text)
        guard !inside.isEmpty else { return nil }
        return inside.prefix(3).joined(separator: ", ") + (inside.count > 3 ? "…" : "")
    }

    static func describe(_ a: Annotation, step: Step, texts: [(text: String, rect: CGRect)]) -> String {
        let size = step.canvas.size
        let b = CanvasGeometry.bounds(of: a)
        let center = CGPoint(x: b.midX, y: b.midY)
        func place(_ p: CGPoint) -> String {
            if let t = nearestText(to: p, texts: texts) { return "near “\(t)”" }
            return region(p, in: size)
        }
        switch a.kind {
        case .counter:
            var s = "Counter \(step.counterLabel(for: a.id) ?? "")"
            s += ", " + place(a.start)
            if let item = step.listItem(forCounter: a.id) { s += ". List item: \(item)" }
            return s
        case .arrow:
            return "\(a.style.stroke.name.capitalized) arrow pointing to \(place(a.end).replacingOccurrences(of: "near ", with: ""))"
        case .text:
            return "Text callout “\(a.text)”, \(region(center, in: size))"
        case .spotlight:
            let inside = containedText(in: a.rect, texts: texts)
            return "Spotlight\(inside.map { " on “\($0)”" } ?? ", \(region(center, in: size))"), dimming \(a.style.dimming) of 9\(a.style.lineWidth > 0 ? ", \(a.style.stroke.name) border" : "")"
        case .magnifier:
            let inside = containedText(in: a.rect, texts: texts)
            return "Magnifier\(inside.map { " on “\($0)”" } ?? ", \(region(center, in: size))"), \(a.style.magnification.formatted()) times"
        case .rectangle, .ellipse, .highlight, .blur:
            let name = a.kind == .blur ? "Blur" : "\(a.style.stroke.name.capitalized) \(a.kind.displayName.lowercased())"
            if let inside = containedText(in: a.rect, texts: texts) {
                return "\(name) \(a.kind == .highlight ? "over" : a.kind == .blur ? "hiding" : "around") “\(inside)”"
            }
            return "\(name), \(region(center, in: size))"
        }
    }
}

// MARK: - Style presets

struct StylePreset: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var kind: AnnotationKind
    var style: AnnotationStyle
}

@MainActor @Observable
final class PresetStore {
    static let shared = PresetStore()
    private(set) var presets: [StylePreset] = []
    private(set) var defaults: [AnnotationKind: AnnotationStyle] = [:]

    init() {
        let d = UserDefaults.standard
        if let data = d.data(forKey: "presets"), let p = try? JSONDecoder().decode([StylePreset].self, from: data) { presets = p }
        if let data = d.data(forKey: "styleDefaults"), let p = try? JSONDecoder().decode([AnnotationKind: AnnotationStyle].self, from: data) { defaults = p }
        if let data = d.data(forKey: "spotlightStyle") { defaults[.spotlight] = try? JSONDecoder().decode(AnnotationStyle.self, from: data) }
        if let n = d.object(forKey: "spotlightDimming") as? Int { defaults[.spotlight, default: .builtInDefault(for: .spotlight)].dimming = n }
        if let data = d.data(forKey: "magnifierStyle") { defaults[.magnifier] = try? JSONDecoder().decode(AnnotationStyle.self, from: data) }
    }

    private func save() {
        UserDefaults.standard.set(try? JSONEncoder().encode(presets), forKey: "presets")
        // Kept apart from the others: older versions can't read styles that include a kind they don't
        // know, and would lose all of them.
        UserDefaults.standard.set(try? JSONEncoder().encode(defaults.filter { ![.spotlight, .magnifier].contains($0.key) }), forKey: "styleDefaults")
        UserDefaults.standard.set(defaults[.spotlight]?.dimming, forKey: "spotlightDimming")   // For 0.8 and older.
        UserDefaults.standard.set(defaults[.spotlight].flatMap { try? JSONEncoder().encode($0) }, forKey: "spotlightStyle")
        UserDefaults.standard.set(defaults[.magnifier].flatMap { try? JSONEncoder().encode($0) }, forKey: "magnifierStyle")
    }

    func style(for kind: AnnotationKind) -> AnnotationStyle { defaults[kind] ?? .builtInDefault(for: kind) }
    func setDefault(_ style: AnnotationStyle, for kind: AnnotationKind) { defaults[kind] = style; save() }
    func resetDefault(for kind: AnnotationKind) { defaults[kind] = nil; save() }
    func presets(for kind: AnnotationKind) -> [StylePreset] { presets.filter { $0.kind == kind } }
    func add(_ name: String, kind: AnnotationKind, style: AnnotationStyle) {
        presets.removeAll { $0.kind == kind && $0.name == name }
        presets.append(StylePreset(name: name, kind: kind, style: style)); save()
    }
    func remove(_ p: StylePreset) { presets.removeAll { $0.id == p.id }; save() }
}

// MARK: - Screen capture

struct CapturedImage {
    var data: Data
    var title: String?
}

/// interactive starts in the mode chosen in Settings (area by default, like macOS's ⌘⇧4);
/// Space switches between area and window while choosing.
enum CaptureMode { case interactive, area, window, fullScreen }

@MainActor
enum CaptureService {
    static var hideDuringCapture: Bool { UserDefaults.standard.object(forKey: "hideDuringCapture") as? Bool ?? true }
    static var includeCursor: Bool { UserDefaults.standard.bool(forKey: "includeCursor") }
    static var startInWindowMode: Bool { UserDefaults.standard.bool(forKey: "captureStartsInWindowMode") }

    /// Takes a screenshot. Tests replace it with a made-up one.
    static var take: (CaptureMode, Int) async -> CapturedImage? = { await capture(mode: $0, delay: $1) }

    static func capture(mode: CaptureMode, delay: Int) async -> CapturedImage? {
        // macOS ties Screen Recording permission to the app's code signature. Without it,
        // screencapture saves nothing, so say so instead of failing silently.
        if !CGPreflightScreenCaptureAccess() {
            CGRequestScreenCaptureAccess()   // Shows the system prompt if macOS hasn't asked yet.
            if !CGPreflightScreenCaptureAccess() { showPermissionAlert(); return nil }
        }
        let wasActive = NSApp.isActive
        // Take StepGuide's windows off screen explicitly, as well as hiding the app: the
        // countdown panel of a timed capture would otherwise bring a hidden app back.
        var hiddenWindows: [NSWindow] = []
        let keyWindow = NSApp.keyWindow
        if hideDuringCapture {
            hiddenWindows = NSApp.windows.filter(\.isVisible)
            hiddenWindows.forEach { $0.orderOut(nil) }
            if wasActive { NSApp.hide(nil) }
            try? await Task.sleep(for: .milliseconds(350))
        }
        defer {
            hiddenWindows.forEach { $0.orderFront(nil) }
            if wasActive {
                NSApp.unhide(nil)
                NSApp.activate()
                keyWindow?.makeKeyAndOrderFront(nil)
            }
        }
        if delay > 0 { await Countdown.run(seconds: delay) }

        let frontTitle = frontWindowTitle()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("capture-\(UUID().uuidString).png")
        // With a delay, the screen is captured as is (so open menus stay open); crop it afterwards.
        var args = ["-x"]
        switch mode {
        case .interactive where delay == 0:
            args += startInWindowMode ? ["-i", "-W", "-o"] : ["-i", "-o"]
        case .area where delay == 0: args += ["-i", "-o"]
        case .window where delay == 0: args += ["-i", "-W", "-o"]
        default: args += ["-m"]
        }
        let chooses = mode != .fullScreen && delay == 0
        if includeCursor && !chooses { args.append("-C") }
        args.append(url.path)
        await run("/usr/sbin/screencapture", args)
        defer { try? FileManager.default.removeItem(at: url) }
        guard let data = try? Data(contentsOf: url), !data.isEmpty else { return nil }
        // In window/area mode the capture ends with a click, so the pointer is over the window
        // that was picked. That beats the front app, which may be StepGuide itself.
        let picked = chooses ? windowTitle(at: NSEvent.mouseLocation) : nil
        return CapturedImage(data: data, title: picked ?? frontTitle)
    }

    @MainActor
    static func showPermissionAlert() {
        let alert = NSAlert()
        alert.messageText = "StepGuide needs Screen Recording permission"
        alert.informativeText = """
            Turn on StepGuide in System Settings ▸ Privacy & Security ▸ Screen & System Audio Recording, \
            then try again. If StepGuide is already on, turn it off and on again: macOS forgets the \
            permission when a new build of the app replaces the old one.
            """
        alert.addButton(withTitle: "Open System Settings")
        alert.addButton(withTitle: "Cancel")
        if alert.runModal() == .alertFirstButtonReturn,
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    private static func run(_ path: String, _ args: [String]) async {
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            let p = Process()
            p.executableURL = URL(fileURLWithPath: path)
            p.arguments = args
            p.terminationHandler = { _ in c.resume() }
            do { try p.run() } catch { c.resume() }
        }
    }

    /// The title of the topmost window of another app under a screen point (Cocoa coordinates),
    /// or that app's name when the window has no title.
    static func windowTitle(at point: NSPoint) -> String? {
        guard let primary = NSScreen.screens.first else { return nil }
        // Window bounds use a top-left origin on the primary screen.
        let p = CGPoint(x: point.x, y: primary.frame.maxY - point.y)
        let me = ProcessInfo.processInfo.processIdentifier
        let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        for w in info {   // Front to back.
            guard (w[kCGWindowLayer as String] as? Int) == 0,
                  (w[kCGWindowOwnerPID as String] as? pid_t) != me,
                  let b = w[kCGWindowBounds as String] as? NSDictionary,
                  let r = CGRect(dictionaryRepresentation: b), r.contains(p) else { continue }
            if let name = w[kCGWindowName as String] as? String, !name.isEmpty { return name }
            return w[kCGWindowOwnerName as String] as? String
        }
        return nil
    }

    /// The title of the frontmost app's front window, used as the default step title. When
    /// StepGuide itself is in front (its Capture button was used), the topmost window of any
    /// other app is used instead.
    static func frontWindowTitle() -> String? {
        let me = ProcessInfo.processInfo.processIdentifier
        let front = NSWorkspace.shared.frontmostApplication.flatMap { $0.processIdentifier == me ? nil : $0.processIdentifier }
        let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        let windows = info.filter {
            ($0[kCGWindowLayer as String] as? Int) == 0 && ($0[kCGWindowOwnerPID as String] as? pid_t) != me
        }
        guard let w = windows.first(where: { front == nil || ($0[kCGWindowOwnerPID as String] as? pid_t) == front }) else { return nil }
        if let name = w[kCGWindowName as String] as? String, !name.isEmpty { return name }
        return w[kCGWindowOwnerName as String] as? String
    }
}

/// A large on-screen countdown before a delayed capture, also announced to VoiceOver.
@MainActor
enum Countdown {
    static func run(seconds: Int) async {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 140, height: 140),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.ignoresMouseEvents = true
        let model = CountdownModel(value: seconds)
        panel.contentView = NSHostingView(rootView: CountdownView(model: model))
        if let screen = NSScreen.main {
            let f = screen.visibleFrame
            panel.setFrameOrigin(NSPoint(x: f.maxX - 170, y: f.maxY - 170))
        }
        panel.orderFrontRegardless()
        for n in stride(from: seconds, to: 0, by: -1) {
            model.value = n
            AccessibilityNotification.Announcement("\(n)").post()
            try? await Task.sleep(for: .seconds(1))
        }
        panel.orderOut(nil)
        try? await Task.sleep(for: .milliseconds(150))
    }
}

@Observable final class CountdownModel { var value: Int; init(value: Int) { self.value = value } }

struct CountdownView: View {
    var model: CountdownModel
    var body: some View {
        Text("\(model.value)")
            .font(.system(size: 72, weight: .bold, design: .rounded)).monospacedDigit()
            .foregroundStyle(.white)
            .frame(width: 130, height: 130)
            .background(.black.opacity(0.75), in: Circle())
    }
}

// MARK: - Global hotkey (see HotKey.swift; ⌘⇧4 by default)

final class HotKeyCenter {
    static let shared = HotKeyCenter()
    private var ref: EventHotKeyRef?
    private var handlerInstalled = false
    var onPress: (() -> Void)?
    /// Why the shortcut isn't working, if it isn't; shown in Settings.
    private(set) var status: String?

    func register() {
        unregister()
        status = nil
        guard UserDefaults.standard.object(forKey: "globalHotKeyEnabled") as? Bool ?? true else { return }
        if !handlerInstalled {
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
                DispatchQueue.main.async { HotKeyCenter.shared.onPress?() }
                return noErr
            }, 1, &spec, nil, nil)
            handlerInstalled = true
        }
        let key = HotKey.current
        let id = EventHotKeyID(signature: OSType(0x5354_4744), id: 1)
        let err = RegisterEventHotKey(key.keyCode, key.modifiers, id, GetApplicationEventTarget(), 0, &ref)
        if err != noErr {
            ref = nil
            status = err == OSStatus(eventHotKeyExistsErr)
                ? "Another app already uses \(key.display). Choose a different shortcut."
                : "\(key.display) couldn't be registered (error \(err)). Choose a different shortcut."
        } else if Self.systemUses(key) {
            status = "macOS uses \(key.display) for its own screenshots. Turn that off in System Settings ▸ Keyboard ▸ Keyboard Shortcuts ▸ Screenshots, or choose a different shortcut."
        }
    }

    func unregister() {
        if let ref { UnregisterEventHotKey(ref) }
        ref = nil
    }

    /// Whether one of macOS's screenshot shortcuts (⌘⇧3, ⌘⇧4, ⌘⇧5 and their ⌃ variants) is
    /// switched on with this key.
    static func systemUses(_ key: HotKey) -> Bool {
        guard let all = UserDefaults(suiteName: "com.apple.symbolichotkeys")?
            .dictionary(forKey: "AppleSymbolicHotKeys") else { return false }
        // Carbon flags → the Cocoa flags stored in that plist.
        var cocoa = 0
        if key.modifiers & UInt32(cmdKey) != 0 { cocoa |= 1 << 20 }
        if key.modifiers & UInt32(shiftKey) != 0 { cocoa |= 1 << 17 }
        if key.modifiers & UInt32(optionKey) != 0 { cocoa |= 1 << 19 }
        if key.modifiers & UInt32(controlKey) != 0 { cocoa |= 1 << 18 }
        for id in ["28", "29", "30", "31", "184"] {
            guard let entry = all[id] as? [String: Any], entry["enabled"] as? Bool == true,
                  let params = (entry["value"] as? [String: Any])?["parameters"] as? [Int], params.count == 3 else { continue }
            if params[1] == Int(key.keyCode) && params[2] == cocoa { return true }
        }
        return false
    }
}

/// Routes a global-hotkey capture to the document window used most recently.
@MainActor
final class CaptureRouter {
    static let shared = CaptureRouter()
    weak var activeEditor: EditorState?
    var isCapturing = false

    func hotKeyPressed() {
        guard !isCapturing else { return }
        guard let editor = activeEditor else {
            ActivityLog.write("shortcut pressed, no guide window")
            NSSound.beep()
            return
        }
        editor.capture(.interactive, intent: .newStep, copies: true)
    }
}
