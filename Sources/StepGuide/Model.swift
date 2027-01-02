import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    static let stepGuide = UTType(exportedAs: "com.podfeet.stepguide.guide", conformingTo: .package)
}

// MARK: - Color

struct RGBA: Codable, Hashable {
    var r: Double, g: Double, b: Double, a: Double

    static let red = RGBA(r: 0.86, g: 0.13, b: 0.15, a: 1)
    static let white = RGBA(r: 1, g: 1, b: 1, a: 1)
    static let black = RGBA(r: 0, g: 0, b: 0, a: 1)
    static let yellow = RGBA(r: 1, g: 0.9, b: 0.1, a: 0.45)
    static let clear = RGBA(r: 1, g: 1, b: 1, a: 0)
    static let blue = RGBA(r: 0.0, g: 0.42, b: 0.9, a: 1)

    init(r: Double, g: Double, b: Double, a: Double) { self.r = r; self.g = g; self.b = b; self.a = a }

    init(_ color: Color) {
        let ns = NSColor(color).usingColorSpace(.sRGB) ?? .black
        self.init(r: Double(ns.redComponent), g: Double(ns.greenComponent), b: Double(ns.blueComponent), a: Double(ns.alphaComponent))
    }

    var color: Color { Color(.sRGB, red: r, green: g, blue: b, opacity: a) }
    var cgColor: CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: a) }
    var nsColor: NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: a) }
    private var luminance: Double {
        func linear(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
    }
    /// How well this color stands out from white, from 1 to 21, by the web's contrast formula.
    var contrastWithWhite: Double { 1.05 / (luminance + 0.05) }
    /// White or black, whichever is easier to read on this color.
    var readableText: RGBA { contrastWithWhite >= (luminance + 0.05) / 0.05 ? .white : .black }
    /// This color, darkened if needed to be readable as text on a white page (4.5, the web's guideline).
    var readableOnWhite: RGBA {
        var c = self
        while c.contrastWithWhite < 4.5 { c.r *= 0.96; c.g *= 0.96; c.b *= 0.96 }
        return c
    }
    var hex: String { String(format: "#%02X%02X%02X", Int(r * 255), Int(g * 255), Int(b * 255)) }

    /// A plain-language color name, so VoiceOver users hear "red" rather than a number.
    var name: String {
        let ns = nsColor.usingColorSpace(.deviceRGB) ?? nsColor
        var h: CGFloat = 0, s: CGFloat = 0, v: CGFloat = 0, al: CGFloat = 0
        ns.getHue(&h, saturation: &s, brightness: &v, alpha: &al)
        if v < 0.15 { return "black" }
        if s < 0.12 { return v > 0.85 ? "white" : "gray" }
        let deg = h * 360
        switch deg {
        case ..<15, 345...: return "red"
        case ..<40: return "orange"
        case ..<70: return "yellow"
        case ..<165: return "green"
        case ..<200: return "teal"
        case ..<255: return "blue"
        case ..<290: return "purple"
        default: return "pink"
        }
    }
}

// MARK: - Annotations

enum AnnotationKind: String, Codable, CaseIterable, Identifiable {
    case arrow, rectangle, ellipse, highlight, text, counter, blur, spotlight, magnifier
    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .arrow: "Arrow"
        case .rectangle: "Rectangle"
        case .ellipse: "Ellipse"
        case .highlight: "Highlight"
        case .text: "Text"
        case .counter: "Counter"
        case .blur: "Blur"
        case .spotlight: "Spotlight"
        case .magnifier: "Magnifier"
        }
    }

    var symbol: String {
        switch self {
        case .arrow: "arrow.up.right"
        case .rectangle: "rectangle"
        case .ellipse: "circle"
        case .highlight: "highlighter"
        case .text: "textformat"
        case .counter: "1.circle.fill"
        case .blur: "eye.slash"
        case .spotlight: "flashlight.on.fill"
        case .magnifier: "plus.magnifyingglass"
        }
    }

    /// Kinds defined by a box (two corners) rather than a point or a line.
    var isBoxed: Bool { [.rectangle, .ellipse, .highlight, .blur, .spotlight, .magnifier].contains(self) }

    /// Kinds that change the picture itself, so they're always under the other annotations.
    var isPictureEffect: Bool { [.blur, .spotlight, .magnifier].contains(self) }

    /// Kinds that are square or round however they're dragged, not only with Shift.
    var isAlwaysEven: Bool { self == .magnifier }
}

