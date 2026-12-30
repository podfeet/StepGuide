import AppKit
import PDFKit
import SwiftUI
import WebKit

/// A window that shows the PDF or HTML export before it's saved.
@MainActor
enum ExportPreview {
    private static var windows: [NSWindow] = []

    static func show(_ format: ExportFormat, editor: EditorState) {
        let view = ExportPreviewView(format: format, editor: editor)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 760, height: 900),
                              styleMask: [.titled, .closable, .resizable, .miniaturizable],
                              backing: .buffered, defer: false)
        window.title = "\(format == .pdf ? "PDF" : "HTML") Preview — \(editor.doc.guide.subject.isEmpty ? "Guide" : editor.doc.guide.subject)"
        window.contentView = NSHostingView(rootView: view)
        window.isReleasedWhenClosed = false
        window.center()
        window.makeKeyAndOrderFront(nil)
        windows.append(window)
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { _ in
            MainActor.assumeIsolated { windows.removeAll { $0 === window } }
        }
    }
}

struct ExportPreviewView: View {
    let format: ExportFormat
    let editor: EditorState
    /// The guide as it was when the preview opened (or was last refreshed). Reading the live
    /// document here would rebuild the whole export on every keystroke in the editor.
    @State private var snapshot: GuideDocument

    init(format: ExportFormat, editor: EditorState) {
        self.format = format
        self.editor = editor
        _snapshot = State(initialValue: editor.doc)
    }
    @AppStorage("pdfKeepStepsTogether") private var keepTogether = true
    @AppStorage("pdfLandscape") private var landscape = false
    /// For this preview only: not saved, so it can't quietly shrink the images in later exports.
    @State private var maxImageWidth = 0.0
    @AppStorage(HeaderFooter.key) private var headerFooter: Data?
    @AppStorage(HeaderFooter.iconKey) private var icon: Data?
    @State private var showHeaderFooter = false

    @ViewBuilder private var headerFooterButton: some View {
        if format == .pdf {
            Button("Header & Footer…") { showHeaderFooter.toggle() }
                .help("Choose what's at the top and bottom of each page: title, page number, your own text and an icon")
                .popover(isPresented: $showHeaderFooter, arrowEdge: .bottom) {
                    Form { Section("Header and Footer") { HeaderFooterControls() } }
                        .formStyle(.grouped)
                        .frame(width: 400)
                        .fixedSize(horizontal: false, vertical: true)
                }
        }
    }

    @ViewBuilder private var settingsControls: some View {
        ExportSettingsControls(format: format)
        MaxImageWidthSlider(maxImageWidth: $maxImageWidth)
    }

    /// Saved in the guide, like step numbering, so it's changed there as well as in the preview.
    private var contentsToggle: some View {
        Toggle("Table of contents", isOn: Binding(get: { snapshot.guide.showsContents }, set: {
            snapshot.guide.showsContents = $0
            editor.document.wrappedValue.guide.showsContents = $0
        }))
        .fixedSize()
        .help("Start with a list of links to the steps. Saved with this guide.")
    }

    @ViewBuilder private var saveButtons: some View {
        Button("Refresh") { snapshot = editor.doc }
            .help("Show changes made to the guide since this preview opened")
        if format == .pdf {
            Button("Save…") { Exporter.run(.pdf, editor: editor, maxImageWidth: maxImageWidth) }
                .keyboardShortcut("s", modifiers: .command)
                .buttonStyle(.borderedProminent)
        } else {
            Button("Save Single File…") { Exporter.run(.html, editor: editor, maxImageWidth: maxImageWidth) }
                .help("One file with the images inside it")
            Button("Save Folder…") { Exporter.run(.htmlFolder, editor: editor, maxImageWidth: maxImageWidth) }
                .keyboardShortcut("s", modifiers: .command)
                .buttonStyle(.borderedProminent)
                .help("index.html and an images folder")
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            // One row when the window is wide enough; otherwise the buttons go on a second row.
            ViewThatFits(in: .horizontal) {
                HStack { settingsControls; contentsToggle; headerFooterButton; Spacer(minLength: 16); saveButtons }
                VStack(alignment: .leading, spacing: 8) {
                    HStack { settingsControls }
                    HStack { contentsToggle; headerFooterButton; Spacer(); saveButtons }
                }
            }
            .padding(10)
            .fixedSize(horizontal: false, vertical: true)
            Divider()
            switch format {
            case .pdf:
                PDFPreview(data: Exporter.pdf(snapshot, options: .init(keepStepsTogether: keepTogether, landscape: landscape,
                                                                          maxImageWidth: CGFloat(maxImageWidth),
                                                                          headerFooter: HeaderFooter.decode(headerFooter), icon: icon)))
                    .accessibilityLabel("PDF preview")
            default:
                HTMLPreview(html: Exporter.html(snapshot, maxImageWidth: maxImageWidth))
                    .accessibilityLabel("HTML preview")
            }
        }
        .frame(minWidth: 520, minHeight: 500)
    }
}

