import AppKit
import SwiftUI

/// A plain-text Markdown editor with light syntax styling. It grows with its content, so it
/// sits inside the step's scroll view, and it answers the Markdown menu commands.
struct MarkdownEditor: NSViewRepresentable {
    @Binding var text: String
    var fontSize: CGFloat
    var accessibilityLabel: String
    var placeholder: String = "Write instructions in Markdown…"
    /// False for plain text (alt text): no Markdown styling and no Markdown menu commands.
    var markdown = true
    var accessibilityHelp = "Markdown text. Use the Markdown menu for bold, italic, code, links and lists."

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> MarkdownTextView {
        // TextKit 1, the same layout the height measurement uses.
        let tv = MarkdownTextView(usingTextLayoutManager: false)
        tv.delegate = context.coordinator
        tv.isRichText = false
        // The guide's history includes typing. The text view's own would be applied to whichever step is
        // showing by then, which could crash.
        tv.allowsUndo = false
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.isAutomaticTextReplacementEnabled = false
        tv.drawsBackground = false
        tv.textContainerInset = NSSize(width: 4, height: 6)
        tv.textContainer?.widthTracksTextView = true
        tv.isVerticallyResizable = false
        tv.placeholder = placeholder
        tv.setAccessibilityLabel(accessibilityLabel)
        tv.setAccessibilityHelp(accessibilityHelp)
        tv.markdown = markdown
        tv.baseFontSize = fontSize
        tv.string = text
        tv.restyle()
        return tv
    }

    func updateNSView(_ tv: MarkdownTextView, context: Context) {
        context.coordinator.parent = self
        if tv.string != text {
            // Undo: the cursor goes where the text changed.
            let old = tv.string as NSString, new = text as NSString
            let most = min(old.length, new.length)
            var tail = 0
            while tail < most, old.character(at: old.length - 1 - tail) == new.character(at: new.length - 1 - tail) { tail += 1 }
            tv.string = text
            let end = new.length - tail
            tv.setSelectedRange(NSRange(location: tail > 0 ? new.rangeOfComposedCharacterSequence(at: end).location : end, length: 0))
            tv.restyle()
            tv.invalidateIntrinsicContentSize()
        }
        if tv.baseFontSize != fontSize {
            tv.baseFontSize = fontSize
            tv.restyle()
            tv.invalidateIntrinsicContentSize()
        }
        tv.setAccessibilityLabel(accessibilityLabel)
    }

    /// Measures on a copy of the text, never the live text container: SwiftUI asks at several
    /// trial widths, and resizing the live container to one of them left the text wrapping
    /// at that width (short lines) and the box sized for the wrong height (text spilling out).
    func sizeThatFits(_ proposal: ProposedViewSize, nsView tv: MarkdownTextView, context: Context) -> CGSize? {
        var width = proposal.width ?? 400
        if !width.isFinite { width = 400 }
        width = max(width, 40)
        let h = tv.heightNeeded(forWidth: width)
        return CGSize(width: width, height: max(h, tv.baseFontSize * 3))
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: MarkdownEditor
        init(_ p: MarkdownEditor) { parent = p }

        func textDidChange(_ n: Notification) {
            guard let tv = n.object as? MarkdownTextView else { return }
            parent.text = tv.string
            tv.restyle()
            tv.invalidateIntrinsicContentSize()
        }

        /// Alt text stays on one line: line breaks and tabs in what's pasted or dropped become spaces.
        func textView(_ tv: NSTextView, shouldChangeTextIn range: NSRange, replacementString new: String?) -> Bool {
            let breaks = CharacterSet.newlines.union(CharacterSet(charactersIn: "\t"))
            guard !parent.markdown, let new, new.rangeOfCharacter(from: breaks) != nil else { return true }
            let clean = new.components(separatedBy: breaks).filter { !$0.isEmpty }.joined(separator: " ")
            if !clean.isEmpty || range.length > 0 { tv.insertText(clean, replacementRange: range) }
            return false
        }
    }
}

final class MarkdownTextView: NSTextView {
    var baseFontSize: CGFloat = 14
    var markdown = true

    /// Plain-text editors don't answer the Markdown menu, so its items are disabled there.
    override func responds(to aSelector: Selector!) -> Bool {
        if !markdown, let s = aSelector, NSStringFromSelector(s).hasPrefix("md") { return false }
        return super.responds(to: aSelector)
    }
    var placeholder = ""