enum ArrowHeads: String, Codable, CaseIterable {
    case end, both, none
    var displayName: String {
        switch self {
        case .end: "One end"
        case .both: "Both ends"
        case .none: "No heads (line)"
        }
    }
}

enum ArrowStyle: String, Codable, CaseIterable {
    case standard, comic
    var displayName: String {
        switch self {
        case .standard: "Standard"
        case .comic: "Comic arrow"
        }
    }
}

/// The outline of a rectangle or ellipse.
enum LineStyle: String, Codable, CaseIterable {
    case solid, dashed, dotted
    var displayName: String { rawValue.capitalized }
}

/// Where a shadow falls. Light from the upper left (lower right) is the usual convention.
enum ShadowDirection: String, Codable, CaseIterable {
    case lowerRight, below, lowerLeft, around
    var displayName: String {
        switch self {
        case .lowerRight: "Lower right"
        case .below: "Below"
        case .lowerLeft: "Lower left"
        case .around: "All around"
        }
    }
    /// Unit offset in canvas coordinates (y down).
    var vector: CGSize {
        switch self {
        case .lowerRight: CGSize(width: 0.7, height: 0.7)
        case .below: CGSize(width: 0, height: 1)
        case .lowerLeft: CGSize(width: -0.7, height: 0.7)
        case .around: .zero
        }
    }
}

struct AnnotationStyle: Codable, Hashable {
    var stroke: RGBA = .red
    var fill: RGBA = .white
    var textColor: RGBA = .white
    var lineWidth: Double = 4
    var cornerRadius: Double = 6
    var filled: Bool = false
    var shadow: Bool = false
    var fontSize: Double = 18
    /// Counter radius, or arrow head length.
    var size: Double = 16
    var arrowHeads: ArrowHeads = .end
    // Optional in the file so guides saved before these existed still open.
    var shadowSizeValue: Double?
    var shadowDirectionValue: ShadowDirection?
    var dimmingValue: Int?
    var magnificationValue: Double?
    static let magnifications = 1.25...3.0
    /// How much bigger a magnifier shows what's inside it.
    var magnification: Double {
        get { magnificationValue ?? 1.5 }
        set { magnificationValue = min(Self.magnifications.upperBound, max(Self.magnifications.lowerBound, newValue)) }
    }
    var lineStyleValue: LineStyle?
    var lineStyle: LineStyle { get { lineStyleValue ?? .solid } set { lineStyleValue = newValue } }
    var arrowStyleValue: ArrowStyle?
    /// A comic arrow has a thin tail that widens toward one head, whatever `arrowHeads` says.
    var arrowStyle: ArrowStyle { get { arrowStyleValue ?? .standard } set { arrowStyleValue = newValue } }
    /// How dark a spotlight makes the rest of the picture, from 1 (slightly) to 9 (nearly black).
    var dimming: Int { get { dimmingValue ?? 5 } set { dimmingValue = min(9, max(1, newValue)) } }
    /// How far the shadow falls and how soft it is.
    var shadowSize: Double { get { shadowSizeValue ?? 4 } set { shadowSizeValue = newValue } }
    var shadowDirection: ShadowDirection { get { shadowDirectionValue ?? .lowerRight } set { shadowDirectionValue = newValue } }

