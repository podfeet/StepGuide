import AppKit
import SwiftUI

// MARK: - Topics

/// One help topic, read from a Markdown file in the app's Help folder. A file starts with
/// `# Title`, then `Section:` and `Summary:` lines, a blank line and the body.
/// Files are listed in name order, and sections in the order they first appear.
struct HelpTopic: Identifiable, Hashable {
    let id: String
    let title: String
    let section: String
    let summary: String
    let body: String
}

enum HelpLibrary {
    static var folder: URL? {
        Bundle.main.resourceURL.map { $0.appendingPathComponent("Help") }
    }

    static let topics: [HelpTopic] = {
        guard let dir = folder?.appendingPathComponent("topics"),
              let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
        else { return [] }
        return files.filter { $0.pathExtension == "md" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
            .compactMap(parse)
    }()

    static var sections: [(name: String, topics: [HelpTopic])] {
        var order: [String] = []
        for t in topics where !order.contains(t.section) { order.append(t.section) }
        return order.map { s in (s, topics.filter { $0.section == s }) }
    }

    static func topic(_ id: String) -> HelpTopic? { topics.first { $0.id == id } }

    private static func parse(_ url: URL) -> HelpTopic? {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        var lines = text.components(separatedBy: "\n")[...]
        var title = "", section = "Help", summary = ""
        while let line = lines.first {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("# "), title.isEmpty { title = String(t.dropFirst(2)) }
            else if t.lowercased().hasPrefix("section:") { section = t.dropFirst(8).trimmingCharacters(in: .whitespaces) }
            else if t.lowercased().hasPrefix("summary:") { summary = t.dropFirst(8).trimmingCharacters(in: .whitespaces) }
            else if t.isEmpty, !title.isEmpty { lines = lines.dropFirst(); break }
            lines = lines.dropFirst()
        }
        // "01-getting-started.md" → "getting-started"
        let name = url.deletingPathExtension().lastPathComponent
        let id = name.drop { $0.isNumber || $0 == "-" }
        return HelpTopic(id: String(id), title: title, section: section, summary: summary,
                         body: lines.joined(separator: "\n"))
    }

    /// Topics containing every word of the query, best matches (in the title) first.
    static func search(_ query: String) -> [HelpTopic] {
        let words = query.lowercased().split(separator: " ").map(String.init)
        guard !words.isEmpty else { return [] }
        func has(_ s: String) -> Bool {
            let l = s.lowercased()
            return words.allSatisfy { l.localizedStandardContains($0) }
        }
        let hits = topics.filter { has($0.title + " " + $0.summary + " " + $0.body) }
        return hits.filter { has($0.title) } + hits.filter { !has($0.title) }
    }
}

// MARK: - Window

@MainActor @Observable
final class HelpNavigator {
    static let shared = HelpNavigator()
    var query = ""
    /// Topics opened, most recent last. Empty shows the list of topics (or search results).
    var history: [String] = []
    var current: HelpTopic? { history.last.flatMap(HelpLibrary.topic) }

    func open(_ id: String) {
        guard HelpLibrary.topic(id) != nil else { return }
        history.append(id)
    }
    func back() { if !history.isEmpty { history.removeLast() } }
}

struct HelpView: View {
    @State private var nav = HelpNavigator.shared
    @FocusState private var searchFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            topBar
            Divider()
            ScrollView {
                Group {
                    if let topic = nav.current {
                        HelpArticleView(topic: topic)
                    } else if !nav.query.trimmingCharacters(in: .whitespaces).isEmpty {
                        results
                    } else {
                        home
                    }
                }
                .padding(.horizontal, 32)
                .padding(.vertical, 24)
                .frame(maxWidth: 860, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .id(nav.history.last ?? "home")
        }
        .frame(minWidth: 520, minHeight: 420)
        .environment(\.openURL, OpenURLAction { url in
            // Links between topics are written help:topic-name.
            if url.scheme == "help" {
                nav.open(url.host ?? url.absoluteString.replacingOccurrences(of: "help:", with: ""))
                return .handled
            }
            return .systemAction
        })
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            Button { nav.back() } label: {
                Image(systemName: "chevron.backward").font(.title3.weight(.semibold))
            }
            .buttonStyle(.borderless)
            .disabled(nav.history.isEmpty)
            .keyboardShortcut("[", modifiers: .command)
            .help("Back")
            .accessibilityLabel("Back")

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").font(.title3).foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                TextField("Search Help", text: $nav.query)
                    .textFieldStyle(.plain)
                    .font(.title3)
                    .focused($searchFocused)
                    .accessibilityLabel("Search Help")
                    .onChange(of: nav.query) { if !nav.query.isEmpty { nav.history.removeAll() } }
                if !nav.query.isEmpty {
                    Button { nav.query = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.borderless)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Clear search")
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(Capsule().fill(Color(nsColor: .controlBackgroundColor)))
            .overlay(Capsule().strokeBorder(Color(nsColor: .separatorColor)))
            .shadow(color: .black.opacity(0.06), radius: 4, y: 1)
            .frame(maxWidth: 520)
            Spacer(minLength: 0)
        }
        // Room for the window's close, minimize and zoom buttons.
        .padding(.leading, 84)
        .padding(.trailing, 16)
        .frame(height: 64)
        .background(Button("") { searchFocused = true }.keyboardShortcut("f").hidden())
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 72, height: 72)
            VStack(alignment: .leading, spacing: -4) {
                Text("STEP")
                    .font(.system(size: 22, weight: .regular))
                    .tracking(7)
                Text("GUIDE")
                    .font(.system(size: 44, weight: .heavy))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("StepGuide Help")
        .accessibilityAddTraits(.isHeader)
        .padding(.bottom, 24)
    }

