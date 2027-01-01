import AppKit
import UniformTypeIdentifiers

/// html is one self-contained file (images inside it as base64 text); htmlFolder is
/// index.html plus an images folder, which is far smaller and easier to edit or post.
enum ExportFormat { case pdf, html, htmlFolder, markdown }

@MainActor
enum Exporter {
    /// maxImageWidth is the preview's choice, in points; 0 leaves images at their own size.
    /// False if nothing was saved, because it was cancelled or failed.
    @discardableResult
    static func run(_ format: ExportFormat, editor: EditorState, maxImageWidth: CGFloat = 0) -> Bool {
        let doc = editor.doc
        let guide = doc.guide
        guard format == .pdf || confirmMissingAltText(in: guide) else { return false }

        let baseName = safeName(guide.subject.isEmpty ? (editor.fileURL?.deletingPathExtension().lastPathComponent ?? "Guide") : guide.subject)
        let panel = NSSavePanel()
        switch format {
        case .pdf: panel.allowedContentTypes = [.pdf]; panel.nameFieldStringValue = baseName + ".pdf"
        case .html: panel.allowedContentTypes = [.html]; panel.nameFieldStringValue = baseName + ".html"
        case .markdown: panel.allowedContentTypes = [.folder]; panel.nameFieldStringValue = baseName
            panel.message = "Creates a folder with index.md and an images folder."
        case .htmlFolder: panel.allowedContentTypes = [.folder]; panel.nameFieldStringValue = baseName
            panel.message = "Creates a folder with index.html and an images folder."
        }
        guard panel.runModal() == .OK, let url = panel.url else { return false }
        do {
            switch format {
            case .pdf:
                var options = PDFOptions.current
                options.maxImageWidth = maxImageWidth
                try pdf(doc, options: options).write(to: url)
            case .html: try html(doc, maxImageWidth: maxImageWidth).write(to: url, atomically: true, encoding: .utf8)
            case .markdown: try markdown(doc, to: url)
            case .htmlFolder: try htmlFolder(doc, to: url, maxImageWidth: maxImageWidth)
            }
            NSSound(named: "Glass")?.play()
            let shown: URL = switch format {
            case .markdown: url.appendingPathComponent("index.md")
            case .htmlFolder: url.appendingPathComponent("index.html")
            default: url
            }
            NSWorkspace.shared.activateFileViewerSelecting([shown])
            editor.announce("Exported")
            return true
        } catch {
            NSAlert(error: error).runModal()
            return false
        }
    }

    /// Warns about steps without alt text. False if the export was cancelled.
    static func confirmMissingAltText(in guide: Guide) -> Bool {
        let missing = guide.steps.filter(\.isMissingAltText)
        if missing.isEmpty { return true }
        let alert = NSAlert()
        alert.messageText = "\(missing.count) step\(missing.count == 1 ? " has" : "s have") no alt text"
        alert.informativeText = "People using screen readers won't know what those images show. Add it in the field under each step's image, or use Draft Alt Text in the guide's inspector (click Overview in the sidebar)."
        alert.addButton(withTitle: "Export Anyway")
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn
    }

    static func safeName(_ s: String) -> String {
        let bad = CharacterSet(charactersIn: "/:\\?%*|\"<>")
        return s.components(separatedBy: bad).joined(separator: "-").trimmingCharacters(in: .whitespaces)
    }

    private static func stepImages(_ doc: GuideDocument) -> [UUID: Data] {
        var out: [UUID: Data] = [:]
        for step in doc.guide.steps where !step.canvas.images.isEmpty {
            out[step.id] = CanvasRenderer(step: step, images: doc.images).pngData()
        }
        return out
    }

    static func heading(_ step: Step, numbers: [UUID: String], guide: Guide) -> String {
        let n = guide.autoNumber ? numbers[step.id].map { Guide.displayNumber($0) + " " } ?? "" : ""
        return n + (step.title.isEmpty ? "Untitled step" : step.title)
    }

    /// The table of contents, or nothing if the guide doesn't have one. Depth is the step's level,
    /// except that it never goes in by more than one at a time, so lists can nest properly.
    static func contents(_ guide: Guide, numbers: [UUID: String]) -> [(step: Step, title: String, depth: Int)] {
        guard guide.showsContents else { return [] }
        var depth = -1
        return guide.steps.map { step in
            depth = min(max(0, step.level), depth + 1)
            return (step, heading(step, numbers: numbers, guide: guide), depth)
        }
    }