    static func builtInDefault(for kind: AnnotationKind) -> AnnotationStyle {
        var s = AnnotationStyle()
        switch kind {
        case .arrow:
            s.lineWidth = 6; s.size = 24
        case .rectangle, .ellipse:
            s.lineWidth = 4
        case .highlight:
            s.fill = .yellow; s.filled = true; s.lineWidth = 0
        case .text:
            s.stroke = .clear; s.fill = RGBA(r: 0.1, g: 0.1, b: 0.12, a: 0.92); s.filled = true
            s.textColor = .white; s.fontSize = 16; s.cornerRadius = 8; s.lineWidth = 0
        case .counter:
            s.stroke = .white; s.fill = .red; s.filled = true; s.textColor = .white
            s.lineWidth = 2; s.size = 15; s.fontSize = 16; s.shadow = true
        case .blur:
            s.size = 10; s.lineWidth = 0
        case .spotlight:
            s.lineWidth = 0
        case .magnifier:
            s.lineWidth = 4; s.shadow = true
        }
        return s
    }
}

struct Annotation: Identifiable, Codable, Hashable {
    var id = UUID()
    var kind: AnnotationKind
    var start: CGPoint
    var end: CGPoint
    var style: AnnotationStyle
    var text: String = ""
    /// Place in the front-to-back order, set for the whole step the first time something in it is
    /// rearranged. Without one (new annotations, older guides) it's in front, newest on top.
    var layer: Int?
    /// The lowest picture in front of it, after that picture was brought to the front. Every picture
    /// above that one is in front of it too. Without one it's in front of all the pictures.
    var behindImage: UUID?

    var rect: CGRect {
        CGRect(x: min(start.x, end.x), y: min(start.y, end.y),
               width: abs(end.x - start.x), height: abs(end.y - start.y))
    }

    mutating func offset(by d: CGSize) {
        start.x += d.width; start.y += d.height
        end.x += d.width; end.y += d.height
    }
}

// MARK: - Canvas & steps

struct PlacedImage: Identifiable, Codable, Hashable {
    var id = UUID()
    var imageID: String
    var frame: CGRect
    var border: Bool = false
    var shadow: Bool = false
}

struct StepCanvas: Codable, Hashable {
    var size: CGSize = .zero
    var background: RGBA = .white
    var images: [PlacedImage] = []
    var annotations: [Annotation] = []
    /// Room kept around the content when the canvas fits itself to it ("Add Margin").
    var marginValue: Double?
    var margin: CGFloat { get { CGFloat(marginValue ?? 0) } set { marginValue = newValue == 0 ? nil : Double(newValue) } }

    var isEmpty: Bool { images.isEmpty && annotations.isEmpty }

    /// The smallest canvas that holds every image and annotation.
    var contentBounds: CGRect {
        var r = CGRect.null
        for i in images { r = r.union(i.frame) }
        // A spotlight only affects the picture, so one that hangs over the edge needs no more room.
        for a in annotations where a.kind != .spotlight || images.isEmpty {
            // A magnifier near the edge keeps its whole line.
            let line = a.kind == .magnifier ? a.style.lineWidth / 2 : 0
            r = r.union(CanvasGeometry.bounds(of: a).insetBy(dx: -line, dy: -line))
        }
        return r
    }

    mutating func fitToContent(padding: CGFloat = 0) {
        let r = contentBounds
        guard !r.isNull else { return }
        size = CGSize(width: ceil(r.maxX + padding), height: ceil(r.maxY + padding))
    }

    /// Makes the canvas exactly fit its images and annotations plus the margin, moving the
    /// content so it starts at the margin. Grows when something is dragged past the edge and
    /// shrinks when images are moved closer together.
    mutating func fitContent() {
        let r = contentBounds
        guard !r.isNull else { return }
        let d = CGSize(width: margin - r.minX, height: margin - r.minY)
        if d != .zero {
            for i in images.indices { images[i].frame = images[i].frame.offsetBy(dx: d.width, dy: d.height) }
            for i in annotations.indices { annotations[i].offset(by: d) }
        }
        size = CGSize(width: ceil(r.width + margin * 2), height: ceil(r.height + margin * 2))
    }

    /// Annotations that sit on an image (their center is over it, and it's the topmost image
    /// there), so they move with it.
    func annotationIDs(on imageID: UUID) -> Set<UUID> {
        Set(annotations.filter { a in
            let b = CanvasGeometry.bounds(of: a)
            let c = CGPoint(x: b.midX, y: b.midY)
            let covering = imagesCovering(a).map(\.id)
            return images.last(where: { $0.frame.contains(c) && !covering.contains($0.id) })?.id == imageID
        }.map(\.id))
    }

