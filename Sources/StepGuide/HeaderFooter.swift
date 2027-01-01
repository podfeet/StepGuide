import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// How PDF pages look: the title block, the header and the footer. Saved in the app's settings (like the other
/// export options), so it's used for every guide until it's changed.
struct HeaderFooter: Codable, Equatable {
    enum Position: String, Codable, CaseIterable {
        case none, headerLeft, headerCenter, headerRight, footerLeft, footerCenter, footerRight
        var displayName: String {
            switch self {
            case .none: "Don't show"
            case .headerLeft: "Header, left"
            case .headerCenter: "Header, center"
            case .headerRight: "Header, right"
            case .footerLeft: "Footer, left"
            case .footerCenter: "Footer, center"
            case .footerRight: "Footer, right"
            }
        }
        static let header: [Position] = [.headerLeft, .headerCenter, .headerRight]
        static let footer: [Position] = [.footerLeft, .footerCenter, .footerRight]
    }

    enum NumberStyle: String, Codable, CaseIterable {
        case plain, page, ofTotal, pageOfTotal
        func text(_ n: Int, of total: Int) -> String {
            switch self {
            case .plain: "\(n)"
            case .page: "Page \(n)"
            case .ofTotal: "\(n) of \(total)"
            case .pageOfTotal: "Page \(n) of \(total)"
            }
        }
        var needsTotal: Bool { self == .ofTotal || self == .pageOfTotal }
    }

    var title = Position.headerLeft
    var customText = ""
    var custom = Position.none
    var number = Position.footerRight
    var numberStyle = NumberStyle.plain
    /// Where the guide's version goes. The version itself is saved in the guide.
    var version = Position.footerLeft
    var icon = Position.none
    /// The first page has the guide's title banner, so the header normally starts on page 2.
    var headerOnFirstPage = false
    /// The block behind the guide's title; nil for the usual dark gray.
    var titleBlockColor: RGBA?
    /// Shows the icon beside the title too.
    var iconInTitleBlock = false
    /// Step headings use the title block's color; otherwise they're blue.
    var headingsMatchTitleBlock = true

    static let usualTitleBlockColor = RGBA(r: 0.25, g: 0.25, b: 0.25, a: 1)

    init() {}