    /// The name that links go to, in web pages and PDFs.
    private static func anchor(_ step: Step) -> String { "step-\(step.id.uuidString.prefix(8))" }

    // MARK: Markdown folder

    static func markdown(_ doc: GuideDocument, to folder: URL) throws {
        let fm = FileManager.default
        let imagesDir = folder.appendingPathComponent("images")
        try fm.createDirectory(at: imagesDir, withIntermediateDirectories: true)
        let guide = doc.guide
        let numbers = guide.numberLabels()
        let pngs = stepImages(doc)
        var md = "# \(guide.subject.isEmpty ? "Guide" : guide.subject)\n\n"
        if !guide.summary.isEmpty { md += guide.summary + "\n\n" }
        let contents = contents(guide, numbers: numbers)
        if !contents.isEmpty {
            md += "## Contents\n\n"
            for (i, entry) in contents.enumerated() {
                let title = entry.title.replacingOccurrences(of: "\\", with: "\\\\")
                    .replacingOccurrences(of: "[", with: "\\[").replacingOccurrences(of: "]", with: "\\]")
                md += String(repeating: "    ", count: entry.depth) + "- [\(title)](#step-\(i + 1))\n"
            }
            md += "\n"
        }
        for (i, step) in guide.steps.enumerated() {
            // Markdown apps each make their own names for headings, so links need names of our own.
            if !contents.isEmpty { md += "<a id=\"step-\(i + 1)\"></a>\n\n" }
            md += String(repeating: "#", count: min(6, step.level + 2)) + " " + heading(step, numbers: numbers, guide: guide) + "\n\n"
            var image = ""
            if let png = pngs[step.id] {
                let name = String(format: "step-%02d.png", i + 1)
                try png.write(to: imagesDir.appendingPathComponent(name))
                let alt = step.altText.replacingOccurrences(of: "]", with: ")").replacingOccurrences(of: "\n", with: " ")
                image = "![\(alt)](images/\(name))\n\n"
            }
            let text = step.text.isEmpty ? "" : step.text.trimmingCharacters(in: .newlines) + "\n\n"
            md += step.mediaPosition == .textAbove ? text + image : image + text
        }
        if let version = guide.versionLine {
            // Escaped, so an underscore or asterisk in the version stays as it was typed.
            let plain = version.map { "\\`*_[]<>&".contains($0) ? "\\\($0)" : String($0) }.joined()
            md += "---\n\n*\(plain)*\n"
        }
        try md.write(to: folder.appendingPathComponent("index.md"), atomically: true, encoding: .utf8)
    }

    // MARK: HTML (one self-contained file)

    /// index.html plus images/step-NN.png.
    static func htmlFolder(_ doc: GuideDocument, to folder: URL, maxImageWidth: CGFloat = 0) throws {
        let imagesDir = folder.appendingPathComponent("images")
        try FileManager.default.createDirectory(at: imagesDir, withIntermediateDirectories: true)
        let pngs = stepImages(doc)
        var names: [UUID: String] = [:]
        for (i, step) in doc.guide.steps.enumerated() {
            guard let png = pngs[step.id] else { continue }
            let name = String(format: "step-%02d.png", i + 1)
            try png.write(to: imagesDir.appendingPathComponent(name))
            names[step.id] = "images/" + name
        }
        try html(doc, imagePaths: names, maxImageWidth: maxImageWidth).write(to: folder.appendingPathComponent("index.html"), atomically: true, encoding: .utf8)
    }

