import SwiftUI

struct DocumentView: View {
    @Binding var document: GuideDocument
    let fileURL: URL?
    @State private var editor: EditorState

    @MainActor init(document: Binding<GuideDocument>, fileURL: URL?, editor: EditorState? = nil) {
        _document = document
        self.fileURL = fileURL
        _editor = State(initialValue: editor ?? EditorState())
    }
    @State private var toolKeyMonitor: Any?
    @Environment(\.controlActiveState) private var activeState

    var body: some View {
        let _ = editor.attach($document, fileURL: fileURL)
        NavigationSplitView(columnVisibility: $editor.sidebar) {
            StepSidebar(editor: editor)
                .navigationSplitViewColumnWidth(min: 200, ideal: 250, max: 380)
        } detail: {
            Group {
                if let id = editor.selectedStepID, id != EditorState.overviewID, let binding = editor.stepBinding(id) {
                    StepEditorView(step: binding, editor: editor)
                } else {
                    OverviewView(editor: editor)
                }
            }
            .inspector(isPresented: $editor.showInspector) {
                InspectorView(editor: editor)
                    .tourStop(.inspector, editor, edge: .leading, anchor: .point(UnitPoint(x: 0, y: 0.2)))
                    .inspectorColumnWidth(min: 270, ideal: 290, max: 380)
            }
            .frame(minWidth: editor.sidebar == .detailOnly ? ToolbarFit.narrowest + ToolbarFit.windowButtons : ToolbarFit.narrowest)
            // The toolbar's buttons are above this column, beside the sidebar. Without a sidebar, the
            // window's own buttons take some of the room.
            .onGeometryChange(for: CGFloat.self) {
                let f = $0.frame(in: .global)
                return f.maxX - max(f.minX, ToolbarFit.windowButtons)
            } action: { editor.toolbarSpace = $0; ToolbarFit.fit(editor) }
            .onChange(of: editor.currentStep == nil) { ToolbarFit.fit(editor) }
        }
        .toolbar { toolbarContent }
        .sheet(isPresented: $editor.showPlaceAtText) { PlaceAtTextSheet(editor: editor) }
        .focusedSceneValue(\.editor, editor)
        .background(WindowReader { [editor] w in
            editor.window = w
            if let w {
                WindowSizer.attach(w)
                WelcomeView.close()
            }
        })
        .onAppear {
            installToolKeyMonitor()
            CaptureRouter.shared.activeEditor = editor
            ActivityLog.event("window opened", editor)
            ActivityLog.compare(editor, "at opening")
            if document.guide.steps.isEmpty { editor.selectedStepID = EditorState.overviewID }
            if let id = Tour.pendingStepID, id == document.guide.steps.first?.id {
                Tour.pendingStepID = nil
                // Once the window has its toolbar and final size.
                Task {
                    try? await Task.sleep(for: .milliseconds(700))
                    editor.showTour(.capture)
                }
            }
        }
        .onDisappear {
            ActivityLog.event("window closed", editor)
            if let toolKeyMonitor { NSEvent.removeMonitor(toolKeyMonitor) }
            toolKeyMonitor = nil
        }
        .onChange(of: fileURL) { editor.fileURL = fileURL; ActivityLog.event("file name or place changed (saved)", editor) }
        .onChange(of: document.guide) { editor.documentDidChange(); ActivityLog.compare(editor, "document changed") }
        .onChange(of: document.images.count) { editor.documentDidChange() }
        .onChange(of: activeState) {
            if activeState == .key {
                if CaptureRouter.shared.activeEditor !== editor { ActivityLog.event("another window's editor is now in use", editor) }
                CaptureRouter.shared.activeEditor = editor
            }
        }
    }