    /// Settings saved by an older version may lack newer options; those get their defaults.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = HeaderFooter()
        title = (try? c.decode(Position.self, forKey: .title)) ?? d.title
        customText = (try? c.decode(String.self, forKey: .customText)) ?? d.customText
        custom = (try? c.decode(Position.self, forKey: .custom)) ?? d.custom
        number = (try? c.decode(Position.self, forKey: .number)) ?? d.number
        numberStyle = (try? c.decode(NumberStyle.self, forKey: .numberStyle)) ?? d.numberStyle
        version = (try? c.decode(Position.self, forKey: .version)) ?? d.version
        icon = (try? c.decode(Position.self, forKey: .icon)) ?? d.icon
        headerOnFirstPage = (try? c.decode(Bool.self, forKey: .headerOnFirstPage)) ?? d.headerOnFirstPage
        titleBlockColor = try? c.decode(RGBA.self, forKey: .titleBlockColor)
        iconInTitleBlock = (try? c.decode(Bool.self, forKey: .iconInTitleBlock)) ?? d.iconInTitleBlock
        headingsMatchTitleBlock = (try? c.decode(Bool.self, forKey: .headingsMatchTitleBlock)) ?? d.headingsMatchTitleBlock
    }

    // MARK: Saving

    static let key = "pdfHeaderFooter"
    /// The icon itself (PNG), kept in settings so moving the original file doesn't lose it.
    static let iconKey = "pdfHeaderFooterIcon"

    static func decode(_ data: Data?) -> HeaderFooter {
        data.flatMap { try? JSONDecoder().decode(HeaderFooter.self, from: $0) } ?? HeaderFooter()
    }
    var encoded: Data { (try? JSONEncoder().encode(self)) ?? Data() }

    /// A PNG of the picture no more than 512 pixels on its longer side.
    static func iconPNG(from url: URL) -> Data? {
        guard let image = NSImage(contentsOf: url), image.size.width > 0, image.size.height > 0 else { return nil }
        let pixels = image.representations.map { max($0.pixelsWide, $0.pixelsHigh) }.max() ?? 0
        // Drawings such as SVG and PDF have no pixels of their own; draw those at full size.
        let longest = pixels > 0 ? min(512, CGFloat(pixels)) : 512
        let k = longest / max(image.size.width, image.size.height)
        let w = max(1, Int(image.size.width * k)), h = max(1, Int(image.size.height * k))
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSGraphicsContext.current?.imageInterpolation = .high
        image.draw(in: NSRect(x: 0, y: 0, width: w, height: h))
        return rep.representation(using: .png, properties: [:])
    }

    // MARK: Drawing

    /// Draws the header or the footer of one page, in a context whose origin is at the top left.
    @MainActor
    func draw(_ band: [Position], midY: CGFloat, page: CGRect, margin: CGFloat, guideTitle: String, guideVersion: String?,
              pageNumber: Int, total: Int, icon iconImage: CGImage?, ctx: CGContext) {
        let width = page.width - margin * 2
        let used = band.filter { !content(at: $0, guideTitle: guideTitle, guideVersion: guideVersion, pageNumber: pageNumber, total: total).isEmpty
                                 || (icon == $0 && iconImage != nil) }
        // Share the line so long text is cut short instead of running into its neighbor.
        let room = used.count <= 1 ? width : used.contains(band[1]) ? width / 3 - 8 : width / 2 - 8

        for position in used {
            var iconSize = CGSize.zero
            if icon == position, let img = iconImage {
                let k = min(24 / CGFloat(img.height), min(140, room) / CGFloat(img.width))
                iconSize = CGSize(width: CGFloat(img.width) * k, height: CGFloat(img.height) * k)
            }
            let style = NSMutableParagraphStyle()
            style.lineBreakMode = .byTruncatingTail
            let text = NSMutableAttributedString(attributedString: content(at: position, guideTitle: guideTitle, guideVersion: guideVersion, pageNumber: pageNumber, total: total))
            text.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: text.length))
            let gap: CGFloat = iconSize.width > 0 && text.length > 0 ? 6 : 0
            let natural = text.size()
            let textWidth = max(0, min(ceil(natural.width) + 1, room - iconSize.width - gap))
            let total = iconSize.width + gap + textWidth
            var x = margin
            if position == band[1] { x = margin + (width - total) / 2 }
            if position == band[2] { x = margin + width - total }
            if iconSize.width > 0, let img = iconImage {
                ctx.saveGState()
                ctx.interpolationQuality = .high
                CanvasRenderer.drawImage(img, in: CGRect(x: x, y: midY - iconSize.height / 2, width: iconSize.width, height: iconSize.height), ctx: ctx)
                ctx.restoreGState()
                x += iconSize.width + gap
            }
            if text.length > 0 {
                let h = ceil(natural.height)
                CanvasRenderer.withFlippedAppKit(ctx) {
                    text.draw(with: CGRect(x: x, y: midY - h / 2, width: textWidth, height: h),
                              options: [.usesLineFragmentOrigin, .usesFontLeading, .truncatesLastVisibleLine])
                }
            }
        }
    }

    /// The text in one place. Items that share a place are separated by dots.
    private func content(at position: Position, guideTitle: String, guideVersion: String?, pageNumber: Int, total: Int) -> NSAttributedString {
        let plain: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 9), .foregroundColor: NSColor.gray]
        var parts: [NSAttributedString] = []
        if title == position {
            parts.append(NSAttributedString(string: guideTitle.uppercased(), attributes: [
                .font: NSFont.systemFont(ofSize: 8, weight: .medium), .foregroundColor: NSColor.gray, .kern: 0.8]))
        }
        let own = customText.trimmingCharacters(in: .whitespacesAndNewlines)
        if custom == position, !own.isEmpty { parts.append(NSAttributedString(string: own, attributes: plain)) }
        if version == position, let guideVersion { parts.append(NSAttributedString(string: guideVersion, attributes: plain)) }
        if number == position { parts.append(NSAttributedString(string: numberStyle.text(pageNumber, of: total), attributes: plain)) }
        let out = NSMutableAttributedString()
        for (i, p) in parts.enumerated() {
            if i > 0 { out.append(NSAttributedString(string: "  ·  ", attributes: plain)) }
            out.append(p)
        }
        return out
    }
}

private extension NSAttributedString {
    var isEmpty: Bool { length == 0 }
}

// MARK: - Controls

/// Shared by Settings and the PDF preview. Every change is saved, and shows in the preview.
struct HeaderFooterControls: View {
    @AppStorage(HeaderFooter.key) private var saved: Data?
    @AppStorage(HeaderFooter.iconKey) private var iconData: Data?
    var sectionPrefix = ""
    @State private var text = ""
    @State private var pending: Task<Void, Never>?
    @State private var color = HeaderFooter.usualTitleBlockColor.color
    @State private var pendingColor: Task<Void, Never>?

    private var settings: HeaderFooter { HeaderFooter.decode(saved) }

    private func binding<T>(_ path: WritableKeyPath<HeaderFooter, T>) -> Binding<T> {
        Binding(get: { settings[keyPath: path] }, set: { v in
            var s = settings
            s[keyPath: path] = v
            saved = s.encoded
        })
    }

