import AppKit
import PDFKit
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
            // The largest image width chosen in a preview.
            try Exporter.html(doc, maxImageWidth: 144).write(to: output.appendingPathComponent("guide-2in.html"), atomically: true, encoding: .utf8)
            try Exporter.pdf(doc, options: .init(maxImageWidth: 144)).write(to: output.appendingPathComponent("guide-2in.pdf"))
            // Mail must not take a picture for another kind of file because of its alt text.
            MainActor.assumeIsolated {
                let endings = ["Shows “a_b.mp3”.", "report.pdf", "Choose Export...”", "v1.5", "Two\nlines\t", "File/Export: go", ".hidden", "", "..."]
                for step in doc.guide.steps + endings.map({ var s = Step(); s.altText = $0; return s }) {
                    let name = ClipboardExport.attachmentAltText(step, number: 1)
                    if name.isEmpty || !(name as NSString).pathExtension.isEmpty || name.contains(where: { "/:\n\t".contains($0) }) {
                        print("FAILED: picture name \"\(name)\"")
                    } else if endings.contains(step.altText) { print("picture name:", name) }
                }
            }
            // What Copy to Clipboard copies, using a clipboard of its own.
            let copied = MainActor.assumeIsolated { () -> [Data]? in
                let pasteboard = NSPasteboard.withUniqueName()
                defer { pasteboard.releaseGlobally() }
                guard ClipboardExport.copy(doc, to: pasteboard), let archive = pasteboard.data(forType: ClipboardExport.webArchive),
                      let html = pasteboard.data(forType: .html), let text = pasteboard.data(forType: .string) else { return nil }
                return [archive, html, text]
            }
            if let copied {
                for (name, data) in zip(["clipboard.webarchive", "clipboard.html", "clipboard.txt"], copied) {
                    try data.write(to: output.appendingPathComponent(name))
                }
            } else { print("FAILED: nothing copied") }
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

    /// Checks what a magnifier shows, that it never shows what a blur hides, and draws some to look at.
    static func magnifierTest(image: URL, output: URL) {
        var ok = true
        func check(_ what: String, _ pass: Bool) { print(pass ? "ok:" : "FAILED:", what); if !pass { ok = false } }
        let saved = PresetStore.shared.defaults[.magnifier]
        defer { if let saved { PresetStore.shared.setDefault(saved, for: .magnifier) } else { PresetStore.shared.resetDefault(for: .magnifier) } }
        PresetStore.shared.resetDefault(for: .magnifier)

        // White, with a red square 20 points wide in the middle.
        let g = CGContext(data: nil, width: 200, height: 200, bitsPerComponent: 8, bytesPerRow: 0,
                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        g.setFillColor(CGColor(gray: 1, alpha: 1)); g.fill(CGRect(x: 0, y: 0, width: 200, height: 200))
        g.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)); g.fill(CGRect(x: 90, y: 90, width: 20, height: 20))
        var guide = GuideDocument()
        guide.images["magnifier-test"] = ImageStore.pngData(g.makeImage()!, dpi: 72)
        var step = Step()
        step.canvas.images = [PlacedImage(imageID: "magnifier-test", frame: CGRect(x: 0, y: 0, width: 200, height: 200))]
        step.canvas.size = CGSize(width: 200, height: 200)
        guide.guide.steps = [step]
        let editor = EditorState()
        editor.attach(Binding(get: { guide }, set: { guide = $0 }), fileURL: nil)
        editor.select(step: step.id)
        /// How many points of the middle row look red, on screen and in exports.
        func reds(onScreen: Bool) -> Int {
            let s = guide.guide.steps[0]
            let cg = onScreen ? BaseLayerCache().image(step: s, canvas: s.canvas, images: guide.images, pixelScale: 1)
                : CanvasRenderer(step: s, images: guide.images).makeImage(scale: 1)
            guard let cg else { return -1 }
            let rep = NSBitmapImageRep(cgImage: cg)
            return (0..<200).filter { x in rep.colorAt(x: x, y: 100).map { $0.redComponent > 0.8 && $0.greenComponent < 0.2 } == true }.count
        }
        check("M chooses the tool", editor.pressedKey("m") && editor.tool == .magnifier)
        var style = PresetStore.shared.style(for: .magnifier)
        style.stroke = .blue
        editor.addAnnotation(Annotation(kind: .magnifier, start: CGPoint(x: 50, y: 50), end: CGPoint(x: 150, y: 150), style: style))
        let id = editor.selectedAnnotationID!
        for k in [1.25, 1.5, 2, 3] {
            editor.updateAnnotation(id) { $0.style.magnification = k }
            for screen in [true, false] {
                let n = reds(onScreen: screen)
                check("\(k) times, \(screen ? "on screen" : "exported"): 20 points become \(n)", abs(Double(n) - 20 * k) <= 2)
            }
        }
        let blur = Annotation(kind: .blur, start: CGPoint(x: 60, y: 60), end: CGPoint(x: 140, y: 140), style: { var s = AnnotationStyle.builtInDefault(for: .blur); s.size = 40; return s }())
        editor.addAnnotation(blur)
        check("a blur stays blurred when magnified, even added later", reds(onScreen: true) == 0 && reds(onScreen: false) == 0)
        editor.updateStep { $0.canvas.annotations.removeAll { $0.kind == .blur } }

        editor.selectedAnnotationID = id
        editor.nudge(dx: 10, dy: 0, resize: true)
        var a: Annotation { guide.guide.steps[0].canvas.annotations[0] }
        check("arrow keys keep it round", a.rect.width == a.rect.height && a.rect.width == 110)
        for h in 0..<4 {
            var b = a
            CanvasGeometry.moveHandle(h, of: &b, to: CGPoint(x: 170, y: 20))
            check("dragging handle \(h) keeps it round", abs(b.rect.width - b.rect.height) < 0.01)
        }
        check("can't be rearranged", !editor.canArrangeSelection)
        check("drawing tools can start inside one", CanvasGeometry.hitTest(CGPoint(x: 100, y: 100), in: guide.guide.steps[0].canvas, outlineOnly: true) == nil)
        check("VoiceOver description: \(AnnotationDescriber.describe(a, step: guide.guide.steps[0], texts: []))",
              AnnotationDescriber.describe(a, step: guide.guide.steps[0], texts: []).hasSuffix("3 times"))
        PresetStore.shared.setDefault(style, for: .magnifier)
        check("older versions can still read the saved styles", !String(decoding: UserDefaults.standard.data(forKey: "styleDefaults") ?? Data(), as: UTF8.self).contains("magnifier"))
        let back = (try? JSONEncoder().encode(guide.guide)).flatMap { try? JSONDecoder().decode(Guide.self, from: $0) }
        check("survives saving", back == guide.guide)

        // One on a real screenshot, with a blur partly under one and a spotlight behind another.
        if let png = try? Data(contentsOf: image), let size = ImageStore.pointSize(of: png) {
            var s = Step()
            s.canvas.images = [PlacedImage(imageID: "picture", frame: CGRect(origin: .zero, size: size))]
            s.canvas.size = size
            func add(_ kind: AnnotationKind, _ r: CGRect, _ change: (inout AnnotationStyle) -> Void = { _ in }) {
                var st = AnnotationStyle.builtInDefault(for: kind); change(&st)
                s.canvas.annotations.append(Annotation(kind: kind, start: r.origin, end: CGPoint(x: r.maxX, y: r.maxY), style: st))
            }
            add(.blur, CGRect(x: 15, y: 290, width: 110, height: 22))
            add(.magnifier, CGRect(x: 20, y: 60, width: 130, height: 130))
            add(.magnifier, CGRect(x: 320, y: 70, width: 130, height: 130)) { $0.magnification = 2; $0.lineStyle = .dashed; $0.stroke = .blue }
            add(.magnifier, CGRect(x: 60, y: 240, width: 120, height: 120)) { $0.magnification = 2; $0.lineStyle = .dotted }
            add(.magnifier, CGRect(x: 380, y: 360, width: 110, height: 110)) { $0.lineWidth = 8; $0.stroke = .black }
            s.canvas.fitContent()
            if let out = CanvasRenderer(step: s, images: ["picture": png]).pngData() { try? out.write(to: output) } else { check("draws", false) }
        }
        print(ok ? "OK" : "FAILED")
    }

    /// Checks dashed and dotted outlines, and draws some to look at.
    static func lineTest(output: URL) {
        var ok = true
        func check(_ what: String, _ pass: Bool) { print(pass ? "ok:" : "FAILED:", what); if !pass { ok = false } }
        /// How many separate dashes or dots an outline is drawn with, from the drawing itself.
        func pieces(_ kind: AnnotationKind, _ line: LineStyle, width: Double) -> Int {
            var s = AnnotationStyle.builtInDefault(for: kind)
            s.lineWidth = width; s.lineStyle = line; s.stroke = .black
            var step = Step()
            step.canvas.size = CGSize(width: 200, height: 140)
            step.canvas.annotations = [Annotation(kind: kind, start: CGPoint(x: 20, y: 20), end: CGPoint(x: 180, y: 120), style: s)]
            guard let png = CanvasRenderer(step: step, images: [:]).pngData(), let rep = NSBitmapImageRep(data: png) else { return -1 }
            let w = rep.pixelsWide, h = rep.pixelsHigh
            var ink = (0..<w * h).map { (rep.colorAt(x: $0 % w, y: $0 / w)?.usingColorSpace(.sRGB)?.redComponent ?? 1) < 0.5 }
            var count = 0
            for i in ink.indices where ink[i] {
                count += 1
                var stack = [i]; ink[i] = false
                while let p = stack.popLast() {
                    for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (-1, -1), (1, -1), (-1, 1)] {
                        let x = p % w + dx, y = p / w + dy
                        if x >= 0, y >= 0, x < w, y < h, ink[y * w + x] { ink[y * w + x] = false; stack.append(y * w + x) }
                    }
                }
            }
            return count
        }
        for kind in [AnnotationKind.rectangle, .ellipse] {
            for width in [2.0, 4, 8] {
                let r = CGRect(x: 20, y: 20, width: 160, height: 100)
                for line in LineStyle.allCases {
                    let expected = CanvasGeometry.dashedOutline(line, of: r, ellipse: kind == .ellipse, cornerRadius: 6, width: width)?.count ?? 1
                    let found = pieces(kind, line, width: width)
                    check("\(kind.displayName), \(line.displayName), thickness \(Int(width)): \(found) pieces, expected \(expected)", found == expected)
                }
            }
        }
        var style = AnnotationStyle.builtInDefault(for: .rectangle)
        let old = try? JSONEncoder().encode(style)
        check("nothing new is saved for a solid line", old.map { !String(decoding: $0, as: UTF8.self).contains("lineStyle") } == true)
        check("older shapes open as solid", old.flatMap { try? JSONDecoder().decode(AnnotationStyle.self, from: $0) }?.lineStyle == .solid)
        style.lineStyle = .dotted
        let saved = try? JSONEncoder().encode(style)
        check("dotted is saved", saved.flatMap { try? JSONDecoder().decode(AnnotationStyle.self, from: $0) }?.lineStyle == .dotted)

        var step = Step()
        step.canvas.size = CGSize(width: 760, height: 830)
        for (row, look) in [(AnnotationKind.rectangle, 4.0), (.rectangle, 9), (.rectangle, 9), (.rectangle, 6), (.ellipse, 4), (.ellipse, 9)].enumerated() {
            for (column, line) in LineStyle.allCases.enumerated() {
                var s = AnnotationStyle.builtInDefault(for: look.0)
                s.lineWidth = look.1; s.lineStyle = line; s.shadow = row == 1; s.cornerRadius = [6, 6, 0, 30, 0, 0][row]; s.filled = row == 3 || row == 5; s.fill = .yellow
                let x = 30 + Double(column) * 245, y = 25 + Double(row) * 135
                step.canvas.annotations.append(Annotation(kind: look.0, start: CGPoint(x: x, y: y), end: CGPoint(x: x + 200, y: y + 100), style: s))
            }
        }
        if let png = CanvasRenderer(step: step, images: [:]).pngData() { try? png.write(to: output) } else { check("draws", false) }
        print(ok ? "OK" : "FAILED")
    }

    /// Checks the comic arrow's shape and that older guides still open, and draws some to look at.
    static func arrowTest(output: URL) {
        var ok = true
        func check(_ what: String, _ pass: Bool) { print(pass ? "ok:" : "FAILED:", what); if !pass { ok = false } }
        let path = CanvasGeometry.comicArrowPath(from: CGPoint(x: 0, y: 50), to: CGPoint(x: 200, y: 50), width: 10, head: 30)
        func thickness(_ x: CGFloat) -> Int { stride(from: 0.0, to: 100, by: 0.25).filter { path.contains(CGPoint(x: x, y: $0)) }.count }
        let along = [5.0, 50, 100, 165].map(thickness)
        check("widens toward the head \(along)", along == along.sorted() && Set(along).count == 4)
        check("head is wider than the shaft", thickness(172) > along[3])
        check("ends at the point", abs(path.boundingBox.maxX - 200) < 0.01)

        var style = AnnotationStyle.builtInDefault(for: .arrow)
        let old = try? JSONEncoder().encode(style)
        check("nothing new is saved for a standard arrow", old.map { !String(decoding: $0, as: UTF8.self).contains("arrowStyle") } == true)
        check("older arrows open as standard", old.flatMap { try? JSONDecoder().decode(AnnotationStyle.self, from: $0) }?.arrowStyle == .standard)
        style.arrowStyle = .comic
        let saved = try? JSONEncoder().encode(style)
        check("comic is saved", saved.flatMap { try? JSONDecoder().decode(AnnotationStyle.self, from: $0) }?.arrowStyle == .comic)

        var step = Step()
        step.canvas.size = CGSize(width: 720, height: 420)
        for (row, look) in [(6.0, 24.0), (10, 34), (24, 24), (24, 60)].enumerated() {
            for (column, kind) in ArrowStyle.allCases.enumerated() {
                var s = AnnotationStyle.builtInDefault(for: .arrow)
                s.lineWidth = look.0; s.size = look.1; s.arrowStyle = kind; s.shadow = row == 1
                let x = 30 + Double(column) * 350, y = 80 + Double(row) * 95
                let a = Annotation(kind: .arrow, start: CGPoint(x: x, y: y), end: CGPoint(x: x + 280, y: y - 40), style: s)
                if kind == .comic {
                    let drawn = CanvasGeometry.comicArrowPath(from: a.start, to: a.end, width: s.lineWidth, head: s.size).boundingBox
                    check("fits its bounds, thickness \(Int(look.0)), head \(Int(look.1))", CanvasGeometry.bounds(of: a).contains(drawn))
                }
                step.canvas.annotations.append(a)
            }
        }
        if let png = CanvasRenderer(step: step, images: [:]).pngData() { try? png.write(to: output) } else { check("draws", false) }
        print(ok ? "OK" : "FAILED")
    }

    /// Checks dragging every handle, with and without Shift.
    static func handleTest() {
        var ok = true
        func check(_ what: String, _ pass: Bool) { print(pass ? "ok:" : "FAILED:", what); if !pass { ok = false } }
        func near(_ a: CGPoint, _ b: CGPoint) -> Bool { hypot(a.x - b.x, a.y - b.y) < 0.01 }
        for kind in [AnnotationKind.rectangle, .ellipse, .highlight, .blur, .spotlight] {
            let a = Annotation(kind: kind, start: CGPoint(x: 100, y: 100), end: CGPoint(x: 200, y: 160), style: .builtInDefault(for: kind))
            for h in 0..<4 {
                let handles = CanvasGeometry.handles(of: a), anchor = handles[3 - h]
                // Outward, inward, and past the opposite corner.
                for p in [CGPoint(x: handles[h].x + 13, y: handles[h].y - 31), CGPoint(x: 140, y: 125),
                          CGPoint(x: 2 * anchor.x - handles[h].x, y: 2 * anchor.y - handles[h].y)] {
                    var free = a, square = a
                    CanvasGeometry.moveHandle(h, of: &free, to: p)
                    CanvasGeometry.moveHandle(h, of: &square, to: p, constrain: true)
                    let r = square.rect
                    check("\(kind.displayName) corner \(h) to \(Int(p.x)), \(Int(p.y))",
                          near(free.start, anchor) && near(free.end, p) && near(square.start, anchor)
                          && abs(r.width - r.height) < 0.01 && abs(r.width - max(free.rect.width, free.rect.height)) < 0.01
                          && (square.end.x < anchor.x) == (p.x < anchor.x) && (square.end.y < anchor.y) == (p.y < anchor.y))
                }
            }
        }
        let arrow = Annotation(kind: .arrow, start: CGPoint(x: 50, y: 50), end: CGPoint(x: 150, y: 90), style: .builtInDefault(for: .arrow))
        for (p, end) in [(CGPoint(x: 150, y: 58), "level"), (CGPoint(x: 57, y: 150), "upright"), (CGPoint(x: 150, y: 140), "45°")] {
            var a = arrow
            CanvasGeometry.moveHandle(1, of: &a, to: p, constrain: true)
            let dx = abs(a.end.x - 50), dy = abs(a.end.y - 50)
            let right = end == "level" ? dy < 0.01 : end == "upright" ? dx < 0.01 : abs(dx - dy) < 0.01
            check("arrow point, \(end)", right && near(a.start, arrow.start))
        }
        var tail = arrow
        CanvasGeometry.moveHandle(0, of: &tail, to: CGPoint(x: 40, y: 95), constrain: true)
        check("arrow tail, level, and its point stays put", abs(tail.start.y - 90) < 0.01 && near(tail.end, arrow.end))
        print(ok ? "OK" : "FAILED")
    }

    /// Checks moving annotations in front of and behind each other.
    static func layerTest() {
        var ok = true
        func check(_ what: String, _ pass: Bool) { print(pass ? "ok:" : "FAILED:", what); if !pass { ok = false } }
        func counter(_ color: RGBA) -> Annotation {
            var s = AnnotationStyle.builtInDefault(for: .counter)
            s.fill = color; s.shadow = false; s.size = 40
            return Annotation(kind: .counter, start: CGPoint(x: 60, y: 60), end: .zero, style: s)
        }
        let one = counter(.red), two = counter(.blue), three = counter(.black)
        let blur = Annotation(kind: .blur, start: .zero, end: CGPoint(x: 120, y: 120), style: .builtInDefault(for: .blur))
        var guide = GuideDocument()
        var step = Step()
        step.canvas.size = CGSize(width: 120, height: 120)
        step.canvas.annotations = [one, two, three, blur]
        guide.guide.steps = [step]
        let editor = EditorState()
        editor.attach(Binding(get: { guide }, set: { guide = $0 }), fileURL: nil)
        editor.select(step: step.id)

        var canvas: StepCanvas { guide.guide.steps[0].canvas }
        var order: [UUID] { canvas.arrangeable.map(\.id) }
        func labels() -> [String?] { [one, two, three].map { guide.guide.steps[0].counterLabel(for: $0.id) } }
        let numbers = labels()
        /// The color drawn where the counters overlap, away from their numbers.
        func topColor() -> String {
            guard let png = CanvasRenderer(step: guide.guide.steps[0], images: [:]).pngData(),
                  let rep = NSBitmapImageRep(data: png) else { return "none" }
            let c = rep.colorAt(x: rep.pixelsWide * 60 / 120, y: rep.pixelsHigh * 32 / 120)
            return c.map { RGBA(Color(nsColor: $0)).name } ?? "none"
        }

        check("nothing rearranged: newest in front", order == [one.id, two.id, three.id] && topColor() == "black")
        check("blur is at the back", canvas.layered.first?.id == blur.id)
        check("clicking picks the front one, not the blur", CanvasGeometry.hitTest(CGPoint(x: 60, y: 60), in: canvas) == three.id)
        editor.selectedAnnotationID = one.id
        editor.moveSelectedAnnotation(.forward)
        check("bring forward", order == [two.id, one.id, three.id] && topColor() == "black")
        editor.moveSelectedAnnotation(.front)
        check("bring to front", order == [two.id, three.id, one.id] && topColor() == "red")
        check("clicking picks the one brought to front", CanvasGeometry.hitTest(CGPoint(x: 60, y: 60), in: canvas) == one.id)
        let before = canvas
        editor.moveSelectedAnnotation(.front)
        check("already at the front: no change", canvas == before)
        editor.moveSelectedAnnotation(.backward)
        check("send backward", order == [two.id, one.id, three.id])
        editor.moveSelectedAnnotation(.back)
        check("send to back", order == [one.id, two.id, three.id])
        check("counters keep their numbers", labels() == numbers)
        let layers = order
        editor.moveCounter(1)
        check("renumbering a counter keeps the layers", order == layers && labels() == [numbers[1], numbers[0], numbers[2]])
        let four = counter(.red)
        editor.addAnnotation(four)
        check("a new annotation is in front", order.last == four.id)
        editor.selectedAnnotationID = blur.id
        check("blur can't be rearranged", !editor.canArrangeSelection)

        let saved = (try? JSONEncoder().encode(guide.guide)).flatMap { try? JSONDecoder().decode(Guide.self, from: $0) }
        check("the order survives saving", saved?.steps[0].canvas.arrangeable.map(\.id) == order)
        let old = (try? JSONEncoder().encode(one)) ?? Data()
        check("guides from before layers have no layer saved", !String(decoding: old, as: UTF8.self).contains("layer")
              && (try? JSONDecoder().decode(Annotation.self, from: old)) == one)

        // Pictures in front of annotations: a big white one, a small green one on it with see-through
        // corners, and an arrow from the one to past the other.
        func solid(_ color: CGColor, round: Bool) -> Data {
            let g = CGContext(data: nil, width: 100, height: 100, bitsPerComponent: 8, bytesPerRow: 0,
                              space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            g.setFillColor(color)
            let r = CGRect(x: 0, y: 0, width: 100, height: 100)
            if round { g.fillEllipse(in: r) } else { g.fill(r) }
            return ImageStore.pngData(g.makeImage()!, dpi: 72)!
        }
        func line(_ kind: AnnotationKind, _ r: CGRect, _ color: RGBA) -> Annotation {
            var s = AnnotationStyle.builtInDefault(for: kind)
            s.stroke = color; s.fill = color; s.shadow = false; s.lineWidth = kind == .arrow ? 10 : s.lineWidth
            return Annotation(kind: kind, start: r.origin, end: CGPoint(x: r.maxX, y: r.maxY), style: s)
        }
        guide.images = ["white": solid(CGColor(gray: 1, alpha: 1), round: false), "green": solid(CGColor(red: 0, green: 0.6, blue: 0, alpha: 1), round: true)]
        let big = PlacedImage(imageID: "white", frame: CGRect(x: 0, y: 0, width: 400, height: 400))
        let small = PlacedImage(imageID: "green", frame: CGRect(x: 100, y: 100, width: 200, height: 200))
        let across = line(.arrow, CGRect(x: 20, y: 200, width: 360, height: 0), .red)
        let corner = line(.rectangle, CGRect(x: 102, y: 20, width: 0.1, height: 360), .red)
        var marker = line(.highlight, CGRect(x: 20, y: 220, width: 300, height: 20), .yellow)
        marker.style.lineWidth = 0
        var note = counter(.blue); note.start = CGPoint(x: 200, y: 150); note.style.size = 15
        let hides = Annotation(kind: .blur, start: CGPoint(x: 130, y: 250), end: CGPoint(x: 180, y: 280), style: .builtInDefault(for: .blur))
        guide.guide.steps[0].canvas = StepCanvas(size: CGSize(width: 400, height: 400), images: [big, small], annotations: [across, corner, marker, note, hides])
        /// The color at a point, the same in exports and as drawn on screen.
        func color(_ x: Int, _ y: Int) -> String {
            let s = guide.guide.steps[0]
            func at(_ cg: CGImage?) -> String {
                cg.flatMap { NSBitmapImageRep(cgImage: $0).colorAt(x: x, y: y) }
                    .map { "\(Int(($0.redComponent * 10).rounded())) \(Int(($0.greenComponent * 10).rounded())) \(Int(($0.blueComponent * 10).rounded()))" } ?? "none"
            }
            let export = at(CanvasRenderer(step: s, images: guide.images).makeImage(scale: 1))
            let g = CGContext(data: nil, width: 400, height: 400, bitsPerComponent: 8, bytesPerRow: 0,
                              space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            g.translateBy(x: 0, y: 400); g.scaleBy(x: 1, y: -1)
            let screen = CanvasRenderer(step: s, images: guide.images, screenScale: 1)
            screen.drawBase(in: g); screen.drawAnnotations(in: g)
            return at(g.makeImage()) == export ? export : "export \(export), screen \(at(g.makeImage()))"
        }
        func hit(_ x: CGFloat, _ y: CGFloat) -> UUID? { CanvasGeometry.hitTest(CGPoint(x: x, y: y), in: canvas) }
        let red = color(50, 200), green = color(200, 260), white = color(380, 380), yellow = color(50, 230)
        check("at first the arrow is over both pictures", color(200, 200) == red && red != green && hit(200, 200) == across.id)
        editor.selectedAnnotationID = nil
        editor.selectedImageID = small.id
        editor.moveSelectedImage(toFront: true)
        check("a picture brought to the front covers the arrow", color(200, 200) == green && color(50, 200) == red && color(350, 200) == red)
        check("and a highlight, which keeps its color beside it", color(200, 230) == green && color(50, 230) == yellow && yellow != white)
        check("but not behind its see-through corners", color(102, 102) == red && color(102, 200) == green)
        check("a number on it stays on it", color(190, 150) != green && hit(200, 150) == note.id)
        check("a click there is on the picture, and beside it on the arrow", hit(200, 200) == nil && hit(50, 200) == across.id)
        check("blur isn't covered", canvas.annotations.allSatisfy { $0.kind != .blur || $0.behindImage == nil } && hit(150, 265) == hides.id)
        let covered = canvas
        check("covering survives saving", (try? JSONEncoder().encode(guide.guide)).flatMap { try? JSONDecoder().decode(Guide.self, from: $0) }?.steps[0].canvas == covered)
        check("the covered arrow moves with the picture under it", canvas.annotationIDs(on: big.id).contains(across.id) && !canvas.annotationIDs(on: small.id).contains(across.id))
        let later = line(.arrow, CGRect(x: 20, y: 170, width: 360, height: 0), .red)
        editor.addAnnotation(later)
        check("an annotation added later is on top", color(150, 170) == red)
        editor.deleteSelection()
        editor.select(step: guide.guide.steps[0].id)
        editor.duplicateStep()
        let copy = guide.guide.steps[1].canvas
        check("a duplicated step looks the same", copy.annotations.map { copy.imagesCovering($0).count } == covered.annotations.map { covered.imagesCovering($0).count }
              && copy.images.map(\.id) != covered.images.map(\.id))
        editor.deleteStep(); editor.select(step: guide.guide.steps[0].id)
        check("one annotation alone can still be brought back", { var c = covered; c.annotations = [c.annotations[0]]; return c.canArrange(across.id) && c.moveLayer(of: across.id, .front) && c.imagesCovering(c.annotations[0]).isEmpty }())
        editor.selectedAnnotationID = across.id
        editor.moveSelectedAnnotation(.front)
        check("bringing the arrow to the front puts it over the picture", color(200, 200) == red && color(200, 230) == green)
        guide.guide.steps[0].canvas = covered
        editor.selectedAnnotationID = nil; editor.selectedImageID = small.id
        editor.moveSelectedImage(toFront: true)
        check("a second Bring to Front covers the number too", color(190, 150) == green)
        let all = canvas
        editor.moveSelectedImage(toFront: true)
        check("a third changes nothing", canvas == all)
        editor.moveSelectedImage(toFront: false)
        check("sending it to the back uncovers the arrow", color(200, 200) == red && canvas.images.map(\.id) == [small.id, big.id])
        guide.guide.steps[0].canvas = covered
        editor.selectedImageID = big.id
        editor.moveSelectedImage(toFront: true)
        check("bringing the other picture forward covers only what isn't on it", canvas.images.map(\.id) == [small.id, big.id] && color(200, 150) == white)
        guide.guide.steps[0].canvas = covered
        editor.selectedImageID = small.id
        editor.removeSelectedImage()
        check("removing the picture uncovers everything", canvas.annotations.allSatisfy { $0.behindImage == nil } && color(200, 200) == red)
        print(ok ? "OK" : "FAILED")
        if !ok { exit(1) }
    }

    /// Checks the dimming around spotlights and the keys that set it.
    static func spotlightTest() {
        var ok = true
        func check(_ what: String, _ pass: Bool) { print(pass ? "ok:" : "FAILED:", what); if !pass { ok = false } }
        let savedStyle = PresetStore.shared.defaults[.spotlight]
        PresetStore.shared.resetDefault(for: .spotlight)
        defer {
            if let savedStyle { PresetStore.shared.setDefault(savedStyle, for: .spotlight) } else { PresetStore.shared.resetDefault(for: .spotlight) }
            print(ok ? "OK" : "FAILED")
            if !ok { exit(1) }
        }
        // A white picture whose left 20 points are see-through, on a green canvas with a margin.
        let g = CGContext(data: nil, width: 200, height: 100, bitsPerComponent: 8, bytesPerRow: 0,
                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        g.setFillColor(CGColor(gray: 1, alpha: 1)); g.fill(CGRect(x: 20, y: 0, width: 180, height: 100))
        var guide = GuideDocument()
        guide.images["spotlight-test"] = ImageStore.pngData(g.makeImage()!, dpi: 72)
        var step = Step()
        step.canvas.background = RGBA(r: 0, g: 1, b: 0, a: 1)
        step.canvas.margin = 10
        step.canvas.images = [PlacedImage(imageID: "spotlight-test", frame: CGRect(x: 10, y: 10, width: 200, height: 100))]
        step.canvas.size = CGSize(width: 220, height: 120)
        guide.guide.steps = [step]
        let editor = EditorState()
        editor.attach(Binding(get: { guide }, set: { guide = $0 }), fileURL: nil)
        editor.select(step: step.id)
        var canvas: StepCanvas { guide.guide.steps[0].canvas }
        func spotlight(_ r: CGRect) -> Annotation {
            Annotation(kind: .spotlight, start: r.origin, end: CGPoint(x: r.maxX, y: r.maxY), style: PresetStore.shared.style(for: .spotlight))
        }
        /// Red and green at a point, 0 to 1, in an exported picture.
        func pixel(_ x: Int, _ y: Int) -> (r: Double, g: Double) {
            guard let cg = CanvasRenderer(step: guide.guide.steps[0], images: guide.images).makeImage(scale: 1),
                  let c = NSBitmapImageRep(cgImage: cg).colorAt(x: x, y: y) else { return (-1, -1) }
            return (Double(c.redComponent), Double(c.greenComponent))
        }
        func near(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 0.03 }

        check("S chooses the tool", editor.pressedKey("s") && editor.tool == .spotlight)
        check("no two tools share a key", Set(Tool.allCases.map(\.key)).count == Tool.allCases.count)
        check("a number before drawing sets the next one", editor.pressedKey("3") && editor.dimming == 3)
        editor.addAnnotation(spotlight(CGRect(x: 50, y: 30, width: 40, height: 40)))
        check("outside is dimmed by 3 tenths", near(pixel(150, 60).r, 0.7))
        check("inside is untouched", near(pixel(70, 50).r, 1))
        check("the top left of the picture is the top left of the drawing", near(pixel(70, 100).r, 0.7))
        check("the margin isn't dimmed", near(pixel(215, 60).g, 1))
        check("see-through parts of the picture aren't dimmed", near(pixel(15, 60).g, 1))
        for n in 1...9 {
            _ = editor.pressedKey(Character("\(n)"))
            check("key \(n)", near(pixel(150, 60).r, 1 - Double(n) / 10))
        }
        check("0 does nothing", !editor.pressedKey("0") && editor.dimming == 9)
        _ = editor.pressedKey("6")
        PresetStore.shared.setDefault(.builtInDefault(for: .spotlight), for: .spotlight)
        editor.addAnnotation(spotlight(CGRect(x: 120, y: 30, width: 40, height: 40)))
        check("a second spotlight is lit too, at the same dimming",
              near(pixel(70, 50).r, 1) && near(pixel(140, 50).r, 1) && near(pixel(105, 50).r, 0.4))
        _ = editor.pressedKey("2")
        check("a number changes both", canvas.annotations.allSatisfy { $0.style.dimming == 2 })
        check("spotlights can't be rearranged", !editor.canArrangeSelection)
        editor.updateStep { $0.canvas.annotations[0].end.x = 400; $0.canvas.fitContent() }
        check("one past the edge doesn't grow the canvas", canvas.size == CGSize(width: 220, height: 120))
        editor.updateStep { $0.canvas.annotations[0].end.x = 90 }
        let inside = CGPoint(x: 70, y: 50)
        check("drawing tools can start inside one", CanvasGeometry.hitTest(inside, in: canvas, outlineOnly: true) == nil
              && CanvasGeometry.hitTest(inside, in: canvas) == canvas.annotations[0].id)
        let arrow = Annotation(kind: .rectangle, start: CGPoint(x: 170, y: 20), end: CGPoint(x: 200, y: 40), style: .builtInDefault(for: .rectangle))
        editor.addAnnotation(arrow)
        check("numbers do nothing with another annotation selected", !editor.pressedKey("8") && canvas.dimming == 2)
        check("VoiceOver description", AnnotationDescriber.describe(canvas.annotations[0], step: guide.guide.steps[0], texts: []).hasSuffix("dimming 2 of 9"))
        let saved = UserDefaults.standard.data(forKey: "styleDefaults") ?? Data()
        check("version 0.5 can still read the saved styles", !String(decoding: saved, as: UTF8.self).contains("spotlight"))
        // The border. Everything is measured in the exported picture.
        func style(_ change: (inout AnnotationStyle) -> Void) { editor.updateStep { change(&$0.canvas.annotations[0].style) } }
        editor.updateStep { $0.canvas.annotations = [spotlight(CGRect(x: 50, y: 30, width: 40, height: 40))]; $0.canvas.dimming = 5 }
        check("no border to begin with", near(pixel(50, 50).g, 1) && near(pixel(51, 31).g, 1) && near(pixel(48, 50).g, 0.5))
        style { $0.lineWidth = 4; $0.stroke = .red; $0.cornerRadius = 0 }
        check("a red border around it", pixel(49, 50).g < 0.3 && pixel(51, 50).g < 0.3 && pixel(70, 30).g < 0.3)
        check("inside still lit, outside still dimmed", near(pixel(70, 50).g, 1) && near(pixel(150, 60).g, 0.5))
        check("its corner is square", pixel(50, 30).g < 0.3)
        style { $0.cornerRadius = 15 }
        check("rounded, with the dimming outside the round corner", near(pixel(50, 30).g, 0.5))
        style { $0.cornerRadius = 0; $0.lineStyle = .dashed }
        let along = (34...66).map { pixel(50, $0).g }
        check("dashed has gaps", along.contains { $0 < 0.3 } && along.contains { $0 > 0.9 })
        style { $0.lineStyle = .solid; $0.stroke = .white; $0.shadow = true; $0.shadowSize = 8 }
        check("a shadow darkens beside it", pixel(95, 50).g < 0.47)
        style { $0.shadow = false; $0.stroke = .red }
        editor.updateStep { $0.canvas.annotations[0].start = CGPoint(x: -30, y: -30); $0.canvas.fitContent() }
        check("at the edge its whole thickness shows, and the canvas doesn't grow",
              canvas.size == CGSize(width: 220, height: 120) && pixel(0, 20).g < 0.3 && pixel(3, 20).g < 0.3 && pixel(20, 0).g < 0.3)
        var second = spotlight(CGRect(x: 80, y: 40, width: 40, height: 20))
        second.style = canvas.annotations[0].style
        editor.updateStep { $0.canvas.annotations[0].start = CGPoint(x: 50, y: 30); $0.canvas.annotations.append(second) }
        check("overlapping spotlights both keep their borders", pixel(90, 50).g < 0.3 && pixel(80, 50).g < 0.3)
        check("VoiceOver says there's a border", AnnotationDescriber.describe(canvas.annotations[0], step: guide.guide.steps[0], texts: []).hasSuffix("dimming 5 of 9, red border"))
        PresetStore.shared.setDefault(canvas.annotations[0].style, for: .spotlight)
        check("the next launch keeps the border", PresetStore().style(for: .spotlight) == canvas.annotations[0].style)
        check("version 0.5 can still read the saved styles then too",
              !String(decoding: UserDefaults.standard.data(forKey: "styleDefaults") ?? Data(), as: UTF8.self).contains("spotlight"))
        let back = (try? JSONEncoder().encode(guide.guide)).flatMap { try? JSONDecoder().decode(Guide.self, from: $0) }
        check("survives saving", back == guide.guide)
    }

    /// Writes PDFs with different headers and footers, and checks the page numbers and totals.
    static func headerFooterTest(icon: URL, output: URL) {
        try? FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        var doc = GuideDocument()
        doc.guide.subject = "A guide with a title long enough that it has to be cut short when it shares the header"
        for n in 1...12 {
            var s = Step(); s.title = "Step number \(n)"
            s.text = String(repeating: "Some instructions for this step. ", count: 25)
            if n % 3 == 0, let png = HeaderFooter.iconPNG(from: icon) {   // Pictures change where pages break.
                doc.images["picture"] = png
                s.canvas.images = [PlacedImage(imageID: "picture", frame: CGRect(x: 0, y: 0, width: 400, height: 400))]
                s.canvas.size = CGSize(width: 400, height: 400)
            }
            doc.guide.steps.append(s)
        }
        var branded = HeaderFooter()
        branded.icon = .headerLeft; branded.title = .headerLeft; branded.custom = .headerRight
        branded.customText = "example.com"
        branded.number = .footerCenter; branded.numberStyle = .pageOfTotal; branded.headerOnFirstPage = true
        var full = HeaderFooter()
        full.title = .footerLeft; full.custom = .footerCenter; full.customText = "A rather long line of my own text to cut short"
        full.number = .footerRight; full.numberStyle = .ofTotal; full.icon = .headerCenter
        var bare = HeaderFooter(); bare.title = .none; bare.number = .none
        var ok = true
        for (name, hf) in [("default", HeaderFooter()), ("branded", branded), ("full", full), ("bare", bare)] {
            for landscape in [false, true] {
                let options = Exporter.PDFOptions(landscape: landscape, headerFooter: hf, icon: HeaderFooter.iconPNG(from: icon))
                let data = Exporter.pdf(doc, options: options)
                try? data.write(to: output.appendingPathComponent("\(name)\(landscape ? "-landscape" : "").pdf"))
                guard let pdf = PDFDocument(data: data) else { print("FAILED: \(name)"); ok = false; continue }
                for i in 0..<pdf.pageCount where hf.number != .none {
                    let want = hf.numberStyle.text(i + 1, of: pdf.pageCount)
                    let lines = (pdf.page(at: i)?.string ?? "").components(separatedBy: .newlines)
                    if !lines.contains(where: { $0.hasSuffix(want) }) { print("FAILED: \(name) page \(i + 1) lacks \"\(want)\""); ok = false }
                }
                print(name, landscape ? "landscape" : "portrait", pdf.pageCount, "pages")
            }
        }
        // Setting the layout moves the text to the other side of the picture in the exports.
        for p in MediaPosition.allCases {
            var d = GuideDocument(); d.images = doc.images
            var s = doc.guide.steps[2]; s.text = "INSTRUCTIONS"; s.mediaPosition = p
            d.guide.steps = [s]
            let html = Exporter.html(d)
            let textFirst = html.range(of: "INSTRUCTIONS")!.lowerBound < html.range(of: "<figure>")!.lowerBound
            let page = PDFDocument(data: Exporter.pdf(d, options: .init()))?.page(at: 0)
            let y = page.flatMap { pg in pg.string.map { pg.characterBounds(at: ($0 as NSString).range(of: "INSTRUCTIONS").location).minY } } ?? 0
            // PDF pages measure from the bottom: text over the 400-point picture is near the top.
            if textFirst != (p == .textAbove) || (y > 500) != (p == .textAbove) { print("FAILED: layout \(p), y \(y)"); ok = false }
        }
        // The version: in PDF footers, and at the end of HTML and Markdown.
        func check(_ what: String, _ pass: Bool) { print(pass ? "ok:" : "FAILED:", what); if !pass { ok = false } }
        var v = GuideDocument()
        v.guide.subject = "Version test"
        v.images = doc.images
        v.guide.steps = Array(doc.guide.steps.prefix(5))
        func pages(_ hf: HeaderFooter) -> [String] {
            let data = Exporter.pdf(v, options: .init(headerFooter: hf))
            try? data.write(to: output.appendingPathComponent("version.pdf"))
            guard let pdf = PDFDocument(data: data) else { return [] }
            return (0..<pdf.pageCount).map { pdf.page(at: $0)?.string ?? "" }
        }
        func markdown() -> String {
            let folder = output.appendingPathComponent("version-markdown")
            try? Exporter.markdown(v, to: folder)
            return (try? String(contentsOf: folder.appendingPathComponent("index.md"), encoding: .utf8)) ?? ""
        }
        let without = (try? JSONEncoder().encode(v.guide)) ?? Data()
        check("no version to begin with", v.guide.versionLine == nil && !pages(.init()).contains { $0.contains("Version 1") }
              && !Exporter.html(v).contains("<footer>") && !markdown().contains("---"))
        check("guides without one are saved as before", !String(decoding: without, as: UTF8.self).contains("version\"") && !String(decoding: without, as: UTF8.self).contains("versionText"))
        for (typed, shown) in [("1.2", "Version 1.2"), ("  3 ", "Version 3"), ("v1.2", "v1.2"), ("Draft 3", "Draft 3"), ("December 2026", "December 2026"), ("2026-12-31", "Version 2026-12-31")] {
            v.guide.version = typed
            check("\(typed) shows as \(shown)", v.guide.versionLine == shown)
        }
        v.guide.version = "   "
        check("only spaces is none", v.guide.versionLine == nil)
        v.guide.version = "1.2"
        check("survives saving", (try? JSONEncoder().encode(v.guide)).flatMap { try? JSONDecoder().decode(Guide.self, from: $0) }?.version == "1.2")
        let all = pages(.init())
        check("on every one of \(all.count) PDF pages", all.count > 1 && all.allSatisfy { $0.contains("Version 1.2") })
        var hidden = HeaderFooter(); hidden.version = .none
        check("Don't show hides it", !pages(hidden).contains { $0.contains("Version 1.2") })
        var shared = HeaderFooter(); shared.custom = .footerLeft; shared.customText = "example.com"
        check("shares a place with your own text", pages(shared).allSatisfy { $0.contains("example.com  ·  Version 1.2") || $0.contains("example.com · Version 1.2") })
        try? Exporter.html(v).write(to: output.appendingPathComponent("version.html"), atomically: true, encoding: .utf8)
        check("last thing in HTML", Exporter.html(v).contains("</main>\n<footer>Version 1.2</footer>\n</body>"))
        check("last thing in Markdown", markdown().hasSuffix("\n\n---\n\n*Version 1.2*\n"))
        v.guide.version = "beta_2 <b> & *x*"
        check("odd characters are kept as typed", Exporter.html(v).contains("<footer>beta_2 &lt;b&gt; &amp; *x*</footer>")
              && markdown().hasSuffix("*beta\\_2 \\<b\\> \\& \\*x\\**\n"))
        if HeaderFooter.decode(full.encoded) != full { print("FAILED: settings don't survive saving"); ok = false }
        if HeaderFooter.decode(Data("{\"number\":\"footerLeft\"}".utf8)).title != .headerLeft || HeaderFooter.decode(Data("{\"number\":\"footerRight\"}".utf8)).version != .footerLeft { print("FAILED: missing options"); ok = false }
        print(ok ? "OK" : "FAILED")
    }

    /// Checks the title block's color and logo, and the DRAFT mark.
    static func pageDesignTest(icon: URL, output: URL) {
        try? FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        var ok = true
        func check(_ what: String, _ pass: Bool) { print(pass ? "ok:" : "FAILED:", what); if !pass { ok = false } }
        var doc = GuideDocument()
        doc.guide.subject = "A guide with a title long enough to go onto a second line"
        doc.guide.summary = "What this guide is for."
        for n in 1...8 {
            var s = Step(); s.title = "Step number \(n)"
            s.text = String(repeating: "Some instructions for this step. ", count: 30)
            if n % 3 == 1, let png = HeaderFooter.iconPNG(from: icon) {
                doc.images["picture"] = png
                s.canvas.images = [PlacedImage(imageID: "picture", frame: CGRect(x: 0, y: 0, width: 300, height: 300))]
                s.canvas.size = CGSize(width: 300, height: 300)
            }
            doc.guide.steps.append(s)
        }
        let logo = HeaderFooter.iconPNG(from: icon)
        func make(_ name: String, _ design: HeaderFooter, landscape: Bool = false) -> PDFDocument? {
            let data = Exporter.pdf(doc, options: .init(landscape: landscape, headerFooter: design, icon: logo))
            try? data.write(to: output.appendingPathComponent(name + ".pdf"))
            return PDFDocument(data: data)
        }
        /// The color of a page at a point measured from its top left.
        func color(_ pdf: PDFDocument?, _ page: Int, _ x: CGFloat, _ y: CGFloat) -> RGBA {
            guard let p = pdf?.page(at: page) else { return .clear }
            let size = p.bounds(for: .mediaBox).size
            // One pixel, with the page moved so that the point lands on it.
            var pixel = [UInt8](repeating: 0, count: 4)
            guard let ctx = CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return .clear }
            ctx.setFillColor(.white)
            ctx.fill(CGRect(x: 0, y: 0, width: 1, height: 1))
            ctx.translateBy(x: -x, y: -(size.height - y))
            p.draw(with: .mediaBox, to: ctx)
            ctx.flush()
            return RGBA(r: Double(pixel[0]) / 255, g: Double(pixel[1]) / 255, b: Double(pixel[2]) / 255, a: 1)
        }
        func near(_ a: RGBA, _ b: RGBA) -> Bool { abs(a.r - b.r) < 0.06 && abs(a.g - b.g) < 0.06 && abs(a.b - b.b) < 0.06 }
        func drafts(_ pdf: PDFDocument?) -> Int { (pdf?.string ?? "").components(separatedBy: "DRAFT").count - 1 }

        let plain = make("plain", HeaderFooter())
        let usual = color(plain, 0, 550, 60)
        check("usual title block is dark gray", usual.r < 0.4 && usual.r > 0.15 && near(usual, RGBA(r: usual.r, g: usual.r, b: usual.r, a: 1)))
        check("no DRAFT to begin with", drafts(plain) == 0 && near(color(plain, 1, 306, 780), .white))
        var design = HeaderFooter()
        for (name, c) in [("blue", RGBA(r: 0, g: 0.3, b: 0.6, a: 1)), ("yellow", RGBA(r: 1, g: 0.85, b: 0.2, a: 1))] {
            design.titleBlockColor = c
            check("\(name) title block", near(color(make(name, design), 0, 550, 60), c))
        }
        check("white text on dark colors, black on light ones", RGBA(r: 0, g: 0.3, b: 0.6, a: 1).readableText == .white
              && RGBA(r: 1, g: 0.85, b: 0.2, a: 1).readableText == .black && HeaderFooter.usualTitleBlockColor.readableText == .white
              && RGBA.white.readableText == .black && RGBA.black.readableText == .white)
        /// The colors of a guide's first heading.
        func heading(_ design: HeaderFooter) -> NSColor? {
            guard let page = PDFDocument(data: Exporter.pdf(doc, options: .init(headerFooter: design)))?.page(at: 0),
                  let text = page.attributedString else { return nil }
            let at = (text.string as NSString).range(of: "Step number 1").location
            return at == NSNotFound ? nil : (text.attribute(.foregroundColor, at: at, effectiveRange: nil) as? NSColor)?.usingColorSpace(.sRGB)
        }
        func isColor(_ a: NSColor?, _ b: RGBA) -> Bool { a.map { near(RGBA(Color(nsColor: $0)), b) } ?? false }
        for (name, c) in [("dark gray", nil), ("green", RGBA(r: 0, g: 0.4, b: 0.2, a: 1)), ("yellow", RGBA(r: 1, g: 0.85, b: 0.2, a: 1))] {
            var d = HeaderFooter(); d.titleBlockColor = c
            check("headings match \(name)", isColor(heading(d), (c ?? HeaderFooter.usualTitleBlockColor).readableOnWhite))
        }
        var blueHeadings = design; blueHeadings.headingsMatchTitleBlock = false
        check("headings are blue when they don't match", isColor(heading(blueHeadings), RGBA(r: 0.05, g: 0.3, b: 0.62, a: 1)))
        check("colors are darkened for headings only if they need it", [RGBA.white, .yellow, .red, .blue].allSatisfy { $0.readableOnWhite.contrastWithWhite >= 4.5 }
              && RGBA(r: 0, g: 0.4, b: 0.2, a: 1).readableOnWhite == RGBA(r: 0, g: 0.4, b: 0.2, a: 1))
        check("the choice survives saving", !HeaderFooter.decode(blueHeadings.encoded).headingsMatchTitleBlock)
        check("settings survive saving", HeaderFooter.decode(design.encoded) == design)
        check("settings from 0.7 still open", HeaderFooter.decode(Data("{\"number\":\"footerLeft\",\"icon\":\"headerLeft\"}".utf8)).titleBlockColor == nil)

        design.titleBlockColor = RGBA(r: 0, g: 0.3, b: 0.6, a: 1)
        design.iconInTitleBlock = true
        design.numberStyle = .pageOfTotal
        doc.guide.showsContents = true
        doc.guide.isDraft = true
        check("draft survives saving", (try? JSONEncoder().encode(doc.guide)).flatMap { try? JSONDecoder().decode(Guide.self, from: $0) }?.isDraft == true)
        for landscape in [false, true] {
            let name = landscape ? "landscape" : "portrait"
            let pdf = make("draft-" + name, design, landscape: landscape)
            let pages = pdf?.pageCount ?? 0
            check("\(name): logo beside the title", !near(color(pdf, 0, 54 + 16 + 24, 54 + 16 + 34), design.titleBlockColor!))
            check("\(name): DRAFT is read once in \(pages) pages", drafts(pdf) == 1)
            check("\(name): page total is right", pages > 1 && pdf?.page(at: pages - 1)?.string?.contains("Page \(pages) of \(pages)") == true)
            // The same guide without the mark differs in the middle of each page.
            doc.guide.isDraft = false
            let clean = make("clean-" + name, design, landscape: landscape)
            doc.guide.isDraft = true
            func marked(_ page: Int) -> Bool {
                guard let a = pdf?.page(at: page), let b = clean?.page(at: page) else { return false }
                let size = a.bounds(for: .mediaBox).size
                return (0..<40).contains { i in
                    let x = size.width * (0.25 + 0.0125 * CGFloat(i)), y = size.height * (0.75 - 0.0125 * CGFloat(i))
                    return !near(color(pdf, page, x, y), color(clean, page, x, y)) && b.string != nil
                }
            }
            check("\(name): DRAFT is on the first and last pages", marked(0) && marked(pages - 1))
        }
        print(ok ? "OK" : "FAILED")
        if !ok { exit(1) }
    }

    /// Checks that the table of contents lists every step, with links and page numbers that go to it.
    static func contentsTest(output: URL) {
        try? FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        var ok = true
        func check(_ what: String, _ pass: Bool) { print(pass ? "ok:" : "FAILED:", what); if !pass { ok = false } }
        var doc = GuideDocument()
        doc.guide.subject = "Contents test"
        doc.guide.summary = "What this guide is for."
        // Enough steps for the contents to take two pages, going in and out by up to two levels.
        let levels = [0, 1, 1, 0, 2, 1, 2]
        for n in 1...70 {
            var s = Step()
            s.level = levels[n % levels.count]
            s.title = "Topic\(n)z" + (n == 5 ? " with [brackets] & <angles>" : n == 9 ? String(repeating: " that goes on and on", count: 8) : "")
            s.text = String(repeating: "Some instructions for this step. ", count: n % 4 * 12)
            doc.guide.steps.append(s)
        }
        let plainHTML = Exporter.html(doc), plainPDF = PDFDocument(data: Exporter.pdf(doc, options: .init()))
        check("off to begin with", !doc.guide.showsContents && !plainHTML.contains("<nav") && plainPDF?.string?.contains("Contents\n") == false)
        let old = (try? JSONEncoder().encode(doc.guide)) ?? Data()
        check("guides without one are saved as before", !String(decoding: old, as: UTF8.self).contains("tableOfContents")
              && (try? JSONDecoder().decode(Guide.self, from: old)) == doc.guide)
        doc.guide.showsContents = true
        check("survives saving", (try? JSONEncoder().encode(doc.guide)).flatMap { try? JSONDecoder().decode(Guide.self, from: $0) }?.showsContents == true)

        let html = Exporter.html(doc)
        try? html.write(to: output.appendingPathComponent("contents.html"), atomically: true, encoding: .utf8)
        func matches(_ pattern: String, _ s: String) -> [String] {
            let r = try! NSRegularExpression(pattern: pattern)
            return r.matches(in: s, range: NSRange(s.startIndex..., in: s)).map { (s as NSString).substring(with: $0.range(at: 1)) }
        }
        let targets = matches("<section class=\"[^\"]*\" id=\"([^\"]*)\"", html)
        check("HTML links match the steps in order", targets.count == 70 && matches("<a href=\"#([^\"]*)\"", html) == targets)
        // The nesting is well formed only if an XML parser accepts it.
        let nav = html.range(of: "<nav")!.lowerBound..<html.range(of: "</nav>")!.upperBound
        check("HTML lists nest properly", (try? XMLDocument(xmlString: String(html[nav]))) != nil)

        let folder = output.appendingPathComponent("markdown")
        try? Exporter.markdown(doc, to: folder)
        let md = (try? String(contentsOf: folder.appendingPathComponent("index.md"), encoding: .utf8)) ?? ""
        check("Markdown links match the steps in order", matches("\\]\\(#(step-\\d+)\\)", md).count == 70
              && matches("\\]\\(#(step-\\d+)\\)", md) == matches("<a id=\"(step-\\d+)\"", md))

        for landscape in [false, true] {
            var hf = HeaderFooter(); hf.numberStyle = .pageOfTotal
            let data = Exporter.pdf(doc, options: .init(landscape: landscape, headerFooter: hf))
            try? data.write(to: output.appendingPathComponent(landscape ? "contents-landscape.pdf" : "contents.pdf"))
            guard let pdf = PDFDocument(data: data) else { check("PDF opens", false); continue }
            let name = landscape ? "landscape PDF" : "PDF"
            var links: [(page: PDFPage, link: PDFAnnotation)] = []
            for i in 0..<pdf.pageCount {
                let page = pdf.page(at: i)!
                links += page.annotations.filter { $0.type == "Link" }.sorted { $0.bounds.midY > $1.bounds.midY }.map { (page, $0) }
            }
            check("\(name) has a link for each step, over \(Set(links.map { pdf.index(for: $0.page) }).count) pages", links.count == 70)
            var wrong: [String] = []
            for (n, l) in zip(1..., links) {
                let row = l.page.selection(for: l.link.bounds)?.string ?? ""
                guard let to = l.link.destination ?? (l.link.action as? PDFActionGoTo)?.destination, let page = to.page else { wrong.append("\(n): goes nowhere"); continue }
                // The step's own heading is just under the place the link goes to.
                let number = pdf.index(for: page) + 1
                let there = page.selection(for: CGRect(x: 0, y: to.point.y - 40, width: 800, height: 40))?.string ?? ""
                let shown = row.components(separatedBy: .whitespacesAndNewlines).contains(String(number))
                if !row.contains("Topic\(n)z") || !there.contains("Topic\(n)z") || !shown { wrong.append("\(n): row \"\(row)\", page \(number), there \"\(there)\"") }
            }
            check("\(name) links and page numbers go to the right steps", wrong.isEmpty)
            wrong.prefix(4).forEach { print("  ", $0) }
            check("\(name) footer total", pdf.page(at: pdf.pageCount - 1)?.string?.contains("Page \(pdf.pageCount) of \(pdf.pageCount)") == true)
        }
        doc.guide.steps = []
        check("no contents without steps", !Exporter.html(doc).contains("<nav"))
        print(ok ? "OK" : "FAILED")
        if !ok { exit(1) }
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