    private var home: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            if HelpLibrary.topics.isEmpty {
                Text("The help files couldn't be found.").foregroundStyle(.secondary)
            }
            ForEach(HelpLibrary.sections, id: \.name) { section in
                Text(section.name)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.top, 20)
                    .padding(.bottom, 10)
                    .accessibilityAddTraits(.isHeader)
                Divider()
                ForEach(section.topics) { topicRow($0) }
            }
        }
    }

    private var results: some View {
        let found = HelpLibrary.search(nav.query)
        return VStack(alignment: .leading, spacing: 0) {
            Text(found.isEmpty ? "No topics match “\(nav.query)”" : "\(found.count) topic\(found.count == 1 ? "" : "s") found")
                .font(.title3.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.bottom, 10)
                .accessibilityAddTraits(.isHeader)
            Divider()
            ForEach(found) { topicRow($0) }
        }
    }

    private func topicRow(_ t: HelpTopic) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { nav.open(t.id) } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(t.title).font(.title2).foregroundStyle(.primary)
                    Text(t.summary).font(.body).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(t.title)
            .accessibilityHint(t.summary)
            Divider()
        }
    }
}

// MARK: - Article

struct HelpArticleView: View {
    let topic: HelpTopic
    @AppStorage("editorFontSize") private var fontSize = 14.0

    /// The body split into Markdown text and pictures (a line of its own: `![alt](images/x.png)`).
    private enum Part: Hashable { case text(String), image(alt: String, path: String) }

    private var parts: [Part] {
        var out: [Part] = [], buffer: [String] = []
        func flush() {
            let t = buffer.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty { out.append(.text(t)) }
            buffer = []
        }
        let re = try! NSRegularExpression(pattern: #"^!\[([^\]]*)\]\(([^)]+)\)\s*$"#)
        for line in topic.body.components(separatedBy: "\n") {
            let t = line.trimmingCharacters(in: .whitespaces)
            if let m = re.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)),
               let a = Range(m.range(at: 1), in: t), let p = Range(m.range(at: 2), in: t) {
                flush()
                out.append(.image(alt: String(t[a]), path: String(t[p])))
            } else {
                buffer.append(line)
            }
        }
        flush()
        return out
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(topic.title)
                .font(.system(size: 30, weight: .bold))
                .accessibilityAddTraits(.isHeader)
            if !topic.summary.isEmpty {
                Text(topic.summary).font(.title3).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(parts, id: \.self) { part in
                switch part {
                case let .text(md):
                    MarkdownPreview(markdown: md, fontSize: max(14, fontSize))
                case let .image(alt, path):
                    HelpPicture(alt: alt, path: path)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct HelpPicture: View {
    let alt: String
    let path: String

    var body: some View {
        if let url = HelpLibrary.folder?.appendingPathComponent(path), let img = NSImage(contentsOf: url) {
            Image(nsImage: img)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(maxWidth: img.size.width)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color(nsColor: .separatorColor)))
                .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
                .padding(.vertical, 6)
                .accessibilityLabel(alt)
                .accessibilityAddTraits(.isImage)
        }
    }
}