    /// Tool keys (V A R O H T N B S M C, and 1 to 9 for a spotlight) work anywhere in the window, not only once the canvas has
    /// focus, so a tool can be chosen without clicking the image (which would draw with the old
    /// tool). Typing in a text field is left alone.
    private func installToolKeyMonitor() {
        guard toolKeyMonitor == nil else { return }
        toolKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [editor] event in
            // The window is read through the editor (a class); a captured @State would be stale.
            guard let w = editor.window, event.window === w, w.attachedSheet == nil,
                  event.modifierFlags.intersection([.command, .control, .option]).isEmpty,
                  !(w.firstResponder is NSText),
                  !(editor.currentStep?.canvas.images.isEmpty ?? true),
                  let ch = event.charactersIgnoringModifiers?.lowercased().first
            else { return event }
            return editor.pressedKey(ch) ? nil : event
        }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItemGroup(placement: .navigation) {
            Menu {
                CaptureMenuItems(editor: editor)
            } label: {
                Label("Capture", systemImage: "camera")
            } primaryAction: {
                editor.capture(.interactive, intent: .newStep)
            }
            // The toolbar keeps the menu it first made, with the items for a step greyed out. A new identity
            // makes it start over.
            .id(editor.currentStep == nil)
            .accessibilityLabel("Capture")
            .tourStop(.capture, editor, edge: .bottom)
            .help("Capture a screenshot as a new step (\(HotKey.current.display)). Drag out an area, or press Space and click a window. Click the arrow beside it for more, such as adding an image to this step or waiting a few seconds.")
        }

        // The Overview has no image to annotate, so the annotation tools show only on steps.
        if editor.currentStep != nil {
            ToolbarItem(placement: .principal) {
                ToolPicker(editor: editor)
                .tourStop(.tools, editor, edge: .bottom)
            }
        }

        ToolbarItemGroup(placement: .primaryAction) {
            if editor.currentStep != nil {
                Button { editor.showPlaceAtText = true } label: {
                    Label("Add at Text", systemImage: "text.viewfinder")
                }
                .help("Add an annotation next to text found in the screenshot")
                .disabled(editor.currentStep?.canvas.images.isEmpty ?? true)
            }

            Menu {
                ExportMenuItems(editor: editor)
            } label: {
                // The icon is named too: the toolbar otherwise reads this symbol's own name, "Share".
                Label { Text("Export") } icon: {
                    Image(systemName: "square.and.arrow.up").accessibilityLabel("Export")
                }
            }
            .id(editor.currentStep == nil)   // For Copy Step Image, as with the Capture menu.
            .help("Export the guide")
            .tourStop(.export, editor, edge: .bottom)

            Button { editor.showInspector.toggle() } label: {
                Label("Inspector", systemImage: "sidebar.right")
            }
            .help("Show or hide the inspector (⌥⌘I)")
        }
    }
}

/// Keeps every button in the toolbar. When a toolbar runs out of room, macOS moves whole items out of
/// it, starting with Export and the inspector's. So before that happens the title goes, and then the
/// tools shrink to as many as fit.
@MainActor
enum ToolbarFit {
    /// What everything but the tools needs, with and without the title, and what each tool needs.
    /// Measured in macOS 27; `settle` corrects them if they're wrong.
    private static let withTitle: CGFloat = 440, withoutTitle: CGFloat = 330, chevron: CGFloat = 42
    static let each: CGFloat = 40
    /// The title shows only when every tool fits beside it, so a wider window never shows fewer tools.
    static var titleNeeds: CGFloat { withTitle + CGFloat(Tool.allCases.count) * each + 6 }
    /// The close, minimize, zoom and sidebar buttons, when there's no sidebar for them to be over.
    nonisolated static let windowButtons: CGFloat = 160
    /// Room for one tool, the chevron and every other button.
    static let narrowest: CGFloat = 420

    static func toolsShown(in space: CGFloat) -> Int {
        let all = Tool.allCases.count
        let room = space - (space < titleNeeds ? withoutTitle : withTitle)
        if room >= CGFloat(all) * each + 6 { return all }
        return max(1, min(all - 2, Int((room - chevron) / each)))
    }