    private var measureCache: (width: CGFloat, text: String, fontSize: CGFloat, height: CGFloat)?

    /// The height the text needs at a given view width, laid out on a separate copy.
    func heightNeeded(forWidth width: CGFloat) -> CGFloat {
        if let c = measureCache, c.width == width, c.fontSize == baseFontSize, c.text == string { return c.height }
        let storage = NSTextStorage(attributedString: textStorage ?? NSAttributedString(string: string))
        let lm = NSLayoutManager()
        let tc = NSTextContainer(size: NSSize(width: max(width - textContainerInset.width * 2, 1),
                                              height: .greatestFiniteMagnitude))
        tc.lineFragmentPadding = textContainer?.lineFragmentPadding ?? 5
        lm.addTextContainer(tc)
        storage.addLayoutManager(lm)
        lm.ensureLayout(for: tc)
        var used = lm.usedRect(for: tc).height
        if storage.length == 0 || string.hasSuffix("\n") { used = max(used, lm.extraLineFragmentRect.maxY) }
        let h = ceil(used) + textContainerInset.height * 2
        measureCache = (width, string, baseFontSize, h)
        return h
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        if string.isEmpty, !placeholder.isEmpty {
            NSAttributedString(string: placeholder, attributes: [
                .font: NSFont.systemFont(ofSize: baseFontSize),
                .foregroundColor: NSColor.placeholderTextColor,
            ]).draw(at: NSPoint(x: textContainerInset.width + 5, y: textContainerInset.height))
        }
    }

    override func becomeFirstResponder() -> Bool { needsDisplay = true; return super.becomeFirstResponder() }

