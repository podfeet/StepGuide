import AppKit
import SwiftUI

/// Loads a guide from disk and writes every export format, without showing any UI.
@MainActor
enum RenderTest {
    static func run(document: URL, output: URL) {
        do {
            let wrapper = try FileWrapper(url: document)
            guard let json = wrapper.fileWrappers?["document.json"]?.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
            var doc = GuideDocument()
            doc.guide = try JSONDecoder().decode(Guide.self, from: json)
            for (name, w) in wrapper.fileWrappers?["images"]?.fileWrappers ?? [:] {
                if let d = w.regularFileContents { doc.images[(name as NSString).deletingPathExtension] = d }
            }
            try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
            for (i, step) in doc.guide.steps.enumerated() where !step.canvas.images.isEmpty {
                try CanvasRenderer(step: step, images: doc.images).pngData()?.write(to: output.appendingPathComponent("step-\(i + 1).png"))
                let texts = OCRStore.recognize(doc.images[step.canvas.images[0].imageID]!)
                let mapped = texts.map { t in
                    (text: t.string, rect: CGRect(x: t.rect.minX * step.canvas.images[0].frame.width, y: t.rect.minY * step.canvas.images[0].frame.height,
                                                  width: t.rect.width * step.canvas.images[0].frame.width, height: t.rect.height * step.canvas.images[0].frame.height))
                }
                print("Alt draft \(i + 1):", EditorState.altTextDraft(
                    title: step.title, labels: EditorState.reliableLabels(texts),
                    counters: step.canvas.annotations.filter { $0.kind == .counter }.count))
                print("  raw OCR:", texts.map { "\($0.string) (\(String(format: "%.2f", $0.confidence)))" }.joined(separator: " | "))
                for a in step.canvas.annotations {
                    print("VO:", AnnotationDescriber.describe(a, step: step, texts: mapped))
                }
            }
            try Exporter.pdf(doc).write(to: output.appendingPathComponent("guide.pdf"))
            try Exporter.html(doc).write(to: output.appendingPathComponent("guide.html"), atomically: true, encoding: .utf8)
            try Exporter.markdown(doc, to: output.appendingPathComponent("markdown"))
            try Exporter.htmlFolder(doc, to: output.appendingPathComponent("html-folder"))
            print("Numbers:", doc.guide.steps.map { doc.guide.numberLabels()[$0.id] ?? "-" })
            print("OK")
        } catch {
            print("FAILED:", error)
            exit(1)
        }
    }

    /// Draws a shadowed text annotation the three ways the app does (exported image, PDF and
    /// the on-screen SwiftUI canvas) so the shadow direction can be compared.
    static func shadowTest(output: URL) {
        var step = Step()
        step.canvas.size = CGSize(width: 240, height: 120)
        var style = AnnotationStyle.builtInDefault(for: .text)
        style.shadow = true; style.shadowSize = 8
        var a = Annotation(kind: .text, start: CGPoint(x: 60, y: 40), end: .zero, style: style)
        a.text = "Shadow"
        step.canvas.annotations = [a]
        try? FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let r = CanvasRenderer(step: step, images: [:])
        try? r.pngData()?.write(to: output.appendingPathComponent("shadow-image.png"))
        var doc = GuideDocument(); doc.guide.steps = [step]
        try? Exporter.pdf(doc).write(to: output.appendingPathComponent("shadow.pdf"))
        let view = Canvas { ctx, _ in ctx.withCGContext { r.draw(in: $0) } }
            .frame(width: 240, height: 120)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        if let cg = renderer.cgImage, let png = ImageStore.pngData(cg, dpi: 144) {
            try? png.write(to: output.appendingPathComponent("shadow-screen.png"))
        }
        print("OK")
    }
}