    static func fit(_ editor: EditorState) {
        guard editor.toolbarSpace > 0 else { return }
        let before = editor.toolsShown
        editor.toolsShown = toolsShown(in: editor.toolbarSpace)
        editor.window?.titleVisibility = title(editor)
        if editor.toolsShown != before { Task { place(editor) } }
        editor.toolbarSettling?.cancel()
        editor.toolbarSettling = Task { await settle(editor) }
    }

    /// macOS doesn't move the tools when their width changes: they'd grow over the camera button. This
    /// tells it that they have a new width.
    private static func place(_ editor: EditorState) {
        guard let tools = editor.window?.toolbar?.items.first(where: { $0.label == "Tool" })?.view else { return }
        tools.invalidateIntrinsicContentSize()
        tools.superview?.invalidateIntrinsicContentSize()
    }

    private static func title(_ editor: EditorState) -> NSWindow.TitleVisibility {
        editor.toolbarSpace < titleNeeds ? .hidden : .visible
    }

    /// StepGuide's own buttons that macOS has moved out of the toolbar.
    static func missing(_ window: NSWindow) -> [NSToolbarItem] {
        guard let bar = window.toolbar else { return [] }
        let visible = bar.visibleItems ?? []
        return bar.items.filter { item in
            let id = item.itemIdentifier.rawValue
            return !id.hasPrefix("NSToolbar") && !id.hasPrefix("com.apple.") && !visible.contains { $0 === item }
        }
    }

    /// After a sudden change, such as showing the sidebar, macOS may already have moved buttons out,
    /// and it doesn't put them back when the tools shrink. Changing the title makes it look again.
    private static func settle(_ editor: EditorState) async {
        for _ in 0..<6 {
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled, let window = editor.window, window.isVisible else { return }
            window.titleVisibility = title(editor)
            place(editor)
            guard !missing(window).isEmpty else { return }
            window.titleVisibility = title(editor) == .hidden ? .visible : .hidden
            window.titleVisibility = title(editor)   // At once, so nothing blinks.
            try? await Task.sleep(for: .milliseconds(60))
            guard !Task.isCancelled else { return }
            if !missing(window).isEmpty { editor.toolsShown = max(1, editor.toolsShown - 1) }
        }
    }
}

/// The annotation tools. In a narrow window the last ones move into a menu under a chevron, so that
/// macOS doesn't drop the Export and Inspector buttons from the toolbar to make room.
struct ToolPicker: View {
    @Bindable var editor: EditorState

    /// The first `count` tools. If the one in use isn't among them, it takes the last place, so
    /// it's always in view and highlighted.
    static func shown(_ count: Int, using tool: Tool) -> [Tool] {
        let first = Array(Tool.allCases.prefix(count))
        return first.contains(tool) ? first : first.dropLast() + [tool]
    }

    var body: some View {
        let shown = Self.shown(editor.toolsShown, using: editor.tool), rest = Tool.allCases.filter { !shown.contains($0) }
        HStack(spacing: 0) {
            Picker("Tool", selection: $editor.tool) {
                ForEach(shown) { tool in
                    Label(tool.label, systemImage: tool.symbol).help(name(tool)).tag(tool)
                }
            }
            .pickerStyle(.segmented)
            .labelStyle(.iconOnly)
            // Without a set width, the toolbar can keep a width it measured too early when tools come
            // back, and draw them over the camera button.
            .frame(width: CGFloat(shown.count) * ToolbarFit.each + 4)
            .accessibilityLabel("Annotation tools")
            if !rest.isEmpty {
                Menu {
                    ForEach(rest) { tool in
                        Button(name(tool), systemImage: tool.symbol) { editor.tool = tool }
                    }
                } label: {
                    Image(systemName: "chevron.right.2")
                }
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel("More annotation tools")
                .help("More annotation tools")
            }
        }
        .disabled(editor.currentStep?.canvas.images.isEmpty ?? true)
    }

    private func name(_ tool: Tool) -> String { "\(tool.label) (\(String(tool.key).uppercased()))" }
}