    /// Styles headings, emphasis, code and list markers without changing the text.
    func restyle() {
        guard let storage = textStorage else { return }
        let full = NSRange(location: 0, length: storage.length)
        let base = NSFont.systemFont(ofSize: baseFontSize)
        storage.beginEditing()
        storage.setAttributes([.font: base, .foregroundColor: NSColor.textColor], range: full)
        guard markdown else {
            storage.endEditing()
            typingAttributes = [.font: base, .foregroundColor: NSColor.textColor]
            return
        }
        func apply(_ pattern: String, _ attrs: [NSAttributedString.Key: Any], group: Int = 0, options: NSRegularExpression.Options = [.anchorsMatchLines]) {
            guard let re = try? NSRegularExpression(pattern: pattern, options: options) else { return }
            for m in re.matches(in: storage.string, range: full) { storage.addAttributes(attrs, range: m.range(at: group)) }
        }
        let bold = NSFont.systemFont(ofSize: baseFontSize, weight: .bold)
        apply(#"^#{1,6}\s.*$"#, [.font: NSFont.systemFont(ofSize: baseFontSize * 1.25, weight: .bold)])
        apply(#"\*\*[^*\n]+\*\*"#, [.font: bold])
        apply(#"(?<![*\w])\*[^*\n]+\*(?!\*)"#, [.font: NSFontManager.shared.convert(base, toHaveTrait: .italicFontMask)])
        apply(#"`[^`\n]+`"#, [.font: NSFont.monospacedSystemFont(ofSize: baseFontSize * 0.95, weight: .regular),
                              .foregroundColor: NSColor.systemPink])
        apply(#"^```[\s\S]*?^```"#, [.font: NSFont.monospacedSystemFont(ofSize: baseFontSize * 0.95, weight: .regular)])
        apply(#"^\s*(\d+[.)]|[-*+])\s"#, [.foregroundColor: NSColor.secondaryLabelColor], group: 1)
        apply(#"\[[^\]]*\]\([^)]*\)"#, [.foregroundColor: NSColor.linkColor])
        storage.endEditing()
        typingAttributes = [.font: base, .foregroundColor: NSColor.textColor]
    }

    // MARK: Markdown commands (sent through the responder chain by the Markdown menu)

    private func replace(_ range: NSRange, with s: String, select: NSRange? = nil) {
        guard shouldChangeText(in: range, replacementString: s) else { return }
        textStorage?.replaceCharacters(in: range, with: s)
        didChangeText()
        setSelectedRange(select ?? NSRange(location: range.location + (s as NSString).length, length: 0))
    }

    private func wrap(_ before: String, _ after: String, placeholder: String) {
        let r = selectedRange()
        let ns = string as NSString
        let inner = r.length > 0 ? ns.substring(with: r) : placeholder
        let new = before + inner + after
        let innerStart = r.location + (before as NSString).length
        replace(r, with: new, select: NSRange(location: innerStart, length: (inner as NSString).length))
    }

    @objc func mdBold(_ sender: Any?) { wrap("**", "**", placeholder: "bold text") }
    @objc func mdItalic(_ sender: Any?) { wrap("*", "*", placeholder: "italic text") }
    @objc func mdCode(_ sender: Any?) {
        let ns = string as NSString
        let r = selectedRange()
        if r.length > 0, ns.substring(with: r).contains("\n") { wrap("```\n", "\n```", placeholder: "") }
        else { wrap("`", "`", placeholder: "code") }
    }
    @objc func mdLink(_ sender: Any?) {
        let r = selectedRange()
        let ns = string as NSString
        let label = r.length > 0 ? ns.substring(with: r) : "link text"
        let new = "[\(label)](https://)"
        replace(r, with: new, select: NSRange(location: r.location + (label as NSString).length + 3, length: 8))
    }
    /// In the alt text box, Tab and Shift-Tab go to the next and previous fields.
    override func insertTab(_ sender: Any?) {
        if markdown { super.insertTab(sender) } else { window?.selectKeyView(following: self) }
    }
    override func insertBacktab(_ sender: Any?) {
        if markdown { super.insertBacktab(sender) } else { window?.selectKeyView(preceding: self) }
    }

    /// Return in a list item starts the next item ("2. " after "1. ", "- " after "- ").
    /// Return on an empty item ends the list, removing the marker.
    override func insertNewline(_ sender: Any?) {
        guard markdown else { return }   // Alt text stays on one line.
        let ns = string as NSString
        let sel = selectedRange()
        let lineStart = ns.lineRange(for: NSRange(location: sel.location, length: 0)).location
        let before = ns.substring(with: NSRange(location: lineStart, length: sel.location - lineStart))
        let item = try! NSRegularExpression(pattern: #"^(\s*)(?:(\d+)([.)])|([-*+]))(\s+)(.*)$"#)
        guard let m = item.firstMatch(in: before, range: NSRange(location: 0, length: (before as NSString).length)) else {
            return super.insertNewline(sender)
        }
        let b = before as NSString
        func group(_ i: Int) -> String? { m.range(at: i).location == NSNotFound ? nil : b.substring(with: m.range(at: i)) }
        let indent = group(1) ?? "", space = group(5) ?? " ", content = group(6) ?? ""
        let rest = ns.substring(with: NSRange(location: sel.location, length: ns.lineRange(for: sel).upperBound - sel.location))
        if content.trimmingCharacters(in: .whitespaces).isEmpty,
           rest.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            // An empty item ends the list: the marker goes, leaving a blank line so the text
            // that follows isn't read as part of the last item.
            replace(NSRange(location: lineStart, length: sel.upperBound - lineStart), with: "\n")
            return
        }
        let marker: String
        if let n = group(2).flatMap({ Int($0) }) { marker = "\(n + 1)\(group(3) ?? ".")" }
        else { marker = group(4) ?? "-" }
        replace(sel, with: "\n" + indent + marker + space)
    }

    @objc func mdNumberedList(_ sender: Any?) { prefixLines { "\($0 + 1). " } }
    @objc func mdBulletList(_ sender: Any?) { prefixLines { _ in "- " } }

    private func prefixLines(_ prefix: (Int) -> String) {
        let ns = string as NSString
        let lineRange = ns.lineRange(for: selectedRange())
        var lines = ns.substring(with: lineRange).components(separatedBy: "\n")
        let trailing = lines.last == "" ? lines.removeLast() : nil
        let marker = try! NSRegularExpression(pattern: #"^\s*(\d+[.)]|[-*+])\s+"#)
        lines = lines.enumerated().map { i, line in
            let stripped = marker.stringByReplacingMatches(in: line, range: NSRange(location: 0, length: (line as NSString).length), withTemplate: "")
            return prefix(i) + stripped
        }
        var new = lines.joined(separator: "\n")
        if trailing != nil { new += "\n" }
        replace(lineRange, with: new)
    }
}
