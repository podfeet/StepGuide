import AppKit
import SwiftUI

@main
struct StepGuideApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    init() {
        Self.carryOverOldSettings()
        // Headless check used during development:
        //   StepGuide --render-test <guide.stepguide> <output folder>
        let args = CommandLine.arguments
        // The development checks take file names, which macOS would otherwise try to open as guides.
        if args.contains(where: { $0.hasPrefix("--") }) {
            UserDefaults.standard.register(defaults: ["NSTreatUnknownArgumentsAsOpen": "NO"])
        }
        if args.contains("--drag-benchmark") {
            MainActor.assumeIsolated { RenderTest.dragBenchmark() }
            exit(0)
        }
        if let i = args.firstIndex(of: "--shadow-test"), args.count > i + 1 {
            MainActor.assumeIsolated { RenderTest.shadowTest(output: URL(fileURLWithPath: args[i + 1])) }
            exit(0)
        }
        if let i = args.firstIndex(of: "--magnifier-test"), args.count > i + 2 {
            let image = URL(fileURLWithPath: args[i + 1]), out = URL(fileURLWithPath: args[i + 2])
            MainActor.assumeIsolated { RenderTest.magnifierTest(image: image, output: out) }
            exit(0)
        }
        if let i = args.firstIndex(of: "--line-test"), args.count > i + 1 {
            let out = URL(fileURLWithPath: args[i + 1])
            MainActor.assumeIsolated { RenderTest.lineTest(output: out) }
            exit(0)
        }
        if let i = args.firstIndex(of: "--arrow-test"), args.count > i + 1 {
            let out = URL(fileURLWithPath: args[i + 1])
            MainActor.assumeIsolated { RenderTest.arrowTest(output: out) }
            exit(0)
        }
        if args.contains("--handle-test") {
            MainActor.assumeIsolated { RenderTest.handleTest() }
            exit(0)
        }
        if args.contains("--layer-test") {
            MainActor.assumeIsolated { RenderTest.layerTest() }
            exit(0)
        }
        if args.contains("--spotlight-test") {
            MainActor.assumeIsolated { RenderTest.spotlightTest() }
            exit(0)
        }
        if let i = args.firstIndex(of: "--header-footer-test"), args.count > i + 2 {
            MainActor.assumeIsolated {
                RenderTest.headerFooterTest(icon: URL(fileURLWithPath: args[i + 1]), output: URL(fileURLWithPath: args[i + 2]))
            }
            exit(0)
        }
        if let i = args.firstIndex(of: "--page-design-test"), args.count > i + 2 {
            MainActor.assumeIsolated {
                RenderTest.pageDesignTest(icon: URL(fileURLWithPath: args[i + 1]), output: URL(fileURLWithPath: args[i + 2]))
            }
            exit(0)
        }
        if let i = args.firstIndex(of: "--contents-test"), args.count > i + 1 {
            MainActor.assumeIsolated { RenderTest.contentsTest(output: URL(fileURLWithPath: args[i + 1])) }
            exit(0)
        }
        if let i = args.firstIndex(of: "--render-test"), args.count > i + 2 {
            RenderTest.run(document: URL(fileURLWithPath: args[i + 1]), output: URL(fileURLWithPath: args[i + 2]))
            exit(0)
        }
    }

    /// The app's ID changed from app.stepguide.StepGuide to com.podfeet.StepGuide before the first
    /// release. Copy settings saved under the old ID (shortcut, styles, presets, export options)
    /// once, without replacing anything already set under the new one.
    private static func carryOverOldSettings() {
        let defaults = UserDefaults.standard
        let doneKey = "carriedOverOldSettings"
        guard !defaults.bool(forKey: doneKey) else { return }
        if let old = defaults.persistentDomain(forName: "app.stepguide.StepGuide") {
            let current = defaults.persistentDomain(forName: Bundle.main.bundleIdentifier ?? "") ?? [:]
            for (key, value) in old where current[key] == nil { defaults.set(value, forKey: key) }
        }
        defaults.set(true, forKey: doneKey)
    }

    var body: some Scene {
        DocumentGroup(newDocument: GuideDocument()) { file in
            DocumentView(document: file.$document, fileURL: file.fileURL)
        }
        .commands { AppCommands() }

        // Opens at launch instead of the system's file window, unless a guide is being opened.
        Window("Welcome to StepGuide", id: WelcomeView.windowID) { WelcomeView() }
            .windowResizability(.contentSize)
            .windowStyle(.hiddenTitleBar)
            .defaultPosition(.center)
            .defaultLaunchBehavior(WelcomeView.showsAtLaunch ? .presented : .suppressed)
            .restorationBehavior(.disabled)
            .commandsRemoved()

        Settings { SettingsView() }

        Window("StepGuide Help", id: "help") { HelpView() }
            .windowStyle(.hiddenTitleBar)
            .defaultSize(width: 820, height: 860)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Development: StepGuide --help-screenshots <folder> makes the help's pictures.
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--help-check"), args.count > i + 1 {
            let out = URL(fileURLWithPath: args[i + 1])
            Task { @MainActor in
                await HelpShots.checkHelp(output: out)
                NSApp.terminate(nil)
            }
            return
        }
        if let i = args.firstIndex(of: "--help-screenshots"), args.count > i + 1 {
            let out = URL(fileURLWithPath: args[i + 1])
            Task { @MainActor in
                await HelpShots.run(output: out)
                NSApp.terminate(nil)
            }
            return
        }
        // Development: StepGuide --tour-check goes through the welcome window and the tour.
        if let i = args.firstIndex(of: "--toolbar-test"), args.count > i + 1 {
            let out = URL(fileURLWithPath: args[i + 1])
            Task { @MainActor in
                await AccessibilityCheck.toolbar(output: out)
                fflush(stdout)
                exit(0)
            }
            return
        }
        if args.contains("--add-image-test") {
            Task { @MainActor in
                await AccessibilityCheck.addImage()
                exit(0)
            }
            return
        }
        if args.contains("--delete-step-test") {
            Task { @MainActor in
                await AccessibilityCheck.deleteStep()
                exit(0)
            }
            return
        }
        if args.contains("--click-test") {
            Task { @MainActor in
                await AccessibilityCheck.clicks(picture: args.last.flatMap { $0.hasSuffix(".png") ? URL(fileURLWithPath: $0) : nil })
                exit(0)
            }
            return
        }
        if args.contains("--tour-check") {
            Task { @MainActor in
                await AccessibilityCheck.tour()
                exit(0)
            }
            return
        }
        // Development: StepGuide --accessibility-order <image> lists the VoiceOver order.
        if let i = args.firstIndex(of: "--accessibility-order"), args.count > i + 1 {
            let image = URL(fileURLWithPath: args[i + 1])
            Task { @MainActor in
                await AccessibilityCheck.run(image: image)
                NSApp.terminate(nil)
            }
            return
        }
        // Development: StepGuide --alt-text-test <image> checks the keys in the alt text box.
        if let i = args.firstIndex(of: "--alt-text-test"), args.count > i + 1 {
            let image = URL(fileURLWithPath: args[i + 1])
            Task { @MainActor in
                await AccessibilityCheck.altText(image: image)
                exit(0)
            }
            return
        }
        HotKeyCenter.shared.onPress = { Task { @MainActor in CaptureRouter.shared.hotKeyPressed() } }
        HotKeyCenter.shared.register()
    }
}