/// The menu beside the camera.
struct CaptureMenuItems: View {
    let editor: EditorState
    var body: some View {
        Button("Capture Area") { editor.capture(.area, intent: .newStep) }
        Button("Capture Window") { editor.capture(.window, intent: .newStep) }
        Button("Capture Full Screen") { editor.capture(.fullScreen, intent: .newStep) }
        DelayedCaptureMenu(title: "Capture Full Screen After", editor: editor, intent: .newStep)
        Divider()
        StepImageMenus(editor: editor)
        Divider()
        Button("New Step from Clipboard") { editor.pasteImage() }
        Button("New Step from File…") { editor.importImageFiles() }
        Button("New Step Without Image") { editor.addStep() }
    }
}

/// The ways to change the selected step's picture, beside the camera and in the Step menu. They're
/// submenus, each with its own delays, so the main menu stays short.
struct StepImageMenus: View {
    let editor: EditorState?

    var body: some View {
        Menu("Add Image to This Step") {
            captures(.addImage)
            Divider()
            Button("From Clipboard") { editor?.pasteImage(intent: .addImage) }
            Button("From File…") { editor?.importImageFiles(intent: .addImage) }
        }
        .disabled(editor?.currentStep == nil)
        Menu("Replace This Step's Image") { captures(.replaceImage) }
            .disabled(editor?.currentStep == nil)
    }

    @ViewBuilder
    private func captures(_ intent: CaptureIntent) -> some View {
        Button("Capture Area or Window") { editor?.capture(.interactive, intent: intent) }
        Divider()
        ForEach(DelayedCaptureMenu.delays, id: \.self) { seconds in
            Button("Capture Full Screen After \(seconds) Seconds") { editor?.capture(.fullScreen, intent: intent, delay: seconds) }
        }
    }
}

/// Takes one picture of the whole screen after a countdown, so there's time to open a menu.
struct DelayedCaptureMenu: View {
    static let delays = [2, 4, 6, 8]
    let title: String
    let editor: EditorState?
    let intent: CaptureIntent

    var body: some View {
        Menu(title) {
            ForEach(Self.delays, id: \.self) { seconds in
                Button("\(seconds) Seconds") { editor?.capture(.fullScreen, intent: intent, delay: seconds) }
            }
        }
    }
}

struct ExportMenuItems: View {
    let editor: EditorState
    var body: some View {
        Button("Preview PDF…") { ExportPreview.show(.pdf, editor: editor) }
            .help("See the PDF, change its page settings, then save it")
        Button("Preview HTML…") { ExportPreview.show(.html, editor: editor) }
        Divider()
        Button("Export as PDF…") { Exporter.run(.pdf, editor: editor) }
        Button("Export as HTML Folder…") { Exporter.run(.htmlFolder, editor: editor) }
            .help("index.html and an images folder: small and easy to edit or post, for example to WordPress")
        Button("Export as Single HTML File…") { Exporter.run(.html, editor: editor) }
            .help("One file with the images inside it, easy to send but large")
        Button("Export as Markdown…") { Exporter.run(.markdown, editor: editor) }
        Button("Copy to Clipboard") { ClipboardExport.run(editor: editor) }
            .help("Copy the whole guide with its pictures, to paste into an email or a document")
        Divider()
        Button("Copy Step Image") { editor.copyStepImage() }.disabled(editor.currentStep == nil)
        Button("Save Step Image…") { editor.saveStepImage() }.disabled(editor.currentStep == nil)
    }
}

// MARK: - Sidebar

struct StepSidebar: View {
    @Bindable var editor: EditorState

