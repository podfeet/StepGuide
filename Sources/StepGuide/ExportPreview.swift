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
    @AppStorage("exportMaxImageWidth") private var maxImageWidth = 0.0

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                ExportSettingsControls(format: format)
                Spacer()
                Button("Refresh") { snapshot = editor.doc }
                    .help("Show changes made to the guide since this preview opened")
                if format == .pdf {
                    Button("Save…") { Exporter.run(.pdf, editor: editor) }
                        .keyboardShortcut("s", modifiers: .command)
                        .buttonStyle(.borderedProminent)
                } else {
                    Button("Save Single File…") { Exporter.run(.html, editor: editor) }
                        .help("One file with the images inside it")
                    Button("Save Folder…") { Exporter.run(.htmlFolder, editor: editor) }
                        .keyboardShortcut("s", modifiers: .command)
                        .buttonStyle(.borderedProminent)
                        .help("index.html and an images folder")
                }
            }
            .padding(10)
            Divider()
            switch format {
            case .pdf:
                PDFPreview(data: Exporter.pdf(snapshot, options: .init(keepStepsTogether: keepTogether, landscape: landscape,
                                                                          maxImageWidth: CGFloat(maxImageWidth))))
                    .accessibilityLabel("PDF preview")
            default:
                HTMLPreview(html: { _ = maxImageWidth; return Exporter.html(snapshot) }())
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
    @AppStorage("exportMaxImageWidth") private var maxImageWidth = 0.0

    var body: some View {
        if format == nil || format == .pdf {
            Picker("PDF page", selection: $landscape) {
                Text("Portrait").tag(false)
                Text("Landscape").tag(true)
            }
            .fixedSize()
            Toggle("Keep each step's image on the same page as its text", isOn: $keepTogether)
        }
        MaxImageWidthSlider(maxImageWidth: $maxImageWidth)
    }
}

/// The largest image width, in inches. The far right end means "as wide as the page" (stored as 0).
/// The setting is saved a moment after the slider stops moving, so the preview isn't redrawn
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
                Slider(value: $inches, in: Self.range, step: 0.25) {
                    Text("Largest image width")
                } minimumValueLabel: { Text("2 in").font(.caption) } maximumValueLabel: { Text("Page").font(.caption) }
                    .frame(width: 220)
                    .accessibilityValue(label)
                Text(label).monospacedDigit().frame(width: 80, alignment: .leading).accessibilityHidden(true)
            }
        }
        .help("Images wider than this are scaled down in PDF and HTML exports. Smaller images are never enlarged.")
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