struct AppCommands: Commands {
    @FocusedValue(\.editor) private var editor
    @Environment(\.openWindow) private var openWindow
    @Environment(\.newDocument) private var newDocument
    @AppStorage("hotKeyCharacter") private var hotKeyCharacter = "4"   // Redraws the menu when the shortcut changes.
    private var hotKey: HotKey { _ = hotKeyCharacter; return HotKey.current }

    var body: some Commands {
        CommandGroup(after: .newItem) {
            Button("New Practice Guide") { Tour.openPracticeGuide(newDocument) }
            Divider()
            Button("Capture New Step") { editor?.capture(.interactive, intent: .newStep) }
                .keyboardShortcut(KeyEquivalent(Character(hotKey.character)), modifiers: hotKey.eventModifiers)
                .disabled(editor == nil)
            Button("Capture Full Screen") { editor?.capture(.fullScreen, intent: .newStep) }
                .keyboardShortcut("9", modifiers: [.command, .shift])
                .disabled(editor == nil)
            DelayedCaptureMenu(title: "Capture Full Screen After", editor: editor, intent: .newStep)
                .disabled(editor == nil)
            Button("New Step from Clipboard") { editor?.pasteImage() }
                .keyboardShortcut("v", modifiers: [.command, .shift])
                .disabled(editor == nil)
            Button("New Step from File…") { editor?.importImageFiles() }
                .disabled(editor == nil)
        }

        CommandGroup(replacing: .undoRedo) {
            Button("Undo") { EditorState.undo(editor, redo: false) }
                .keyboardShortcut("z", modifiers: [.command])
            Button("Redo") { EditorState.undo(editor, redo: true) }
                .keyboardShortcut("z", modifiers: [.command, .shift])
        }

        CommandGroup(after: .importExport) {
            Menu("Export") {
                if let editor { ExportMenuItems(editor: editor) }
            }
            .disabled(editor == nil)
        }

        CommandGroup(after: .pasteboard) {
            Divider()
            Button("Copy Step Image") { editor?.copyStepImage() }
                .keyboardShortcut("c", modifiers: [.command, .option])
                .disabled(editor?.currentStep == nil)
        }

        CommandMenu("Step") {
            Button("Add Step") { editor?.addStep() }
                .keyboardShortcut("n", modifiers: [.command, .option])
            Button("Duplicate Step") { editor?.duplicateStep() }
                .keyboardShortcut("d", modifiers: [.command])
            Divider()
            Button("Indent") { editor?.indent(1) }
                .keyboardShortcut("]", modifiers: [.command])
            Button("Outdent") { editor?.indent(-1) }
                .keyboardShortcut("[", modifiers: [.command])
            Button("Move Up") { editor?.moveStep(-1) }
                .keyboardShortcut(.upArrow, modifiers: [.command, .option])
            Button("Move Down") { editor?.moveStep(1) }
                .keyboardShortcut(.downArrow, modifiers: [.command, .option])
            Divider()
            Button("Swap Text and Image Position") { editor?.swapMediaPosition() }
                .disabled(editor?.currentStep == nil)
            Menu("Layout for All Steps") {
                ForEach(MediaPosition.allCases, id: \.self) { p in
                    Button(p.displayName) { editor?.setLayoutForAllSteps(p) }
                }
            }
            .disabled(editor?.doc.guide.steps.isEmpty ?? true)
            Divider()
            Button("Replace Image with New Capture") { editor?.capture(.interactive, intent: .replaceImage) }
            Button("Add Image to Step") { editor?.capture(.interactive, intent: .addImage) }
            Divider()
            Button("Add Annotation at Text…") { editor?.showPlaceAtText = true }
                .keyboardShortcut("f", modifiers: [.command, .option])
            Menu("Arrange Annotation") {
                ForEach(LayerMove.allCases, id: \.self) { move in
                    Button(move.displayName) { editor?.moveSelectedAnnotation(move) }
                }
            }
            .disabled(editor?.canArrangeSelection != true)
            Button("Add List Items for Counters") { editor?.addListItemsForCounters() }
            Button("Draft Alt Text") { editor?.draftAltText() }
            Divider()
            Button("Delete Step") {
                // ⌘⌫ also means "delete to start of line" while typing; keep that working.
                if let text = NSApp.keyWindow?.firstResponder as? NSTextView, text.isEditable {
                    text.deleteToBeginningOfLine(nil)
                } else {
                    editor?.deleteStep()
                }
            }
            .keyboardShortcut(.delete, modifiers: [.command])
            .disabled(editor?.currentStep == nil)
        }

        CommandMenu("Markdown") {
            Button("Bold") { send("mdBold:") }.keyboardShortcut("b")
            Button("Italic") { send("mdItalic:") }.keyboardShortcut("i")
            Button("Code") { send("mdCode:") }.keyboardShortcut("e")
            Button("Link…") { send("mdLink:") }.keyboardShortcut("k")
            Divider()
            Button("Numbered List") { send("mdNumberedList:") }.keyboardShortcut("7", modifiers: [.command, .shift])
            Button("Bulleted List") { send("mdBulletList:") }.keyboardShortcut("7", modifiers: [.command, .option])
            Divider()
            Button(editor?.showPreview == true ? "Edit Markdown" : "Preview Markdown") { editor?.showPreview.toggle() }
                .keyboardShortcut("p", modifiers: [.command, .shift])
        }

        CommandGroup(replacing: .help) {
            Button("StepGuide Help") { openWindow(id: "help") }
            Divider()
            Button("Welcome to StepGuide") { openWindow(id: WelcomeView.windowID) }
            Button("Take the Tour") { Tour.start(newDocument) }
        }

        CommandGroup(after: .sidebar) {
            Button("Toggle Inspector") { editor?.showInspector.toggle() }
                .keyboardShortcut("i", modifiers: [.command, .option])
        }
    }