    /// With imagePaths, images are linked files; without, they're embedded as base64 text.
    static func html(_ doc: GuideDocument, imagePaths: [UUID: String]? = nil, maxImageWidth: CGFloat = 0) -> String {
        let guide = doc.guide
        let numbers = guide.numberLabels()
        let pngs = imagePaths == nil ? stepImages(doc) : [:]
        let title = MarkdownParser.escapeHTML(guide.subject.isEmpty ? "Guide" : guide.subject)
        var body = "<header><h1>\(title)</h1>"
        if !guide.summary.isEmpty { body += MarkdownParser.html(guide.summary, headingOffset: 1) }
        body += "</header>\n"
        body += contentsHTML(contents(guide, numbers: numbers))
        body += "<main>\n"
        for step in guide.steps {
            let level = min(6, step.level + 2)
            var section = "<section class=\"step level-\(step.level)\" id=\"\(anchor(step))\">\n"
            section += "<h\(level)>\(MarkdownParser.escapeHTML(heading(step, numbers: numbers, guide: guide)))</h\(level)>\n"
            let text = step.text.isEmpty ? "" : "<div class=\"text\">\(MarkdownParser.html(step.text, headingOffset: level))</div>\n"
            var figure = ""
            let src: String? = imagePaths.map { $0[step.id] } ?? pngs[step.id].map { "data:image/png;base64,\($0.base64EncodedString())" }
            if let src {
                let size = step.canvas.size
                // Same size limit as PDFs: points and CSS pixels match.
                let w = maxImageWidth > 0 ? min(size.width, maxImageWidth) : size.width
                let h = size.height * w / max(size.width, 1)
                figure = "<figure><img src=\"\(src)\" width=\"\(Int(w))\" height=\"\(Int(h))\" alt=\"\(MarkdownParser.escapeHTML(step.altText))\"></figure>\n"
            }
            section += step.mediaPosition == .textAbove ? text + figure : figure + text
            body += section + "</section>\n"
        }
        body += "</main>"
        if let version = guide.versionLine { body += "\n<footer>\(MarkdownParser.escapeHTML(version))</footer>" }
        return """
        <!DOCTYPE html>
        <html lang="en">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>\(title)</title>
        <style>
        :root { color-scheme: light dark; --accent: #0a63c9; --muted: #6b6f76; --card: #f5f6f8; }
        @media (prefers-color-scheme: dark) { :root { --accent: #5aa7ff; --muted: #a0a4ab; --card: #1f2125; } }
        body { font: 17px/1.55 -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif; max-width: 860px; margin: 0 auto; padding: 32px 20px 80px; }
        header { border-bottom: 1px solid color-mix(in srgb, var(--muted) 30%, transparent); margin-bottom: 28px; padding-bottom: 12px; }
        h1 { font-size: 2.1em; margin: 0 0 .3em; }
        .step h2, .step h3, .step h4 { color: var(--accent); margin: 1.6em 0 .5em; }
        footer { border-top: 1px solid color-mix(in srgb, var(--muted) 30%, transparent); margin-top: 40px; padding-top: 12px; font-size: .85em; color: var(--muted); }
        nav { border-bottom: 1px solid color-mix(in srgb, var(--muted) 30%, transparent); margin-bottom: 28px; padding-bottom: 20px; }
        nav h2 { font-size: 1.3em; margin: 0 0 .5em; }
        nav ul { list-style: none; margin: 0; padding: 0; } nav ul ul { padding-left: 1.5em; }
        nav li { margin: .3em 0; }
        .level-1 { margin-left: 1.5em; } .level-2 { margin-left: 3em; } .level-3 { margin-left: 4.5em; }
        figure { margin: 14px 0 24px; }
        figure img { max-width: 100%; height: auto; border-radius: 6px; box-shadow: 0 1px 6px rgba(0,0,0,.18); }
        code { font: .9em ui-monospace, Menlo, monospace; background: var(--card); padding: .1em .35em; border-radius: 4px; }
        pre { background: var(--card); padding: 12px 14px; border-radius: 8px; overflow-x: auto; }
        pre code { background: none; padding: 0; }
        blockquote { border-left: 3px solid var(--muted); margin: 0; padding-left: 12px; color: var(--muted); }
        a { color: var(--accent); }
        </style>
        </head>
        <body>
        \(body)
        </body>
        </html>
        """
    }

    private static func contentsHTML(_ entries: [(step: Step, title: String, depth: Int)]) -> String {
        guard !entries.isEmpty else { return "" }
        var out = "<nav aria-labelledby=\"contents\">\n<h2 id=\"contents\">Contents</h2>\n"
        var depth = -1
        for e in entries {
            out += e.depth > depth ? "<ul>\n" : "</li>\n" + String(repeating: "</ul>\n</li>\n", count: depth - e.depth)
            out += "<li><a href=\"#\(anchor(e.step))\">\(MarkdownParser.escapeHTML(e.title))</a>"
            depth = e.depth
        }
        return out + "</li>\n" + String(repeating: "</ul>\n</li>\n", count: depth) + "</ul>\n</nav>\n"
    }

