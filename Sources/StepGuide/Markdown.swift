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
            InlineMarkdownText(text)
                .font(.system(size: fontSize * (level == 1 ? 1.6 : level == 2 ? 1.35 : 1.15), weight: .bold))
                .accessibilityAddTraits(.isHeader)
        case let .paragraph(t):
            InlineMarkdownText(t)
        case let .code(c):
            Text(c).font(.system(size: fontSize * 0.92, design: .monospaced))
                .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 6))
        case let .quote(q):
            InlineMarkdownText(q).foregroundStyle(.secondary)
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
                        InlineMarkdownText(entry.item.text)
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

/// Inline Markdown text whose links show the pointing-hand cursor, as links do elsewhere on the Mac.
/// SwiftUI's Text opens links but keeps the text cursor, so each link gets a clear hover area
/// placed from the text's own layout. VoiceOver still reads and follows the link in the text.
struct InlineMarkdownText: View {
    let attributed: AttributedString
    @Environment(\.openURL) private var openURL

    init(_ markdown: String) { attributed = MarkdownParser.inline(markdown) }

    private struct LinkTag: TextAttribute { let url: URL }

    private struct LinkArea: Identifiable {
        let id: Int
        let rect: CGRect
        let url: URL
    }

    var body: some View {
        if attributed.runs.contains(where: { $0.link != nil }) {
            tagged
                .overlayPreferenceValue(Text.LayoutKey.self) { layouts in
                    GeometryReader { proxy in
                        ForEach(areas(layouts, proxy)) { area in
                            Color.clear
                                .contentShape(Rectangle())
                                .frame(width: area.rect.width, height: area.rect.height)
                                .position(x: area.rect.midX, y: area.rect.midY)
                                .pointerStyle(.link)
                                .onTapGesture { openURL(area.url) }
                                .accessibilityHidden(true)
                        }
                    }
                }
        } else {
            Text(attributed)
        }
    }

    /// The same text, with each link run marked so its place can be found in the layout.
    private var tagged: Text {
        attributed.runs.reduce(Text(verbatim: "")) { text, run in
            let piece = Text(AttributedString(attributed[run.range]))
            guard let url = run.link else { return text + piece }
            return text + piece.customAttribute(LinkTag(url: url))
        }
    }

    private func areas(_ layouts: [Text.LayoutKey.AnchoredLayout], _ proxy: GeometryProxy) -> [LinkArea] {
        var result: [LinkArea] = []
        for anchored in layouts {
            let origin = proxy[anchored.origin]
            for line in anchored.layout {
                for run in line {
                    guard let tag = run[LinkTag.self] else { continue }
                    let r = run.typographicBounds.rect.offsetBy(dx: origin.x, dy: origin.y)
                    result.append(LinkArea(id: result.count, rect: r, url: tag.url))
                }
            }
        }
        return result
    }
}