    var body: some View {
        let guide = editor.doc.guide
        let numbers = guide.numberLabels()
        List(selection: Binding(get: { editor.selectedStepID }, set: { editor.select(step: $0) })) {
            Label(guide.subject.isEmpty ? "Overview" : guide.subject, systemImage: "doc.richtext")
                .tag(EditorState.overviewID)
                .accessibilityLabel("Overview: \(guide.subject.isEmpty ? "untitled guide" : guide.subject)")

            Section("Steps") {
                ForEach(guide.steps) { step in
                    let number = guide.autoNumber ? numbers[step.id] : nil
                    StepRow(step: step, number: number)
                        .tag(step.id)
                        // Typing in the list jumps to a step by its title, not its number, so a
                        // stray digit doesn't move you to another step.
                        .typeSelectEquivalent(step.title)
                        // No tap gesture here: one on a List row competes with the list's own
                        // click handling, and clicks stop selecting steps reliably. The
                        // inspector's "Back to Step Settings" button deselects instead.
                        .contextMenu {
                            Button("Indent") { editor.select(step: step.id); editor.indent(1) }
                            Button("Outdent") { editor.select(step: step.id); editor.indent(-1) }
                            Button("Duplicate") { editor.select(step: step.id); editor.duplicateStep() }
                            Divider()
                            Button("Delete Step", role: .destructive) { editor.deleteStep(step.id) }
                        }
                        .accessibilityActions {
                            Button("Indent") { editor.select(step: step.id); editor.indent(1) }
                            Button("Outdent") { editor.select(step: step.id); editor.indent(-1) }
                            Button("Move up") { editor.select(step: step.id); editor.moveStep(-1) }
                            Button("Move down") { editor.select(step: step.id); editor.moveStep(1) }
                            Button("Delete") { editor.deleteStep(step.id) }
                        }
                }
                .onMove { editor.moveSteps(from: $0, to: $1) }
                .onDelete { idx in idx.map { guide.steps[$0].id }.forEach { editor.deleteStep($0) } }
            }
        }
        .listStyle(.sidebar)
        // VoiceOver reads the list (Overview, Steps) before "No Steps Yet", as it's laid out.
        .accessibilitySortPriority(1)
        .overlay {
            if guide.steps.isEmpty {
                // Built by hand rather than with ContentUnavailableView, whose text and
                // side-by-side buttons get clipped in a narrow sidebar.
                VStack(spacing: 10) {
                    Image(systemName: "camera.viewfinder")
                        .font(.system(size: 32))
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    Text("No Steps Yet")
                        .font(.headline)
                    Text("Press \(HotKey.current.display) in any app to capture a screenshot as a step.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                    VStack(spacing: 6) {
                        Button { editor.capture(.interactive, intent: .newStep) } label: {
                            Text("Capture").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        Button { editor.addStep() } label: {
                            Text("Add Step Without Image").frame(maxWidth: .infinity)
                        }
                    }
                    .controlSize(.regular)
                    .padding(.top, 4)
                }
                .padding(.horizontal, 16)
                .frame(maxWidth: 240)
                .padding(.top, 80)
                .frame(maxHeight: .infinity, alignment: .top)
            }
        }
        // The list itself can't show a bubble, so the tour points from a spot beside its first steps.
        .overlay(alignment: .topTrailing) {
            Color.clear.frame(width: 2, height: 90).padding(.trailing, 6)
                .tourStop(.steps, editor, edge: .trailing)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .safeAreaInset(edge: .bottom) {
            HStack {
                Button { editor.addStep() } label: { Image(systemName: "plus") }
                    .help("Add a step without an image").accessibilityLabel("Add step")
                Button { editor.deleteStep() } label: { Image(systemName: "minus") }
                    .help("Delete the selected step (⌘⌫). Edit ▸ Undo brings it back.").accessibilityLabel("Delete step")
                    .disabled(editor.currentStep == nil)
                Spacer()
                Button { editor.indent(-1) } label: { Image(systemName: "decrease.indent") }
                    .help("Outdent (⌘[)").accessibilityLabel("Outdent step")
                Button { editor.indent(1) } label: { Image(systemName: "increase.indent") }
                    .help("Indent (⌘])").accessibilityLabel("Indent step")
            }
            .buttonStyle(.borderless)
            .padding(8)
            .disabled(editor.doc.guide.steps.isEmpty && false)
        }
    }
}

struct StepRow: View {
    let step: Step
    let number: String?

    var body: some View {
        HStack(spacing: 6) {
            if let number {
                Text(Guide.displayNumber(number))
                    .font(.callout.monospacedDigit().weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 22, alignment: .leading)
            }
            Text(step.title.isEmpty ? "Untitled step" : step.title)
                // One line: a row whose height depends on the sidebar's width can send the
                // list into an endless layout loop while the window is resized.
                .lineLimit(1)
                .truncationMode(.tail)
                .foregroundStyle(step.title.isEmpty ? .secondary : .primary)
            Spacer(minLength: 0)
            if step.isMissingAltText {
                Image(systemName: "exclamationmark.circle")
                    .foregroundStyle(.orange)
                    .accessibilityHidden(true)
            }
        }
        .padding(.leading, CGFloat(step.level) * 16)
        .contentShape(Rectangle())
        .help(step.isMissingAltText ? "\(step.title.isEmpty ? "Untitled step" : step.title) — this step's image has no alt text. Add it in the Alt Text field under the image."
              : (step.title.isEmpty ? "Untitled step" : step.title))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([number.map { "Step \($0)" }, step.title.isEmpty ? "Untitled" : step.title].compactMap { $0 }.joined(separator: ", "))
        .accessibilityValue([
            "level \(step.level + 1)",
            step.canvas.images.isEmpty ? "no image" : "\(step.canvas.annotations.count) annotations",
            step.isMissingAltText ? "missing alt text" : nil,
        ].compactMap { $0 }.joined(separator: ", "))
    }
}

// MARK: - Overview (document title and description)

struct OverviewView: View {
    @Bindable var editor: EditorState
    @AppStorage("editorFontSize") private var fontSize = 14.0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                TextField("Guide title", text: editor.guideText(\.subject), axis: .vertical)
                    .font(.system(size: 28, weight: .bold))
                    .textFieldStyle(.plain)
                    .accessibilityLabel("Guide title")
                Text("Description").font(.headline).foregroundStyle(.secondary).accessibilityAddTraits(.isHeader)
                MarkdownEditor(text: editor.guideText(\.summary), fontSize: fontSize,
                               accessibilityLabel: "Guide description, Markdown",
                               placeholder: "What does this guide help someone do?")
                    .padding(6)
                    .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8))
                Toggle("Number steps automatically", isOn: editor.document.guide.autoNumber)
                Divider()
                let numbers = editor.doc.guide.numberLabels()
                Text("\(editor.doc.guide.steps.count) steps").font(.headline).foregroundStyle(.secondary).accessibilityAddTraits(.isHeader)
                ForEach(editor.doc.guide.steps) { step in
                    Button {
                        editor.select(step: step.id)
                    } label: {
                        StepRow(step: step, number: editor.doc.guide.autoNumber ? numbers[step.id] : nil)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(28)
            .frame(maxWidth: 760, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle(editor.doc.guide.subject.isEmpty ? "Overview" : editor.doc.guide.subject)
    }
}

// MARK: - Step editor

struct StepEditorView: View {
    @Binding var step: Step
    @Bindable var editor: EditorState
    @AppStorage("editorFontSize") private var fontSize = 14.0
    @State private var dropTargeted = false

    var body: some View {
        let numbers = editor.doc.guide.numberLabels()
        GeometryReader { geo in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        if editor.doc.guide.autoNumber, let n = numbers[step.id] {
                            Text(Guide.displayNumber(n)).font(.system(size: 22, weight: .bold)).monospacedDigit().foregroundStyle(.secondary)
                                .accessibilityHidden(true)
                        }
                        TextField("Step title", text: $step.title, axis: .vertical)
                            .font(.system(size: 22, weight: .bold))
                            .textFieldStyle(.plain)
                            .accessibilityLabel(numbers[step.id].map { "Step \($0) title" } ?? "Step title")
                    }
                    if step.mediaPosition == .textAbove {
                        textSection
                        canvasSection(width: geo.size.width - 56)
                    } else {
                        canvasSection(width: geo.size.width - 56)
                        textSection
                    }
                }
                .padding(28)
            }
        }
        .navigationTitle(step.title.isEmpty ? "Untitled step" : step.title)
    }

    private var textSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Instructions").font(.headline).foregroundStyle(.secondary).accessibilityAddTraits(.isHeader)
                    .tourStop(.instructions, editor, edge: .bottom)
                Spacer()
                Picker("View", selection: $editor.showPreview) {
                    Text("Edit").tag(false)
                    Text("Preview").tag(true)
                }
                .pickerStyle(.segmented)
                .fixedSize()
                .accessibilityLabel("Text view mode")
            }
            if editor.showPreview {
                MarkdownPreview(markdown: step.text, fontSize: fontSize)
                    .padding(10)
                    .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8))
            } else {
                MarkdownEditor(text: $step.text, fontSize: fontSize, accessibilityLabel: "Step instructions, Markdown")
                    .padding(6)
                    .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8))
            }
        }
    }

    @ViewBuilder
    private func canvasSection(width: CGFloat) -> some View {
        if step.canvas.images.isEmpty {
            HStack(spacing: 12) {
                Button { editor.capture(.interactive, intent: .addImage) } label: { Label("Capture Image", systemImage: "camera") }
                    .accessibilitySortPriority(3)
                Button { editor.pasteImage(intent: .addImage) } label: { Label("Paste Image", systemImage: "doc.on.clipboard") }
                    .accessibilitySortPriority(2)
                Button { editor.importImageFiles(intent: .addImage) } label: { Label("Choose File…", systemImage: "photo") }
                    .accessibilitySortPriority(1)
            }
            // Without this, VoiceOver sorts the buttons by their slightly different heights.
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Add an image")
            .frame(maxWidth: .infinity, minHeight: 120)
            .overlay(alignment: .bottom) {
                Text("or drag an image here from Finder").font(.caption).foregroundStyle(.secondary).padding(.bottom, 12)
            }
            .background(RoundedRectangle(cornerRadius: 10)
                .strokeBorder(dropTargeted ? Color.accentColor : .secondary.opacity(0.4),
                              style: StrokeStyle(lineWidth: dropTargeted ? 2 : 1, dash: [6, 4])))
            .dropDestination(for: URL.self) { urls, _ in
                editor.importImages(urls, intent: .addImage)
            } isTargeted: { dropTargeted = $0 }
        } else {
            VStack(alignment: .leading, spacing: 6) {
                CanvasView(step: step, editor: editor, availableWidth: max(200, width))
                    // An image dragged in from Finder is added to the step, like Add Image.
                    .dropDestination(for: URL.self) { urls, _ in
                        editor.importImages(urls, intent: .addImage)
                    } isTargeted: { dropTargeted = $0 }
                    .overlay {
                        if dropTargeted { RoundedRectangle(cornerRadius: 4).strokeBorder(Color.accentColor, lineWidth: 3) }
                    }
                // In a narrow window the counters' button goes on a line of its own.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 14) { imageButtons; Spacer(minLength: 0); countersButton }
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 14) { imageButtons }
                        countersButton
                    }
                }
                .lineLimit(1)
                .buttonStyle(.borderless)
                .font(.callout)
                AltTextField(step: $step, editor: editor)
            }
        }
    }

    @ViewBuilder
    private var imageButtons: some View {
        Button { editor.capture(.interactive, intent: .addImage) } label: { Label("Add Image to This Step", systemImage: "plus.viewfinder") }
            .help("Capture another image into this step. The menu beside the camera has more ways, such as after a delay.")
        Button { editor.copyStepImage() } label: { Label("Copy Image", systemImage: "doc.on.doc") }
            .help("Copy the annotated image to the clipboard")
    }

    @ViewBuilder
    private var countersButton: some View {
        if step.canvas.annotations.contains(where: { $0.kind == .counter }) {
            Button { editor.addListItemsForCounters() } label: { Label("List Items for Counters", systemImage: "list.number") }
                .help("Add numbered list items to the text so each counter has an instruction")
        }
    }
}