    // MARK: PDF (US Letter, drawn directly with Core Graphics)

    /// Settings ▸ Export, apart from maxImageWidth, which is chosen in each preview.
    struct PDFOptions {
        /// Start a step on a new page rather than split its text from its image.
        var keepStepsTogether = true
        var landscape = false
        /// Largest width an image is shown at, in points (72 per inch); 0 for the page width.
        var maxImageWidth: CGFloat = 0
        var headerFooter = HeaderFooter()
        /// The logo for the title block, header or footer, as PNG.
        var icon: Data?

        nonisolated static var current: PDFOptions {
            let d = UserDefaults.standard
            return PDFOptions(keepStepsTogether: d.object(forKey: "pdfKeepStepsTogether") as? Bool ?? true,
                              landscape: d.bool(forKey: "pdfLandscape"),
                              headerFooter: HeaderFooter.decode(d.data(forKey: HeaderFooter.key)),
                              icon: d.data(forKey: HeaderFooter.iconKey))
        }
    }

    static func pdf(_ doc: GuideDocument, options: PDFOptions = .current) -> Data {
        let hf = options.headerFooter
        // "1 of 5" and the table of contents need page numbers before the first page is drawn, so
        // lay the guide out once without drawing anything.
        guard doc.guide.showsContents || (hf.number != .none && hf.numberStyle.needsTotal) else {
            return layoutPDF(doc, options: options, totalPages: 0, countOnly: false).data
        }
        let first = layoutPDF(doc, options: options, totalPages: 0, countOnly: true)
        return layoutPDF(doc, options: options, totalPages: first.pages, stepPages: first.stepPages, countOnly: false).data
    }

