import AppKit
import SwiftUI

/// A small Markdown block parser. Inline formatting (bold, italic, code, links) is handled by
/// Foundation's `AttributedString(markdown:)`; this covers the block structure around it.
enum MarkdownBlock: Hashable {
    struct Item: Hashable { var text: String; var indent: Int; var number: Int }
    case heading(level: Int, text: String)
    case paragraph(String)
    case list(ordered: Bool, start: Int, items: [Item])
    case code(String)
    case quote(String)
    case rule
}

enum MarkdownParser {
    private static func match(_ line: String, _ pattern: String) -> [String]? {
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) else { return nil }
        return (0..<m.numberOfRanges).map { i in
            Range(m.range(at: i), in: line).map { String(line[$0]) } ?? ""
        }
    }

    static func parse(_ text: String) -> [MarkdownBlock] {
        var blocks: [MarkdownBlock] = []
        var para: [String] = []
        var listOrdered: Bool?
        var listStart = 1
        var items: [MarkdownBlock.Item] = []
        var quote: [String] = []
        var code: [String]?

        func flushPara() { if !para.isEmpty { blocks.append(.paragraph(para.joined(separator: "\n"))); para = [] } }
        func flushList() {
            if let o = listOrdered, !items.isEmpty { blocks.append(.list(ordered: o, start: listStart, items: items)) }
            listOrdered = nil; items = []
        }
        func flushQuote() { if !quote.isEmpty { blocks.append(.quote(quote.joined(separator: "\n"))); quote = [] } }
        func flushAll() { flushPara(); flushList(); flushQuote() }

        for raw in text.components(separatedBy: "\n") {
            let line = raw.replacingOccurrences(of: "\t", with: "    ")
            if var c = code {
                if line.trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                    blocks.append(.code(c.joined(separator: "\n"))); code = nil
                } else { c.append(raw); code = c }
                continue
            }
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") { flushAll(); code = []; continue }
            if trimmed.isEmpty { flushAll(); continue }
            if let m = match(line, #"^(#{1,6})\s+(.*)$"#) {
                flushAll(); blocks.append(.heading(level: m[1].count, text: m[2])); continue
            }
            if match(trimmed, #"^(-{3,}|\*{3,}|_{3,})$"#) != nil { flushAll(); blocks.append(.rule); continue }
            if let m = match(line, #"^>\s?(.*)$"#) { flushPara(); flushList(); quote.append(m[1]); continue }
            if let m = match(line, #"^(\s*)(\d+)[.)]\s+(.*)$"#) {
                flushPara(); flushQuote()
                let indent = m[1].count / 2
                if listOrdered == nil || (indent == 0 && listOrdered == false) {
                    flushList(); listOrdered = true; listStart = Int(m[2]) ?? 1
                }
                items.append(.init(text: m[3], indent: indent, number: Int(m[2]) ?? 1)); continue
            }
            if let m = match(line, #"^(\s*)[-*+]\s+(.*)$"#) {
                flushPara(); flushQuote()
                let indent = m[1].count / 2
                if listOrdered == nil || (indent == 0 && listOrdered == true) {
                    flushList(); listOrdered = false
                }
                items.append(.init(text: m[2], indent: indent, number: 0)); continue
            }
            if !items.isEmpty, line.hasPrefix("  ") {
                items[items.count - 1].text += " " + trimmed; continue
            }
            flushList(); flushQuote()
            para.append(trimmed)
        }
        if let c = code { blocks.append(.code(c.joined(separator: "\n"))) }
        flushAll()
        return blocks
    }

    // MARK: Inline

    static func inline(_ s: String) -> AttributedString {
        (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(s)
    }

    static func escapeHTML(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }

    static func inlineHTML(_ s: String) -> String {
        var out = ""
        let attr = inline(s)
        for run in attr.runs {
            var text = escapeHTML(String(attr[run.range].characters)).replacingOccurrences(of: "\n", with: "<br>")
            if let intent = run.inlinePresentationIntent {
                if intent.contains(.code) { text = "<code>\(text)</code>" }
                if intent.contains(.stronglyEmphasized) { text = "<strong>\(text)</strong>" }
                if intent.contains(.emphasized) { text = "<em>\(text)</em>" }
                if intent.contains(.strikethrough) { text = "<del>\(text)</del>" }
            }
            if let url = run.link { text = "<a href=\"\(escapeHTML(url.absoluteString))\">\(text)</a>" }
            out += text
        }
        return out
    }

    static func html(_ markdown: String, headingOffset: Int = 0) -> String {
        parse(markdown).map { block -> String in
            switch block {
            case let .heading(level, text):
                let l = min(6, level + headingOffset)
                return "<h\(l)>\(inlineHTML(text))</h\(l)>"
            case let .paragraph(t): return "<p>\(inlineHTML(t))</p>"
            case let .code(c): return "<pre><code>\(escapeHTML(c))</code></pre>"
            case let .quote(q): return "<blockquote>\(inlineHTML(q))</blockquote>"
            case .rule: return "<hr>"
            case let .list(ordered, start, items):
                return listHTML(items[...], ordered: ordered, start: start, indent: 0)
            }
        }.joined(separator: "\n")
    }

    private static func listHTML(_ items: ArraySlice<MarkdownBlock.Item>, ordered: Bool, start: Int, indent: Int) -> String {
        let tag = ordered ? "ol" : "ul"
        var out = ordered && start != 1 ? "<ol start=\"\(start)\">" : "<\(tag)>"
        var i = items.startIndex
        while i < items.endIndex {
            let item = items[i]
            out += "<li>\(inlineHTML(item.text))"
            var j = i + 1
            while j < items.endIndex, items[j].indent > indent { j += 1 }
            if j > i + 1 { out += listHTML(items[(i + 1)..<j], ordered: ordered, start: 1, indent: indent + 1) }
            out += "</li>"
            i = j
        }
        return out + "</\(tag)>"
    }

    // MARK: AppKit (used for PDF export)

    static func nsInline(_ s: String, font: NSFont, color: NSColor) -> NSMutableAttributedString {
        let attr = inline(s)
        let out = NSMutableAttributedString()
        let mono = NSFont.monospacedSystemFont(ofSize: font.pointSize * 0.92, weight: .regular)
        for run in attr.runs {
            var f = font
            var attrs: [NSAttributedString.Key: Any] = [.foregroundColor: color]
            if let intent = run.inlinePresentationIntent {
                var traits: NSFontDescriptor.SymbolicTraits = []
                if intent.contains(.stronglyEmphasized) { traits.insert(.bold) }
                if intent.contains(.emphasized) { traits.insert(.italic) }
                if !traits.isEmpty { f = NSFont(descriptor: font.fontDescriptor.withSymbolicTraits(traits), size: font.pointSize) ?? font }
                if intent.contains(.code) {
                    f = mono
                    attrs[.backgroundColor] = NSColor(white: 0.93, alpha: 1)
                }
                if intent.contains(.strikethrough) { attrs[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
            }
            if let url = run.link {
                attrs[.link] = url
                attrs[.foregroundColor] = NSColor.systemBlue
            }
            attrs[.font] = f
            out.append(NSAttributedString(string: String(attr[run.range].characters), attributes: attrs))
        }
        return out
    }
}

// MARK: - SwiftUI preview

struct MarkdownPreview: View {
    let markdown: String
    var fontSize: CGFloat = 14

    var body: some View {
        let blocks = MarkdownParser.parse(markdown)
        VStack(alignment: .leading, spacing: 8) {
            if blocks.isEmpty {
                Text("No text yet").foregroundStyle(.secondary)
            }
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                blockView(block)
            }
        }
        .font(.system(size: fontSize))
        .frame(maxWidth: .infinity, alignment: .leading)
        .textSelection(.enabled)
    }

    @ViewBuilder
    private func blockView(_ block: MarkdownBlock) -> some View {
        switch block {
        case let .heading(level, text):
            Text(MarkdownParser.inline(text))
                .font(.system(size: fontSize * (level == 1 ? 1.6 : level == 2 ? 1.35 : 1.15), weight: .bold))
                .accessibilityAddTraits(.isHeader)
        case let .paragraph(t):
            Text(MarkdownParser.inline(t))
        case let .code(c):
            Text(c).font(.system(size: fontSize * 0.92, design: .monospaced))
                .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 6))
        case let .quote(q):
            Text(MarkdownParser.inline(q)).foregroundStyle(.secondary)
                .padding(.leading, 10)
                .overlay(alignment: .leading) { Rectangle().fill(.tertiary).frame(width: 3) }
        case .rule:
            Divider()
        case let .list(ordered, _, items):
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(numbered(items, ordered: ordered).enumerated()), id: \.offset) { _, entry in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(entry.marker).monospacedDigit().foregroundStyle(.secondary)
                            .frame(minWidth: 18, alignment: .trailing)
                        Text(MarkdownParser.inline(entry.item.text))
                    }
                    .padding(.leading, CGFloat(entry.item.indent) * 20)
                }
            }
        }
    }

    private func numbered(_ items: [MarkdownBlock.Item], ordered: Bool) -> [(marker: String, item: MarkdownBlock.Item)] {
        var counts: [Int: Int] = [:]
        return items.map { item in
            for k in counts.keys where k > item.indent { counts[k] = nil }
            let n = (counts[item.indent] ?? (item.indent == 0 ? item.number - 1 : 0)) + 1
            counts[item.indent] = n
            return (ordered ? "\(n)." : "•", item)
        }
    }
}
