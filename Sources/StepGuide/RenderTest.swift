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

    /// Times 60 frames of dragging an arrow over a 5K screenshot: the old way (everything
    /// redrawn from the full-resolution image) and the new way (cached base layer).
    static func dragBenchmark() {
        let w = 5120, h = 2880
        guard let g = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return }
        for i in 0..<200 {
            g.setFillColor(CGColor(red: CGFloat(i % 7) / 7, green: CGFloat(i % 5) / 5, blue: CGFloat(i % 3) / 3, alpha: 1))
            g.fill(CGRect(x: (i * 97) % w, y: (i * 53) % h, width: 300, height: 120))
        }
        guard let big = g.makeImage(), let png = ImageStore.pngData(big, dpi: 144) else { return }
        var step = Step()
        step.canvas.images = [PlacedImage(imageID: "big", frame: CGRect(x: 0, y: 0, width: 2560, height: 1440))]
        step.canvas.size = CGSize(width: 2560, height: 1440)
        var arrow = Annotation(kind: .arrow, start: CGPoint(x: 100, y: 100), end: CGPoint(x: 600, y: 400),
                               style: AnnotationStyle.builtInDefault(for: .arrow))
        arrow.style.shadow = true
        step.canvas.annotations = [arrow]
        let images = ["big": png]
        let pixelScale: CGFloat = 0.3 * 2   // A 2560-point canvas shown ~770 points wide on Retina.
        let pw = Int(2560 * pixelScale), ph = Int(1440 * pixelScale)
        func frameContext() -> CGContext {
            let c = CGContext(data: nil, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: 0,
                              space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            c.translateBy(x: 0, y: CGFloat(ph)); c.scaleBy(x: pixelScale, y: -pixelScale)
            return c
        }
        _ = ImageStore.cgImage(id: "big", data: png)   // Decode once, as the app's cache would.
        var t = Date()
        for f in 0..<60 {
            var c = step.canvas; c.annotations[0].end.x += CGFloat(f)
            CanvasRenderer(step: step, canvas: c, images: images).draw(in: frameContext())
        }
        let old = Date().timeIntervalSince(t) / 60
        let cache = BaseLayerCache()
        t = Date()
        for f in 0..<60 {
            var c = step.canvas; c.annotations[0].end.x += CGFloat(f)
            let ctx = frameContext()
            if let base = cache.image(step: step, canvas: c, images: images, pixelScale: pixelScale) {
                CanvasRenderer.drawImage(base, in: CGRect(origin: .zero, size: c.size), ctx: ctx)
            }
            CanvasRenderer(step: step, canvas: c, images: images, screenScale: pixelScale).drawAnnotations(in: ctx)
        }
        let new = Date().timeIntervalSince(t) / 60
        print(String(format: "Per frame: old %.1f ms, new %.1f ms", old * 1000, new * 1000))
    }
}