    private func send(_ selector: String) {
        NSApp.sendAction(Selector(selector), to: nil, from: nil)
    }
}

struct SettingsView: View {
    @AppStorage("globalHotKeyEnabled") private var hotKey = true
    @AppStorage("hideDuringCapture") private var hide = true
    @AppStorage("includeCursor") private var cursor = false
    @AppStorage("captureStartsInWindowMode") private var startInWindow = false
    @AppStorage("activateAfterCapture") private var activateAfter = true
    @AppStorage("editorFontSize") private var fontSize = 14.0
    @AppStorage("autoAltText") private var autoAltText = true
    @AppStorage(WelcomeView.showKey) private var showWelcome = true

    var body: some View {
        Form {
            Section("Capture") {
                Toggle("Capture from any app with the shortcut", isOn: $hotKey)
                    .onChange(of: hotKey) { HotKeyCenter.shared.register() }
                HotKeyRecorder()
                    .disabled(!hotKey)
                Picker("Captures start by choosing", selection: $startInWindow) {
                    Text("An area (drag)").tag(false)
                    Text("A window (click)").tag(true)
                }
                Text("While choosing, press Space to switch between area and window, as in macOS's own screenshots.")
                    .font(.caption).foregroundStyle(.secondary)
                Toggle("Hide this app while capturing", isOn: $hide)
                Toggle("Bring this app forward after each capture", isOn: $activateAfter)
                Toggle("Include the pointer in full-screen and delayed captures", isOn: $cursor)
                Toggle("Draft alt text for new screenshots", isOn: $autoAltText)
            }
            Section("Export") {
                ExportSettingsControls()
            }
            HeaderFooterControls(sectionPrefix: "PDF ")
            Section("Editor") {
                Picker("Text size", selection: $fontSize) {
                    Text("Small").tag(13.0)
                    Text("Medium").tag(14.0)
                    Text("Large").tag(17.0)
                    Text("Extra Large").tag(21.0)
                }
            }
            Section("Welcome") {
                Toggle("Show the welcome window when StepGuide opens", isOn: $showWelcome)
            }
            Section("Style Defaults") {
                ForEach(AnnotationKind.allCases) { kind in
                    LabeledContent(kind.displayName) {
                        Button("Reset") { PresetStore.shared.resetDefault(for: kind) }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
    }
}
