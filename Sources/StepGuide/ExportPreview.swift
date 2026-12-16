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
        Picker("Largest image width", selection: $maxImageWidth) {
            ForEach(Exporter.maxImageWidthChoices, id: \.points) { Text($0.label).tag($0.points) }
        }
        .fixedSize()
        .help("Images wider than this are scaled down in PDF and HTML exports. Smaller images are never enlarged.")
    }
}