    enum Arrangement { case sideBySide, stacked }

    /// Lines the images up in a row or a column, 20 points apart, carrying their annotations.
    mutating func arrange(_ how: Arrangement, gap: CGFloat = 20) {
        var pos: CGFloat = 0
        let riders = Dictionary(uniqueKeysWithValues: images.map { ($0.id, annotationIDs(on: $0.id)) })
        for i in images.indices {
            let f = images[i].frame
            let target = how == .sideBySide ? CGPoint(x: pos, y: 0) : CGPoint(x: 0, y: pos)
            let d = CGSize(width: target.x - f.minX, height: target.y - f.minY)
            images[i].frame = f.offsetBy(dx: d.width, dy: d.height)
            for j in annotations.indices where riders[images[i].id]?.contains(annotations[j].id) == true {
                annotations[j].offset(by: d)
            }
            pos += (how == .sideBySide ? f.width : f.height) + gap
        }
        fitContent()
    }

    func counterIndex(of id: UUID) -> Int? {
        annotations.filter { $0.kind == .counter }.firstIndex { $0.id == id }
    }

    /// How dark the step's spotlights make the rest of its pictures, or nil without a spotlight.
    /// They light up parts of one dimmed picture, so they share one setting.
    var dimming: Int? {
        get { annotations.first { $0.kind == .spotlight }?.style.dimming }
        set {
            guard let newValue else { return }
            for i in annotations.indices where annotations[i].kind == .spotlight { annotations[i].style.dimming = newValue }
        }
    }

    /// Annotations from back to front, for clicking. Spotlights and blur are always at the back,
    /// with blur in front so it can be clicked inside a spotlight, and magnifiers on top. This is separate from the order of `annotations`, which numbers the counters.
    var layered: [Annotation] {
        [.spotlight, .blur, .magnifier].flatMap { kind in annotations.filter { $0.kind == kind } } + arrangeable
    }

    /// The annotations that can be moved in front of or behind each other, back to front.
    var arrangeable: [Annotation] {
        annotations.filter { !$0.kind.isPictureEffect }.enumerated()
            .sorted { (level(of: $0.element), $0.element.layer ?? .max, $0.offset) < (level(of: $1.element), $1.element.layer ?? .max, $1.offset) }
            .map(\.element)
    }

    /// Whether there's anything to move an annotation in front of or behind.
    func canArrange(_ id: UUID) -> Bool {
        let all = arrangeable
        return all.contains { $0.id == id && (all.count > 1 || !imagesCovering($0).isEmpty) }
    }

    /// Moves an annotation in the front-to-back order. Returns false if it's already as far that
    /// way as it goes, or can't be rearranged.
    mutating func moveLayer(of id: UUID, _ move: LayerMove) -> Bool {
        var order = arrangeable.map(\.id)
        guard let i = order.firstIndex(of: id) else { return false }
        // In front of everything else, but still behind a picture.
        if i == order.count - 1, move == .front || move == .forward, annotations.contains(where: { $0.id == id && $0.behindImage != nil }) {
            setBehind(nil, [id])
            return true
        }
        let target = switch move {
        case .front: order.count - 1
        case .forward: i + 1
        case .backward: i - 1
        case .back: 0
        }
        guard target != i, order.indices.contains(target) else { return false }
        // It goes to the same side of the pictures as the annotation it moves past.
        setBehind(move == .front ? nil : annotations.first { $0.id == order[target] }?.behindImage, [id])
        order.insert(order.remove(at: i), at: target)
        setLayers(order)
        return true
    }

    // MARK: Pictures in front of annotations

    /// How many pictures are behind an annotation.
    private func level(of a: Annotation) -> Int {
        a.behindImage.flatMap { id in images.firstIndex { $0.id == id } } ?? images.count
    }

    /// The pictures in front of an annotation, wherever they are on the canvas.
    func imagesCovering(_ a: Annotation) -> ArraySlice<PlacedImage> { images[level(of: a)...] }