    /// Writes DRAFT from corner to corner, over the pictures, faint enough to read through.
    private static func drawDraft(on page: CGRect, ctx: CGContext) {
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: "DRAFT", attributes: [
            .font: NSFont.systemFont(ofSize: 100, weight: .heavy), .kern: 6]))
        let word = CGMutablePath()
        for run in CTLineGetGlyphRuns(line) as! [CTRun] {
            let font = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName] as! CTFont
            let n = CTRunGetGlyphCount(run)
            var glyphs = [CGGlyph](repeating: 0, count: n), spots = [CGPoint](repeating: .zero, count: n)
            CTRunGetGlyphs(run, CFRange(), &glyphs)
            CTRunGetPositions(run, CFRange(), &spots)
            for (glyph, spot) in zip(glyphs, spots) {
                if let shape = CTFontCreatePathForGlyph(font, glyph, nil) { word.addPath(shape, transform: CGAffineTransform(translationX: spot.x, y: spot.y)) }
            }
        }
        let box = word.boundingBoxOfPath
        ctx.saveGState()
        // The page is set up to measure down from the top; letters are drawn upward.
        ctx.translateBy(x: page.midX, y: page.midY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.rotate(by: atan2(page.height, page.width))
        let k = hypot(page.width, page.height) * 0.6 / box.width
        ctx.scaleBy(x: k, y: k)
        ctx.translateBy(x: -box.midX, y: -box.midY)
        ctx.addPath(word)
        ctx.setFillColor(CGColor(gray: 0.5, alpha: 0.22))
        ctx.fillPath()
        ctx.restoreGState()
    }

    private static func layoutPDF(_ doc: GuideDocument, options: PDFOptions, totalPages: Int, stepPages: [UUID: Int] = [:],
                                  countOnly: Bool) -> (data: Data, pages: Int, stepPages: [UUID: Int]) {
        let guide = doc.guide
        let numbers = guide.numberLabels()
        let keepStepsTogether = options.keepStepsTogether
        let page = options.landscape ? CGRect(x: 0, y: 0, width: 792, height: 612) : CGRect(x: 0, y: 0, width: 612, height: 792)
        let margin: CGFloat = 54
        let contentWidth = page.width - margin * 2
        let footerSpace: CGFloat = 36
        let data = NSMutableData()
        var mediaBox = page
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let ctx = CGContext(consumer: consumer, mediaBox: &mediaBox,
                                  [kCGPDFContextTitle: guide.subject, kCGPDFContextCreator: "StepGuide"] as CFDictionary)
        else { return (Data(), 0, [:]) }

        let design = options.headerFooter
        // Needed while counting pages too: a logo can make the title block taller.
        let icon = design.icon == .none && !design.iconInTitleBlock ? nil : options.icon.flatMap(ImageStore.decode)
        let titleText = guide.subject.isEmpty ? "Guide" : guide.subject
        var y: CGFloat = 0
        var pageNumber = 0
        /// The page each step starts on, found while laying out.
        var startPages: [UUID: Int] = [:]
        let contents = contents(guide, numbers: numbers)
        /// While measuring a step, layout advances y but draws nothing and never breaks pages.
        var measuring = false
        let usableHeight = page.height - margin * 2 - footerSpace + 20

        func beginPage() {
            if pageNumber > 0 { endPage() }
            pageNumber += 1
            ctx.beginPDFPage(nil)
            ctx.saveGState()
            ctx.translateBy(x: 0, y: page.height)
            ctx.scaleBy(x: 1, y: -1)
            y = margin
            if pageNumber > 1 || options.headerFooter.headerOnFirstPage { drawBand(HeaderFooter.Position.header, midY: 32) }
        }
        func drawBand(_ band: [HeaderFooter.Position], midY: CGFloat) {
            if countOnly { return }
            options.headerFooter.draw(band, midY: midY, page: page, margin: margin, guideTitle: titleText, guideVersion: guide.versionLine,
                                      pageNumber: pageNumber, total: totalPages, icon: icon, ctx: ctx)
        }
        func endPage() {
            if guide.isDraft, !countOnly { drawDraft(on: page, ctx: ctx) }
            drawBand(HeaderFooter.Position.footer, midY: page.height - 30)
            ctx.restoreGState()
            ctx.endPDFPage()
        }
        func height(_ s: NSAttributedString, _ width: CGFloat) -> CGFloat {
            ceil(s.boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude),
                                options: [.usesLineFragmentOrigin, .usesFontLeading]).height)
        }
        func draw(_ s: NSAttributedString, at p: CGPoint, width: CGFloat) {
            if measuring || countOnly { return }
            CanvasRenderer.withFlippedAppKit(ctx) {
                s.draw(with: CGRect(x: p.x, y: p.y, width: width, height: height(s, width) + 2),
                       options: [.usesLineFragmentOrigin, .usesFontLeading])
            }
        }
        func ensure(_ h: CGFloat) { if !measuring, y + h > page.height - margin - footerSpace + 20 { beginPage() } }
        func block(_ s: NSAttributedString, indent: CGFloat, spacingAfter: CGFloat = 8) {
            let w = contentWidth - indent
            let h = height(s, w)
            ensure(h)
            draw(s, at: CGPoint(x: margin + indent, y: y), width: w)
            y += h + spacingAfter
        }
        func markdown(_ md: String, indent: CGFloat) {
            let font = NSFont.systemFont(ofSize: 11.5)
            let color = NSColor(white: 0.12, alpha: 1)
            for b in MarkdownParser.parse(md) {
                switch b {
                case let .heading(_, t):
                    block(MarkdownParser.nsInline(t, font: .systemFont(ofSize: 13, weight: .bold), color: color), indent: indent)
                case let .paragraph(t):
                    block(MarkdownParser.nsInline(t, font: font, color: color), indent: indent)
                case let .quote(t):
                    block(MarkdownParser.nsInline(t, font: font, color: .gray), indent: indent + 14)
                case let .code(c):
                    let s = NSAttributedString(string: c, attributes: [
                        .font: NSFont.monospacedSystemFont(ofSize: 10, weight: .regular), .foregroundColor: color,
                    ])
                    let w = contentWidth - indent - 16
                    let h = height(s, w)
                    ensure(h + 12)
                    if !measuring {
                        ctx.setFillColor(CGColor(gray: 0.94, alpha: 1))
                        ctx.fill(CGRect(x: margin + indent, y: y, width: contentWidth - indent, height: h + 12))
                    }
                    draw(s, at: CGPoint(x: margin + indent + 8, y: y + 6), width: w)
                    y += h + 20
                case .rule:
                    ensure(10)
                    if !measuring { ctx.setFillColor(CGColor(gray: 0.8, alpha: 1)) }
                    if !measuring { ctx.fill(CGRect(x: margin + indent, y: y + 4, width: contentWidth - indent, height: 0.5)) }
                    y += 12
                case let .list(ordered, start, items):
                    var counts: [Int: Int] = [:]
                    for (i, item) in items.enumerated() {
                        for k in counts.keys where k > item.indent { counts[k] = nil }
                        let n = (counts[item.indent] ?? (item.indent == 0 ? start - 1 : 0)) + 1
                        counts[item.indent] = n
                        let marker = ordered ? "\(n)." : "•"
                        let s = NSMutableAttributedString(string: marker + "\t", attributes: [.font: font, .foregroundColor: color])
                        s.append(MarkdownParser.nsInline(item.text, font: font, color: color))
                        let p = NSMutableParagraphStyle()
                        p.tabStops = [NSTextTab(textAlignment: .left, location: 20)]
                        p.headIndent = 20
                        s.addAttribute(.paragraphStyle, value: p, range: NSRange(location: 0, length: s.length))
                        block(s, indent: indent + 6 + CGFloat(item.indent) * 18, spacingAfter: i == items.count - 1 ? 8 : 3)
                    }
                }
            }
        }

        // Title banner.
        beginPage()
        let titleColor = (design.titleBlockColor ?? HeaderFooter.usualTitleBlockColor).readableText.nsColor
        let titleAttr = NSMutableAttributedString(string: titleText, attributes: [
            .font: NSFont.systemFont(ofSize: 24, weight: .bold), .foregroundColor: titleColor,
        ])
        if guide.isDraft {
            // The DRAFT across the pages is a shape, so that screen readers don't meet it on every
            // page. This is the one they read.
            titleAttr.insert(NSAttributedString(string: "DRAFT\n", attributes: [
                .font: NSFont.systemFont(ofSize: 11, weight: .bold), .foregroundColor: titleColor, .kern: 1.5]), at: 0)
        }
        var logo = CGSize.zero
        if design.iconInTitleBlock, let icon {
            let k = min(48 / CGFloat(icon.height), 140 / CGFloat(icon.width))
            logo = CGSize(width: CGFloat(icon.width) * k, height: CGFloat(icon.height) * k)
        }
        let titleX = logo.width > 0 ? logo.width + 14 : 0
        let titleHeight = height(titleAttr, contentWidth - 32 - titleX)
        let th = max(titleHeight, logo.height)
        ctx.setFillColor(design.titleBlockColor?.cgColor ?? CGColor(gray: 0.25, alpha: 1))
        ctx.addPath(CGPath(roundedRect: CGRect(x: margin, y: y, width: contentWidth, height: th + 32), cornerWidth: 6, cornerHeight: 6, transform: nil))
        ctx.fillPath()
        if logo.width > 0, let icon, !countOnly {
            ctx.saveGState()
            ctx.interpolationQuality = .high
            CanvasRenderer.drawImage(icon, in: CGRect(origin: CGPoint(x: margin + 16, y: y + 16 + (th - logo.height) / 2), size: logo), ctx: ctx)
            ctx.restoreGState()
        }
        draw(titleAttr, at: CGPoint(x: margin + 16 + titleX, y: y + 16 + (th - titleHeight) / 2), width: contentWidth - 32 - titleX)
        y += th + 48
        if !guide.summary.isEmpty { markdown(guide.summary, indent: 0); y += 8 }

        let headingColor = design.headingsMatchTitleBlock
            ? (design.titleBlockColor ?? HeaderFooter.usualTitleBlockColor).readableOnWhite.nsColor
            : NSColor(srgbRed: 0.05, green: 0.3, blue: 0.62, alpha: 1)
        if !contents.isEmpty {
            let numberWidth: CGFloat = 40
            func text(_ s: String, size: CGFloat, weight: NSFont.Weight, color: NSColor, alignment: NSTextAlignment = .left) -> NSAttributedString {
                let p = NSMutableParagraphStyle(); p.alignment = alignment
                return NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color, .paragraphStyle: p])
            }
            ensure(60)
            block(text("Contents", size: 16, weight: .bold, color: headingColor), indent: 0)
            for e in contents {
                let indent = CGFloat(e.depth) * 18
                let title = text(e.title, size: 11.5, weight: e.depth == 0 ? .medium : .regular, color: NSColor(white: 0.12, alpha: 1))
                let width = contentWidth - indent - numberWidth
                let h = height(title, width)
                ensure(h)
                draw(title, at: CGPoint(x: margin + indent, y: y), width: width)
                draw(text(stepPages[e.step.id].map(String.init) ?? "", size: 11.5, weight: .regular, color: NSColor(white: 0.12, alpha: 1), alignment: .right),
                     at: CGPoint(x: margin + contentWidth - numberWidth, y: y), width: numberWidth)
                // Links and the places they go are measured from the bottom of the page.
                let link = CGRect(x: margin + indent, y: page.height - (y + h + 2), width: contentWidth - indent, height: h + 4)
                ctx.setDestination(anchor(e.step) as CFString, for: link)
                y += h + 5
            }
            y += 6
            ctx.setFillColor(CGColor(gray: 0.8, alpha: 1))
            ctx.fill(CGRect(x: margin, y: y, width: contentWidth, height: 0.5))
            y += 10
        }
        for step in guide.steps {
            let indent = CGFloat(step.level) * 22
            let h = NSAttributedString(string: heading(step, numbers: numbers, guide: guide), attributes: [
                .font: NSFont.systemFont(ofSize: step.level == 0 ? 16 : 14, weight: .bold), .foregroundColor: headingColor,
            ])
            var imageMaxHeight = page.height - margin * 2 - footerSpace - 20

            func drawImage() {
                guard !step.canvas.images.isEmpty else { return }
                let maxW = options.maxImageWidth > 0 ? min(contentWidth - indent, options.maxImageWidth) : contentWidth - indent
                var size = step.canvas.size
                let s = min(1, maxW / size.width, imageMaxHeight / size.height)
                size = CGSize(width: size.width * s, height: size.height * s)
                ensure(size.height + 10)
                if !measuring, !countOnly, let img = CanvasRenderer(step: step, images: doc.images).makeImage(scale: 2) {
                    let r = CGRect(x: margin + indent, y: y, width: size.width, height: size.height)
                    ctx.saveGState()
                    ctx.interpolationQuality = .high
                    CanvasRenderer.drawImage(img, in: r, ctx: ctx)
                    ctx.restoreGState()
                    ctx.setStrokeColor(CGColor(gray: 0.82, alpha: 1)); ctx.setLineWidth(0.5); ctx.stroke(r)
                }
                y += size.height + 14
            }
            func layoutStep() {
                y += 6
                ensure(height(h, contentWidth - indent))
                if !measuring {
                    startPages[step.id] = pageNumber
                    if !contents.isEmpty { ctx.addDestination(anchor(step) as CFString, at: CGPoint(x: margin, y: page.height - (y - 6))) }
                }
                block(h, indent: indent, spacingAfter: 8)
                if step.mediaPosition == .textAbove {
                    markdown(step.text, indent: indent); drawImage()
                } else {
                    drawImage(); markdown(step.text, indent: indent)
                }
                y += 8
            }
            func measure() -> CGFloat {
                let saved = y
                measuring = true; y = 0
                layoutStep()
                let total = y
                measuring = false; y = saved
                return total
            }

            if keepStepsTogether {
                // Shrink a tall image (to no less than 40% of a page) so the step fits on one
                // page, then start a new page if it doesn't fit in what's left of this one.
                let textOnly: CGFloat = { let keep = imageMaxHeight; imageMaxHeight = 0; defer { imageMaxHeight = keep }; return measure() }()
                imageMaxHeight = min(imageMaxHeight, max(usableHeight * 0.4, usableHeight - textOnly - 24))
                let total = measure()
                if total <= usableHeight { ensure(total) }
            } else {
                // Keep a heading with the start of its content.
                ensure(height(h, contentWidth - indent) + 120)
            }
            layoutStep()
        }
        endPage()
        ctx.closePDF()
        return (data as Data, pageNumber, startPages)
    }
}