/// Alt text for the step's image, shown right under the canvas so it's easy to find.
struct AltTextField: View {
    @Binding var step: Step
    let editor: EditorState

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Label("Alt Text", systemImage: step.isMissingAltText ? "exclamationmark.circle" : "text.below.photo")
                    .font(.headline)
                    .foregroundStyle(step.isMissingAltText ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
                    // A heading, so VoiceOver's heading navigation finds the alt text.
                    .accessibilityLabel("Alt Text")
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button(step.altText.isBlank ? "Draft from Screenshot" : "Redraft from Screenshot") { editor.draftAltText() }
                    .buttonStyle(.borderless)
                    .font(.callout)
                    .help("Write a description from the title and the text found in the screenshot")
            }
            // Grows with its text, so a long description is shown in full.
            MarkdownEditor(text: $step.altText, fontSize: 13, accessibilityLabel: "Alt text",
                           placeholder: "Describe the image for people who can't see it",
                           markdown: false,
                           accessibilityHelp: "Read aloud by screen readers in HTML and Markdown exports")
                .frame(minHeight: 44)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color(nsColor: .separatorColor)))
            if step.isMissingAltText {
                Text("Missing. Screen readers read alt text aloud in HTML and Markdown exports.")
                    .font(.caption).foregroundStyle(.orange)
            }
        }
        .padding(.top, 6)
    }
}