    private mutating func setBehind(_ image: UUID?, _ ids: Set<UUID>) {
        for i in annotations.indices where ids.contains(annotations[i].id) { annotations[i].behindImage = image }
    }

    /// Takes a picture out of the order. What was right behind it is now behind the next one up.
    private mutating func uncover(_ i: Int) {
        let next = images.indices.contains(i + 1) ? images[i + 1].id : nil
        setBehind(next, Set(annotations.filter { $0.behindImage == images[i].id }.map(\.id)))
    }

    mutating func removeImage(_ id: UUID) {
        guard let i = images.firstIndex(where: { $0.id == id }) else { return }
        uncover(i)
        images.remove(at: i)
    }

    /// Puts a picture behind the others, or in front of them and of the annotations. Annotations that
    /// are entirely on it stay on it, unless everything else is behind it already. Blur, spotlights and
    /// magnifiers are never covered: that could show what a blur hides. Returns false if nothing changes.
    mutating func moveImage(_ id: UUID, toFront: Bool) -> Bool {
        guard let i = images.firstIndex(where: { $0.id == id }) else { return false }
        let before = self
        let image = images[i], covered = arrangeable.filter { imagesCovering($0).contains { $0.id == id } }.map(\.id)
        let own = Set(annotationIDs(on: id)).filter { a in
            annotations.contains { $0.id == a && image.frame.contains(CanvasGeometry.bounds(of: $0)) }
        }
        if toFront, i == images.count - 1, arrangeable.allSatisfy({ covered.contains($0.id) || own.contains($0.id) }) {
            setBehind(id, Set(arrangeable.map(\.id)).subtracting(covered))
            return self != before
        }
        uncover(i)
        images.remove(at: i)
        images.insert(image, at: toFront ? images.count : 0)
        if toFront {
            setBehind(nil, own)
            setBehind(id, Set(arrangeable.filter { $0.behindImage == nil }.map(\.id)).subtracting(own))
        }
        return self != before
    }

    /// Records a front-to-back order, given back to front.
    mutating func setLayers(_ order: [UUID]) {
        for i in annotations.indices { annotations[i].layer = order.firstIndex(of: annotations[i].id) }
    }
}

enum LayerMove: CaseIterable {
    case front, forward, backward, back
    var displayName: String {
        switch self {
        case .front: "Bring to Front"
        case .forward: "Bring Forward"
        case .backward: "Send Backward"
        case .back: "Send to Back"
        }
    }
}

enum CounterStyle: String, Codable, CaseIterable {
    case numbers, letters, lowercase
    var displayName: String {
        switch self {
        case .numbers: "1, 2, 3"
        case .letters: "A, B, C"
        case .lowercase: "a, b, c"
        }
    }
    func label(_ n: Int) -> String {
        switch self {
        case .numbers: return "\(n)"
        case .letters, .lowercase:
            var n = max(1, n), s = ""
            while n > 0 { n -= 1; s = String(UnicodeScalar(65 + n % 26)!) + s; n /= 26 }
            return self == .letters ? s : s.lowercased()
        }
    }
}

enum MediaPosition: String, Codable, CaseIterable {
    case textAbove, textBelow
    var displayName: String { self == .textAbove ? "Text above image" : "Text below image" }
}

struct Step: Identifiable, Codable, Hashable {
    var id = UUID()
    var title: String = ""
    var text: String = ""
    var level: Int = 0
    var mediaPosition: MediaPosition = .textAbove
    var canvas = StepCanvas()
    var altText: String = ""
    var counterStart: Int = 1
    var counterStyle: CounterStyle = .numbers
    var excludeFromNumbering = false

    func counterLabel(for id: UUID) -> String? {
        guard let i = canvas.counterIndex(of: id) else { return nil }
        return counterStyle.label(counterStart + i)
    }

    /// Numbered list items in the step's Markdown, in order. Item n pairs with counter n.
    var orderedListItems: [String] {
        MarkdownParser.parse(text).flatMap { block -> [String] in
            if case let .list(ordered, _, items) = block, ordered { return items.filter { $0.indent == 0 }.map(\.text) }
            return []
        }
    }

