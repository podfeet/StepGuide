import AppKit

/// Copies the whole guide, to paste into an email or a document.
///
/// The pictures are inside the page itself. Handing the guide to Mail through the system's email
/// service instead moved most of the pictures to the end of the message.
@MainActor
enum ClipboardExport {
    static func run(editor: EditorState) {
        guard Exporter.confirmMissingAltText(in: editor.doc.guide) else { return }
        if copy(editor.doc, to: .general) {
            NSSound(named: "Glass")?.play()
            editor.announce("Guide copied to clipboard")
        } else {
            let alert = NSAlert()
            alert.messageText = "The guide couldn't be copied"
            alert.informativeText = "One of its pictures couldn't be drawn. Try exporting a PDF instead."
            alert.runModal()
        }
    }

    /// False, leaving the clipboard as it was, if a picture can't be made.
    static func copy(_ doc: GuideDocument, to pasteboard: NSPasteboard) -> Bool {
        var images: [UUID: String] = [:]
        for step in doc.guide.steps where !step.canvas.images.isEmpty {
            // Twice the shown size, for sharp screens.
            let scale = 2 * width(step) / max(step.canvas.size.width, 1)
            guard let png = CanvasRenderer(step: step, images: doc.images).pngData(scale: scale) else { return false }
            images[step.id] = "data:image/png;base64," + png.base64EncodedString()
        }
        pasteboard.clearContents()
        return pasteboard.setString(html(doc, images: images), forType: .html) && pasteboard.setString(plainText(doc), forType: .string)
    }

    /// Fits a usual message window.
    private static func width(_ step: Step) -> CGFloat { min(step.canvas.size.width, 640) }

    /// For places that take only text: everything but the pictures.
    static func plainText(_ doc: GuideDocument) -> String {
        let guide = doc.guide
        let numbers = guide.numberLabels()
        var parts = [guide.subject, guide.summary]
        for step in guide.steps { parts += [Exporter.heading(step, numbers: numbers, guide: guide), step.text] }
        return parts.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.joined(separator: "\n\n") + "\n"
    }

    /// Plainer than the web page export: mail apps ignore style sheets, so each part has its own
    /// style, and there are no backgrounds or text colors that would be hard to read in Dark Mode.
    static func html(_ doc: GuideDocument, images: [UUID: String]) -> String {
        let guide = doc.guide
        let numbers = guide.numberLabels()
        var body = guide.subject.isEmpty ? "" : "<h1 style=\"font-size: 26px; margin: 0 0 10px\">\(MarkdownParser.escapeHTML(guide.subject))</h1>\n"
        if !guide.summary.isEmpty { body += styled(MarkdownParser.html(guide.summary, headingOffset: 1)) + "\n" }
        for step in guide.steps {
            let level = min(6, step.level + 2)
            let heading = MarkdownParser.escapeHTML(Exporter.heading(step, numbers: numbers, guide: guide))
            let text = step.text.isEmpty ? "" : styled(MarkdownParser.html(step.text, headingOffset: level)) + "\n"
            var picture = ""
            if let src = images[step.id] {
                let size = step.canvas.size
                let w = width(step)
                let h = size.height * w / max(size.width, 1)
                picture = "<p style=\"margin: 12px 0 20px\"><img src=\"\(src)\" width=\"\(Int(w))\" height=\"\(Int(h))\" "
                    + "style=\"max-width: 100%; height: auto\" alt=\"\(MarkdownParser.escapeHTML(step.altText))\"></p>\n"
            }
            body += "<div style=\"margin-left: \(step.level * 24)px\">\n"
            body += "<h\(level) style=\"color: #1a73d9; font-size: \(step.level == 0 ? 20 : 17)px; margin: 24px 0 8px\">\(heading)</h\(level)>\n"
            body += (step.mediaPosition == .textAbove ? text + picture : picture + text) + "</div>\n"
        }
        return """
        <!DOCTYPE html>
        <html lang="en">
        <head><meta charset="utf-8"><title>\(MarkdownParser.escapeHTML(guide.subject.isEmpty ? "Guide" : guide.subject))</title></head>
        <body>
        <div style="font-family: 'Helvetica Neue', Helvetica, Arial, sans-serif; font-size: 15px; line-height: 1.45">
        \(body)</div>
        </body>
        </html>
        """
    }

    /// Adds styles to the parser's tags. What people typed is escaped, so it can't match these.
    private static func styled(_ html: String) -> String {
        html.replacingOccurrences(of: "<p>", with: "<p style=\"margin: 0 0 10px\">")
            .replacingOccurrences(of: "<pre>", with: "<pre style=\"white-space: pre-wrap; margin: 0 0 10px 12px\">")
            .replacingOccurrences(of: "<code>", with: "<code style=\"font-family: Menlo, Consolas, monospace; font-size: 13px\">")
            .replacingOccurrences(of: "<blockquote>", with: "<blockquote style=\"margin: 0 0 10px; padding-left: 12px; border-left: 3px solid #999999\">")
    }
}