private struct PDFPreview: NSViewRepresentable {
    let data: Data
    func makeNSView(context: Context) -> PDFView {
        let v = PDFView()
        v.autoScales = true
        v.displayMode = .singlePageContinuous
        v.backgroundColor = .underPageBackgroundColor
        return v
    }
    func updateNSView(_ v: PDFView, context: Context) {
        let page = v.currentPage.flatMap { v.document?.index(for: $0) } ?? 0
        v.document = PDFDocument(data: data)
        if let p = v.document?.page(at: min(page, (v.document?.pageCount ?? 1) - 1)) { v.go(to: p) }
    }
}

private struct HTMLPreview: NSViewRepresentable {
    let html: String
    func makeNSView(context: Context) -> WKWebView { WKWebView() }
    func updateNSView(_ v: WKWebView, context: Context) { v.loadHTMLString(html, baseURL: nil) }
}

/// Export settings shared by Settings and the preview window, so changes show right away.
struct ExportSettingsControls: View {
    var format: ExportFormat? = nil
    @AppStorage("pdfKeepStepsTogether") private var keepTogether = true
    @AppStorage("pdfLandscape") private var landscape = false

    var body: some View {
        if format == nil || format == .pdf {
            Picker("PDF page", selection: $landscape) {
                Text("Portrait").tag(false)
                Text("Landscape").tag(true)
            }
            .fixedSize()
            // The preview window's row is narrow, so it uses a short label (full wording in the tooltip).
            Toggle(format == nil ? "Keep each step's image on the same page as its text" : "Keep images with their text",
                   isOn: $keepTogether)
                .help("Keep each step's image on the same page as its text")
                .fixedSize()
        }
    }
}

/// The largest image width, in inches. The far right end means "as wide as the page" (stored as 0).
/// The width is applied a moment after the slider stops moving, so the preview isn't redrawn
/// for every step of a drag.
private struct MaxImageWidthSlider: View {
    @Binding var maxImageWidth: Double
    @State private var inches = 0.0
    @State private var pending: Task<Void, Never>?
    static let range = 2.0...9.5

    private var label: String {
        inches >= Self.range.upperBound ? "Page width" : inches.formatted(.number.precision(.fractionLength(0...2))) + " in"
    }

    var body: some View {
        LabeledContent("Largest image width") {
            HStack(spacing: 8) {
                // No step: a stepped slider draws a row of tick marks. The value is rounded instead.
                Slider(value: Binding(get: { inches }, set: { inches = ($0 * 4).rounded() / 4 }), in: Self.range) {
                    Text("Largest image width")
                }
                    .labelsHidden()
                    .frame(width: 150)
                    .accessibilityValue(label)
                Text(label).monospacedDigit().frame(width: 80, alignment: .leading).accessibilityHidden(true)
            }
        }
        .fixedSize()
        .help("Images wider than this are scaled down when you save from this preview. Smaller images are never enlarged.")
        .onAppear { inches = maxImageWidth > 0 ? min(max(maxImageWidth / 72, Self.range.lowerBound), Self.range.upperBound) : Self.range.upperBound }
        .onChange(of: inches) {
            let points = inches >= Self.range.upperBound ? 0 : inches * 72
            pending?.cancel()
            pending = Task {
                try? await Task.sleep(for: .milliseconds(300))
                if !Task.isCancelled, points != maxImageWidth { maxImageWidth = points }
            }
        }
    }
}