    func listItem(forCounter id: UUID) -> String? {
        guard let i = canvas.counterIndex(of: id) else { return nil }
        let items = orderedListItems
        return i < items.count ? items[i] : nil
    }
}

extension Step {
    var isMissingAltText: Bool {
        !canvas.images.isEmpty && altText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

struct Guide: Codable, Equatable {
    var subject: String = ""
    var summary: String = ""
    var steps: [Step] = []
    var autoNumber = true
    var formatVersion = 1
    /// Optional so that guides saved before this existed still open.
    private var tableOfContents: Bool?

    private var draft: Bool?

    private var versionText: String?

    /// The guide's version as its author typed it: a number, a date or any words. Empty for none.
    var version: String {
        get { versionText ?? "" }
        set { versionText = newValue.isEmpty ? nil : newValue }
    }

    /// The version as exports show it, or nil without one. A bare number gets the word "Version".
    var versionLine: String? {
        let v = version.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard let first = v.first else { return nil }
        return first.isNumber ? "Version " + v : v
    }

    /// Whether PDFs have DRAFT across every page.
    var isDraft: Bool {
        get { draft ?? false }
        set { draft = newValue ? true : nil }
    }

    /// Whether PDF, HTML and Markdown exports start with a list of the steps.
    var showsContents: Bool {
        get { tableOfContents ?? false }
        set { tableOfContents = newValue ? true : nil }
    }

    /// "1", "2", "2.1"… for each numbered step.
    /// Where the text goes when every step with a picture agrees, or nil when they differ. Steps
    /// without a picture look the same either way, so they count only if no step has one.
    var layoutForAllSteps: MediaPosition? {
        let pictured = steps.filter { !$0.canvas.images.isEmpty }
        let layouts = Set((pictured.isEmpty ? steps : pictured).map(\.mediaPosition))
        return layouts.count > 1 ? nil : layouts.first ?? .textAbove
    }

    /// A step's number as it's shown: "1." for a step, "1.1" for a sub-step.
    static func displayNumber(_ label: String) -> String { label.contains(".") ? label : label + "." }

    func numberLabels() -> [UUID: String] {
        var result: [UUID: String] = [:]
        var counters: [Int] = []
        for step in steps where !step.excludeFromNumbering {
            let lvl = max(0, step.level)
            if counters.count > lvl + 1 { counters.removeLast(counters.count - lvl - 1) }
            while counters.count < lvl + 1 { counters.append(0) }
            counters[lvl] += 1
            result[step.id] = counters.map(String.init).joined(separator: ".")
        }
        return result
    }
}

// MARK: - File document (a package: document.json + images/)

struct GuideDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.stepGuide] }

    var guide = Guide()
    /// Image bytes by image ID. Never removed while open, so undo can always bring an image back.
    var images: [String: Data] = [:]

    init() {}

    init(configuration: ReadConfiguration) throws {
        guard let wrappers = configuration.file.fileWrappers,
              let json = wrappers["document.json"]?.regularFileContents
        else { throw CocoaError(.fileReadCorruptFile) }
        guide = try JSONDecoder().decode(Guide.self, from: json)
        if let imgs = wrappers["images"]?.fileWrappers {
            for (name, w) in imgs {
                if let d = w.regularFileContents { images[(name as NSString).deletingPathExtension] = d }
            }
        }
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let json = try encoder.encode(guide)
        let used = Set(guide.steps.flatMap { $0.canvas.images.map(\.imageID) })
        var imageWrappers: [String: FileWrapper] = [:]
        for id in used {
            guard let d = images[id] else { continue }
            let w = FileWrapper(regularFileWithContents: d)
            w.preferredFilename = id + ".png"
            imageWrappers[id + ".png"] = w
        }
        return FileWrapper(directoryWithFileWrappers: [
            "document.json": FileWrapper(regularFileWithContents: json),
            "images": FileWrapper(directoryWithFileWrappers: imageWrappers),
        ])
    }
}