/// Reports the window a view is in.
struct WindowReader: NSViewRepresentable {
    let onChange: (NSWindow?) -> Void
    func makeNSView(context: Context) -> NSView { Reader(onChange: onChange) }
    func updateNSView(_ nsView: NSView, context: Context) {}
    private final class Reader: NSView {
        let onChange: (NSWindow?) -> Void
        init(onChange: @escaping (NSWindow?) -> Void) { self.onChange = onChange; super.init(frame: .zero) }
        required init?(coder: NSCoder) { fatalError() }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            let w = window
            DispatchQueue.main.async { self.onChange(w) }
        }
    }
}

/// Opens document windows at the size the last one was resized to (or most of the screen the
/// first time) and remembers each new size the user drags a window to.
enum WindowSizer {
    private static let key = "documentWindowSize"
    private static var sized = Set<ObjectIdentifier>()

    @MainActor static func attach(_ w: NSWindow) {
        let id = ObjectIdentifier(w)
        guard !sized.contains(id) else { return }
        sized.insert(id)
        guard let screen = w.screen ?? NSScreen.main else { return }
        let visible = screen.visibleFrame
        var size: NSSize
        if let saved = UserDefaults.standard.string(forKey: key) {
            size = NSSizeFromString(saved)
        } else {
            size = NSSize(width: visible.width * 0.85, height: visible.height * 0.9)
        }
        size.width = min(max(size.width, 800), visible.width)
        size.height = min(max(size.height, 560), visible.height)
        var frame = w.frame
        frame.origin.y += frame.height - size.height   // Keep the top edge where it was.
        frame.size = size
        // Keep the window on screen.
        frame.origin.x = min(max(frame.origin.x, visible.minX), visible.maxX - size.width)
        frame.origin.y = min(max(frame.origin.y, visible.minY), visible.maxY - size.height)
        w.setFrame(frame, display: true)

        NotificationCenter.default.addObserver(forName: NSWindow.didEndLiveResizeNotification, object: w, queue: .main) { n in
            guard let w = n.object as? NSWindow else { return }
            UserDefaults.standard.set(NSStringFromSize(w.frame.size), forKey: key)
        }
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: w, queue: .main) { _ in
            sized.remove(id)
        }
    }
}