    private func positionPicker(_ label: String, _ path: WritableKeyPath<HeaderFooter, HeaderFooter.Position>) -> some View {
        Picker(label, selection: binding(path)) {
            Text(HeaderFooter.Position.none.displayName).tag(HeaderFooter.Position.none)
            Divider()
            ForEach(HeaderFooter.Position.header, id: \.self) { Text($0.displayName).tag($0) }
            Divider()
            ForEach(HeaderFooter.Position.footer, id: \.self) { Text($0.displayName).tag($0) }
        }
    }

    var body: some View {
        Group {
            Section(sectionPrefix + "Title Block") {
                HStack {
                    ColorPicker("Color", selection: $color, supportsOpacity: false)
                        .accessibilityValue(RGBA(color).name)
                        .onChange(of: color) { saveColorSoon() }
                    if settings.titleBlockColor != nil {
                        Button("Reset") { resetColor() }
                            .accessibilityLabel("Reset title block color")
                            .help("Go back to dark gray")
                    }
                }
                Toggle("Headings match this color", isOn: binding(\.headingsMatchTitleBlock))
                    .help("Light colors are darkened for headings, so they can be read on a white page. When this is off, headings are blue.")
                iconPicture
                Toggle("Show the logo beside the title", isOn: binding(\.iconInTitleBlock))
                    .disabled(iconData == nil)
            }
            Section(sectionPrefix + "Header and Footer") { headerAndFooter }
        }
        .onAppear {
            text = settings.customText
            color = (settings.titleBlockColor ?? HeaderFooter.usualTitleBlockColor).color
        }
        .onDisappear { saveText(); saveColor() }
    }

    private var iconPicture: some View {
        LabeledContent("Logo or icon") {
            HStack {
                if let iconData, let image = NSImage(data: iconData) {
                    Image(nsImage: image).resizable().scaledToFit().frame(maxWidth: 90, maxHeight: 24)
                        .accessibilityLabel("Your logo")
                }
                Button(iconData == nil ? "Choose…" : "Change…") { chooseIcon() }
                    .accessibilityLabel(iconData == nil ? "Choose logo" : "Change logo")
                if iconData != nil {
                    Button("Remove") { iconData = nil }.accessibilityLabel("Remove logo")
                }
            }
        }
    }

    @ViewBuilder private var headerAndFooter: some View {
            positionPicker("Guide title", \.title)

            positionPicker("Page number", \.number)
            if settings.number != .none {
                Picker("Page number style", selection: binding(\.numberStyle)) {
                    ForEach(HeaderFooter.NumberStyle.allCases, id: \.self) { Text($0.text(1, of: 5)).tag($0) }
                }
            }

            positionPicker("Version", \.version)
                .help("Shown when the guide has a version. To give it one, click the guide's name at the top of the sidebar and type it in the inspector.")

            positionPicker("Your own text", \.custom)
            if settings.custom != .none {
                TextField("Text", text: $text, prompt: Text("For example, your name or website"))
                    .onChange(of: text) { saveTextSoon() }
                    .onSubmit { saveText() }
            }

            positionPicker("Logo", \.icon)
                .disabled(iconData == nil)

            Toggle("Show the header on the first page", isOn: binding(\.headerOnFirstPage))
                .help("The first page has the guide's title in large type, so the header normally starts on page 2.")
    }

    /// Saved a moment after the color stops changing, for the same reason as the text.
    private func saveColorSoon() {
        pendingColor?.cancel()
        pendingColor = Task {
            try? await Task.sleep(for: .milliseconds(300))
            if !Task.isCancelled { saveColor() }
        }
    }

    private func saveColor() {
        pendingColor?.cancel()
        let new = RGBA(color)
        if new.hex != (settings.titleBlockColor ?? HeaderFooter.usualTitleBlockColor).hex { binding(\.titleBlockColor).wrappedValue = new }
    }

    private func resetColor() {
        pendingColor?.cancel()
        binding(\.titleBlockColor).wrappedValue = nil
        color = HeaderFooter.usualTitleBlockColor.color
    }

    /// Saved a moment after typing stops, so the preview isn't redrawn for every letter.
    private func saveTextSoon() {
        pending?.cancel()
        pending = Task {
            try? await Task.sleep(for: .milliseconds(400))
            if !Task.isCancelled { saveText() }
        }
    }

    private func saveText() {
        pending?.cancel()
        if text != settings.customText { binding(\.customText).wrappedValue = text }
    }

    private func chooseIcon() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image, .pdf]
        panel.message = "Choose a picture for PDF pages, such as your logo."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if let png = HeaderFooter.iconPNG(from: url) {
            iconData = png
            // A new picture should show up somewhere.
            if settings.icon == .none { binding(\.iconInTitleBlock).wrappedValue = true }
        } else { NSSound.beep() }
    }
}
