import SwiftUI

struct InspectorView: View {
    @Bindable var editor: EditorState

    var body: some View {
        Form {
            if editor.currentStep != nil, editor.selectedAnnotation == nil, let kind = editor.tool.kind {
                NewAnnotationStyleSection(kind: kind, editor: editor)
            }
            if editor.currentStep != nil, editor.tool == .crop {
                Section {
                    Label(editor.selectedImageID != nil && (editor.currentStep?.canvas.images.count ?? 0) > 1
                          ? "Drag across the selected image to crop just that image."
                          : "Drag to crop the whole canvas. To crop one image, select it first.",
                          systemImage: "crop")
                        .foregroundStyle(.secondary)
                } header: { Text("Crop") }
            }
            if editor.currentStep != nil, editor.selectedAnnotation != nil || editor.selectedImageID != nil {
                Section {
                    Button { editor.clearCanvasSelection() } label: {
                        Label("Back to Step Settings", systemImage: "chevron.backward")
                    }
                    .help("Deselect, and show this step's settings. Esc on the canvas, or clicking the step in the list, does the same.")
                }
            }
            if let a = editor.selectedAnnotation {
                AnnotationInspector(annotation: a, editor: editor)
            } else if let step = editor.currentStep, let img = step.canvas.images.first(where: { $0.id == editor.selectedImageID }) {
                ImageInspector(image: img, editor: editor)
            } else if let step = editor.currentStep {
                StepInspector(step: step, editor: editor)
            } else {
                DocumentInspector(editor: editor)
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Helpers

private func colorBinding(_ get: @escaping () -> RGBA, _ set: @escaping (RGBA) -> Void) -> Binding<Color> {
    Binding(get: { get().color }, set: { set(RGBA($0)) })
}

struct LabeledSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var body: some View {
        LabeledContent(title) {
            HStack {
                Slider(value: $value, in: range).accessibilityLabel(title)
                    .accessibilityValue("\(Int(value))")
                Text("\(Int(value))").monospacedDigit().frame(width: 28, alignment: .trailing).accessibilityHidden(true)
            }
        }
    }
}

/// How much a magnifier enlarges, in quarter steps.
struct MagnificationSlider: View {
    @Binding var value: Double
    var body: some View {
        LabeledContent("Magnification") {
            HStack {
                Slider(value: $value, in: AnnotationStyle.magnifications, step: 0.25) { Text("Magnification") }
                    .labelsHidden()
                    .accessibilityValue("\(value.formatted()) times")
                Text("\(value.formatted())×").monospacedDigit().frame(width: 42, alignment: .trailing).accessibilityHidden(true)
            }
        }
    }
}

// MARK: - Annotation

struct AnnotationInspector: View {
    let annotation: Annotation
    @Bindable var editor: EditorState
    @FocusState private var textFocused: Bool
    @State private var presetName = ""
    @State private var askingPresetName = false

    private var presets: PresetStore { PresetStore.shared }

    private func binding<T>(_ kp: WritableKeyPath<Annotation, T>) -> Binding<T> {
        let id = annotation.id
        return Binding(
            get: { editor.currentStep?.canvas.annotations.first { $0.id == id }?[keyPath: kp] ?? annotation[keyPath: kp] },
            set: { v in
                editor.updateAnnotation(id) { $0[keyPath: kp] = v }
                // The next annotation of this kind looks like the last one styled.
                if let updated = editor.currentStep?.canvas.annotations.first(where: { $0.id == id }) {
                    PresetStore.shared.setDefault(updated.style, for: updated.kind)
                }
            })
    }

    var body: some View {
        let a = annotation
        let kind = a.kind
        Section {
            if kind == .text {
                TextField("Text", text: binding(\.text), prompt: Text("Type the annotation's text"), axis: .vertical)
                    .labelsHidden()
                    .lineLimit(2...6)
                    .focused($textFocused)
                    .onAppear { if editor.focusAnnotationText { textFocused = true; editor.focusAnnotationText = false } }
                    .onChange(of: editor.focusAnnotationText) { if editor.focusAnnotationText { textFocused = true; editor.focusAnnotationText = false } }
            }
            if kind == .counter, let step = editor.currentStep {
                LabeledContent("Number", value: step.counterLabel(for: a.id) ?? "")
                HStack {
                    Button("Earlier") { editor.moveCounter(-1) }
                    Button("Later") { editor.moveCounter(1) }
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Move in sequence")
                if let item = step.listItem(forCounter: a.id) {
                    LabeledContent("List item", value: item)
                }
            }
        } header: {
            Label(kind.displayName, systemImage: kind.symbol).accessibilityAddTraits(.isHeader)
        }

        Section("Style") {
            switch kind {
            case .arrow:
                ColorPicker("Color", selection: colorBinding({ binding(\.style.stroke).wrappedValue }, { binding(\.style.stroke).wrappedValue = $0 }))
                Picker("Arrow style", selection: binding(\.style.arrowStyle)) {
                    ForEach(ArrowStyle.allCases, id: \.self) { Text($0.displayName).tag($0) }
                }
                LabeledSlider(title: "Thickness", value: binding(\.style.lineWidth), range: 1...24)
                LabeledSlider(title: "Head size", value: binding(\.style.size), range: 6...60)
                if binding(\.style.arrowStyle).wrappedValue == .standard {
                    Picker("Heads", selection: binding(\.style.arrowHeads)) {
                        ForEach(ArrowHeads.allCases, id: \.self) { Text($0.displayName).tag($0) }
                    }
                }
                Toggle("Shadow", isOn: binding(\.style.shadow))
                if a.style.shadow {
                    LabeledSlider(title: "Shadow size", value: binding(\.style.shadowSize), range: 1...20)
                    Picker("Shadow direction", selection: binding(\.style.shadowDirection)) {
                        ForEach(ShadowDirection.allCases, id: \.self) { Text($0.displayName).tag($0) }
                    }
                }
            case .rectangle, .ellipse:
                ColorPicker("Border", selection: colorBinding({ binding(\.style.stroke).wrappedValue }, { binding(\.style.stroke).wrappedValue = $0 }), supportsOpacity: true)
                LabeledSlider(title: "Thickness", value: binding(\.style.lineWidth), range: 0...20)
                Picker("Line", selection: binding(\.style.lineStyle)) {
                    ForEach(LineStyle.allCases, id: \.self) { Text($0.displayName).tag($0) }
                }
                if kind == .rectangle { LabeledSlider(title: "Corner radius", value: binding(\.style.cornerRadius), range: 0...40) }
                Toggle("Fill", isOn: binding(\.style.filled))
                if a.style.filled {
                    ColorPicker("Fill color", selection: colorBinding({ binding(\.style.fill).wrappedValue }, { binding(\.style.fill).wrappedValue = $0 }), supportsOpacity: true)
                }
                Toggle("Shadow", isOn: binding(\.style.shadow))
                if a.style.shadow {
                    LabeledSlider(title: "Shadow size", value: binding(\.style.shadowSize), range: 1...20)
                    Picker("Shadow direction", selection: binding(\.style.shadowDirection)) {
                        ForEach(ShadowDirection.allCases, id: \.self) { Text($0.displayName).tag($0) }
                    }
                }
            case .highlight:
                ColorPicker("Color", selection: colorBinding({ binding(\.style.fill).wrappedValue }, { binding(\.style.fill).wrappedValue = $0 }), supportsOpacity: true)
            case .text:
                ColorPicker("Text color", selection: colorBinding({ binding(\.style.textColor).wrappedValue }, { binding(\.style.textColor).wrappedValue = $0 }))
                LabeledSlider(title: "Font size", value: binding(\.style.fontSize), range: 9...48)
                Toggle("Background", isOn: binding(\.style.filled))
                if a.style.filled {
                    ColorPicker("Background color", selection: colorBinding({ binding(\.style.fill).wrappedValue }, { binding(\.style.fill).wrappedValue = $0 }), supportsOpacity: true)
                    LabeledSlider(title: "Corner radius", value: binding(\.style.cornerRadius), range: 0...24)
                }
                Toggle("Shadow", isOn: binding(\.style.shadow))
                if a.style.shadow {
                    LabeledSlider(title: "Shadow size", value: binding(\.style.shadowSize), range: 1...20)
                    Picker("Shadow direction", selection: binding(\.style.shadowDirection)) {
                        ForEach(ShadowDirection.allCases, id: \.self) { Text($0.displayName).tag($0) }
                    }
                }
            case .counter:
                ColorPicker("Fill", selection: colorBinding({ binding(\.style.fill).wrappedValue }, { binding(\.style.fill).wrappedValue = $0 }))
                ColorPicker("Number", selection: colorBinding({ binding(\.style.textColor).wrappedValue }, { binding(\.style.textColor).wrappedValue = $0 }))
                ColorPicker("Border", selection: colorBinding({ binding(\.style.stroke).wrappedValue }, { binding(\.style.stroke).wrappedValue = $0 }))
                LabeledSlider(title: "Border width", value: binding(\.style.lineWidth), range: 0...8)
                LabeledSlider(title: "Size", value: binding(\.style.size), range: 8...48)
                LabeledSlider(title: "Font size", value: binding(\.style.fontSize), range: 8...48)
                Toggle("Shadow", isOn: binding(\.style.shadow))
                if a.style.shadow {
                    LabeledSlider(title: "Shadow size", value: binding(\.style.shadowSize), range: 1...20)
                    Picker("Shadow direction", selection: binding(\.style.shadowDirection)) {
                        ForEach(ShadowDirection.allCases, id: \.self) { Text($0.displayName).tag($0) }
                    }
                }
            case .blur:
                LabeledSlider(title: "Block size", value: binding(\.style.size), range: 4...40)
            case .spotlight:
                DimmingSlider(editor: editor)
                SpotlightBorderControls(style: binding(\.style))
                if (editor.currentStep?.canvas.annotations.filter { $0.kind == .spotlight }.count ?? 0) > 1 {
                    Button("Apply This Style to All in Step") { editor.applyStyleToAll(a.style, kind: kind, wholeDocument: false) }
                }
            case .magnifier:
                MagnificationSlider(value: binding(\.style.magnification))
                ColorPicker("Line color", selection: colorBinding({ binding(\.style.stroke).wrappedValue }, { binding(\.style.stroke).wrappedValue = $0 }))
                LabeledSlider(title: "Thickness", value: binding(\.style.lineWidth), range: 0...20)
                Picker("Line", selection: binding(\.style.lineStyle)) {
                    ForEach(LineStyle.allCases, id: \.self) { Text($0.displayName).tag($0) }
                }
                Toggle("Shadow", isOn: binding(\.style.shadow))
                if a.style.shadow {
                    LabeledSlider(title: "Shadow size", value: binding(\.style.shadowSize), range: 1...20)
                    Picker("Shadow direction", selection: binding(\.style.shadowDirection)) {
                        ForEach(ShadowDirection.allCases, id: \.self) { Text($0.displayName).tag($0) }
                    }
                }
            }
        }

        if editor.canArrangeSelection {
            Section("Arrange") {
                HStack {
                    Button("Bring to Front") { editor.moveSelectedAnnotation(.front) }
                    Button("Send to Back") { editor.moveSelectedAnnotation(.back) }
                }
                HStack {
                    Button("Bring Forward") { editor.moveSelectedAnnotation(.forward) }
                    Button("Send Backward") { editor.moveSelectedAnnotation(.backward) }
                }
            }
        }

        // A preset's dimming could differ from the step's other spotlights. Saving one for a magnifier
        // would make version 0.8 lose every preset, since it doesn't know the kind.
        if kind != .spotlight, kind != .magnifier {
            Section("Presets") {
                Menu("Apply Preset") {
                    let list = presets.presets(for: kind)
                    if list.isEmpty { Text("No saved presets") }
                    ForEach(list) { p in
                        Button(p.name) { editor.updateAnnotation(a.id) { $0.style = p.style } }
                    }
                    if !list.isEmpty {
                        Divider()
                        Menu("Apply to All \(kind.displayName)s in Guide") {
                            ForEach(list) { p in
                                Button(p.name) { editor.applyStyleToAll(p.style, kind: kind, wholeDocument: true) }
                            }
                        }
                        Menu("Delete Preset") {
                            ForEach(list) { p in Button(p.name) { presets.remove(p) } }
                        }
                    }
                }
                Button("Save Style as Preset…") { presetName = ""; askingPresetName = true }
                Button("Use This Style for New \(kind.displayName)s") { presets.setDefault(a.style, for: kind); editor.announce("Default saved") }
                Button("Apply This Style to All in Step") { editor.applyStyleToAll(a.style, kind: kind, wholeDocument: false) }
            }
            .alert("Save Preset", isPresented: $askingPresetName) {
                TextField("Name", text: $presetName)
                Button("Save") { if !presetName.isEmpty { presets.add(presetName, kind: kind, style: a.style) } }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Name this \(kind.displayName.lowercased()) style.")
            }
        }

        Section {
            Button("Delete \(kind.displayName)", role: .destructive) { editor.deleteSelection() }
        }
    }
}

// MARK: - Image

struct ImageInspector: View {
    let image: PlacedImage
    @Bindable var editor: EditorState

    private func update(_ body: @escaping (inout PlacedImage) -> Void) {
        let id = image.id
        editor.updateStep { s in
            if let i = s.canvas.images.firstIndex(where: { $0.id == id }) { body(&s.canvas.images[i]) }
            s.canvas.fitContent()
        }
    }

    var body: some View {
        Section("Image") {
            Toggle("Border", isOn: Binding(get: { image.border }, set: { v in update { $0.border = v } }))
            Toggle("Drop shadow", isOn: Binding(get: { image.shadow }, set: { v in update { $0.shadow = v } }))
            let actual = ImageStore.pointSize(of: editor.doc.images[image.imageID] ?? Data())
            let percent = actual.map { Int((image.frame.width / max($0.width, 1) * 100).rounded()) }
            LabeledContent("Shown at", value: percent.map { "\($0)% (\(Int(image.frame.width)) × \(Int(image.frame.height)) points)" }
                           ?? "\(Int(image.frame.width)) × \(Int(image.frame.height)) points")
            Text("Drag a corner handle of the selected image to change how big it appears on the canvas and in exports. Annotations on it keep their places on the picture, and the screenshot keeps its full resolution.")
                .font(.caption).foregroundStyle(.secondary)
        }
        if (editor.currentStep?.canvas.images.count ?? 0) > 1 {
            Section("Arrange") {
                HStack {
                    Button("Bring to Front") { editor.moveSelectedImage(toFront: true) }
                    Button("Send to Back") { editor.moveSelectedImage(toFront: false) }
                }
                Text("Bring to Front also puts the image over arrows, text and other annotations already there. Drag the image to move it; the canvas grows to fit. With the image selected, the Crop tool (C) crops just this image.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        Section {
            Button("Replace with New Capture") { editor.capture(.interactive, intent: .replaceImage) }
            Button("Remove Image", role: .destructive) { editor.removeSelectedImage() }
        }
    }
}

// MARK: - Step

struct StepInspector: View {
    let step: Step
    @Bindable var editor: EditorState

    private func b<T>(_ kp: WritableKeyPath<Step, T>) -> Binding<T> {
        Binding(get: { editor.currentStep?[keyPath: kp] ?? step[keyPath: kp] },
                set: { v in editor.updateStep { $0[keyPath: kp] = v } })
    }

    var body: some View {
        Section("Step") {
            Picker("Layout", selection: b(\.mediaPosition)) {
                ForEach(MediaPosition.allCases, id: \.self) { Text($0.displayName).tag($0) }
            }
            Toggle("Leave out of numbering", isOn: b(\.excludeFromNumbering))
        }
        if !step.canvas.images.isEmpty {
            Section("Counters") {
                Stepper("Start at \(step.counterStyle.label(step.counterStart))", value: b(\.counterStart), in: 1...999)
                Picker("Style", selection: b(\.counterStyle)) {
                    ForEach(CounterStyle.allCases, id: \.self) { Text($0.displayName).tag($0) }
                }
                Button("Add List Items for Counters") { editor.addListItemsForCounters() }
            }
            if step.canvas.images.count > 1 {
                Section("Images") {
                    HStack {
                        Button("Side by Side") { editor.arrangeImages(.sideBySide) }
                        Button("Stacked") { editor.arrangeImages(.stacked) }
                    }
                    Text("Or drag an image anywhere, even over another one.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Section("Canvas") {
                ColorPicker("Background", selection: colorBinding({ b(\.canvas.background).wrappedValue }, { b(\.canvas.background).wrappedValue = $0 }))
                LabeledContent("Size", value: "\(Int(step.canvas.size.width)) × \(Int(step.canvas.size.height))")
                HStack {
                    Button("Add Margin") {
                        editor.updateStep { s in s.canvas.margin += 40; s.canvas.fitContent() }
                    }
                    .help("Add 40 points of room around the images for callouts")
                    Button("Fit to Content") {
                        editor.updateStep { s in s.canvas.margin = 0; s.canvas.fitContent() }
                    }
                    .help("Remove the margin so the canvas hugs the images and annotations")
                }
            }
        }
        Section {
            Button("Delete Step", role: .destructive) { editor.deleteStep() }
        }
    }
}

// MARK: - Document

struct DocumentInspector: View {
    @Bindable var editor: EditorState
    @FocusState private var versionFocused: Bool
    private static let versionHelp = "Type a version number, a date or any words, such as 1.2, December 2026 or Draft 3. It appears in the footer of PDF pages and at the end of HTML and Markdown exports. If it starts with a number, “Version” is added in front. Leave it empty to show nothing."
    var body: some View {
        Section("Guide") {
            // A plain field in a form looks like the counts below it, not like something to type in.
            LabeledContent {
                TextField("Version", text: editor.guideText(\.version))
                    .labelsHidden()
                    .textFieldStyle(.plain)
                    .multilineTextAlignment(.leading)
                    .foregroundStyle(Color.primary)
                    .focused($versionFocused)
                    .padding(.horizontal, 7).padding(.vertical, 4)
                    // White (black in Dark Mode); the standard border is gray here, as if it's turned off.
                    .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6)
                        .strokeBorder(versionFocused ? Color.accentColor : Color.secondary.opacity(0.4), lineWidth: versionFocused ? 2 : 1))
                    .contentShape(Rectangle())
                    .onTapGesture { versionFocused = true }   // The edges of the box count too.
                    .overlay(HoverText(Self.versionHelp))
                    .accessibilityHint(Self.versionHelp)
                    .frame(maxWidth: 150)
            } label: {
                Text("Version").overlay(HoverText(Self.versionHelp))
            }
            Toggle("Number steps automatically", isOn: editor.document.guide.autoNumber)
            Toggle("Table of contents in exports", isOn: editor.document.guide.showsContents)
                .help("Start PDF, HTML and Markdown exports with a list of links to the steps")
            Toggle("Mark PDFs as a draft", isOn: editor.document.guide.isDraft)
                .help("Put a large, faint DRAFT across every page of PDF exports")
            LabeledContent("Steps", value: "\(editor.doc.guide.steps.count)")
            let missing = editor.doc.guide.steps.filter(\.isMissingAltText).count
            LabeledContent("Steps missing alt text", value: "\(missing)")
            if missing > 0 {
                Button("Draft Alt Text for \(missing) Step\(missing == 1 ? "" : "s")") { editor.draftMissingAltText() }
                    .help("Write a description for each step that has none, from its title and the text in its screenshot")
            }
        }
        Section("Layout for All Steps") {
            let layout = editor.doc.guide.layoutForAllSteps
            Picker("Layout", selection: Binding(get: { layout }, set: { if let p = $0 { editor.setLayoutForAllSteps(p) } })) {
                if layout == nil { Text("Mixed").tag(MediaPosition?.none) }
                ForEach(MediaPosition.allCases, id: \.self) { Text($0.displayName).tag(MediaPosition?.some($0)) }
            }
            .help("Put the text above or below the image in every step")
            .disabled(editor.doc.guide.steps.isEmpty)
        }
    }
}

// MARK: - Place at text (keyboard and VoiceOver friendly placement)

struct PlaceAtTextSheet: View {
    @Bindable var editor: EditorState
    @State private var search = ""
    @State private var kind: AnnotationKind = .counter
    @State private var selection: Int?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let step = editor.currentStep
        let texts = step.map { OCRStore.shared.canvasTexts($0.canvas, images: editor.doc.images) } ?? []
        let filtered = Array(texts.enumerated()).filter { search.isEmpty || $0.element.text.localizedCaseInsensitiveContains(search) }
        VStack(alignment: .leading, spacing: 12) {
            Text("Add Annotation at Text").font(.title2.bold())
            Text("Choose text found in the screenshot. The annotation is placed next to it, or around it.")
                .foregroundStyle(.secondary)
            Picker("Annotation", selection: $kind) {
                ForEach(AnnotationKind.allCases) { Label($0.displayName, systemImage: $0.symbol).tag($0) }
            }
            TextField("Search text", text: $search)
                .textFieldStyle(.roundedBorder)
            List(filtered, id: \.offset, selection: $selection) { item in
                Text(item.element.text).tag(item.offset)
            }
            .frame(minHeight: 240)
            .overlay {
                if texts.isEmpty { ContentUnavailableView("No Text Found", systemImage: "text.magnifyingglass", description: Text("Text recognition may still be running.")) }
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Add") {
                    if let i = selection, texts.indices.contains(i) {
                        editor.place(kind, at: texts[i].rect)
                    }
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(selection == nil)
            }
        }
        .padding(20)
        .frame(width: 440, height: 520)
        .onAppear { if let k = editor.tool.kind { kind = k } }
    }
}

/// Hover text for the places where `.help` shows nothing, such as a `LabeledContent` in a form.
/// Use it as an overlay; clicks go through it.
struct HoverText: NSViewRepresentable {
    let text: String
    init(_ text: String) { self.text = text }
    final class PassThrough: NSView { override func hitTest(_ point: NSPoint) -> NSView? { nil } }
    func makeNSView(context: Context) -> NSView { let v = PassThrough(); v.toolTip = text; return v }
    func updateNSView(_ v: NSView, context: Context) { if v.toolTip != text { v.toolTip = text } }
}
