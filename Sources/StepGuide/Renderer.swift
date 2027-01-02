import AppKit
import ImageIO
import UniformTypeIdentifiers

// MARK: - Image decoding cache

enum ImageStore {
    private static let cache = NSCache<NSString, CGImage>()

    static func cgImage(id: String, data: Data?) -> CGImage? {
        if let c = cache.object(forKey: id as NSString) { return c }
        guard let data, let img = decode(data) else { return nil }
        cache.setObject(img, forKey: id as NSString)
        return img
    }

    private static let scaledCache = NSCache<NSString, CGImage>()

    /// A copy of an image at least `pixelWidth` wide, for drawing on screen. Sizes are rounded
    /// up to steps of 128 pixels so resizing doesn't make a new copy every frame.
    static func scaled(id: String, data: Data?, pixelWidth: CGFloat) -> CGImage? {
        guard let full = cgImage(id: id, data: data) else { return nil }
        let target = (ceil(pixelWidth / 128) * 128)
        guard target < CGFloat(full.width) * 0.9, let data else { return full }
        let key = "\(id)@\(Int(target))" as NSString
        if let c = scaledCache.object(forKey: key) { return c }
        let maxSide = max(target, target * CGFloat(full.height) / CGFloat(max(full.width, 1)))
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              let img = CGImageSourceCreateThumbnailAtIndex(src, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceThumbnailMaxPixelSize: Int(ceil(maxSide)),
                  kCGImageSourceCreateThumbnailWithTransform: true,
              ] as CFDictionary) else { return full }
        scaledCache.setObject(img, forKey: key)
        return img
    }

    static func decode(_ data: Data) -> CGImage? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(src, 0, nil)
    }

    /// The image's size in points, using its DPI (Retina screenshots are 144 DPI).
    static func pointSize(of data: Data) -> CGSize? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? CGFloat,
              let h = props[kCGImagePropertyPixelHeight] as? CGFloat
        else { return nil }
        let dpi = (props[kCGImagePropertyDPIWidth] as? CGFloat) ?? 72
        let scale = max(1, dpi / 72)
        return CGSize(width: w / scale, height: h / scale)
    }

    static func pngData(_ image: CGImage, dpi: CGFloat = 144) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, image, [kCGImagePropertyDPIWidth: dpi, kCGImagePropertyDPIHeight: dpi] as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return data as Data
    }

    /// Turns any image data (JPEG, TIFF, HEIC…) into PNG; PNG passes through unchanged.
    static func normalized(_ data: Data) -> Data? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        if (CGImageSourceGetType(src) as String?) == UTType.png.identifier { return data }
        guard let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
        return pngData(img, dpi: 72)
    }
}

// MARK: - Geometry shared by drawing, hit testing and accessibility

enum CanvasGeometry {
    static func textAttributes(_ a: Annotation) -> [NSAttributedString.Key: Any] {
        let p = NSMutableParagraphStyle()
        p.lineBreakMode = .byWordWrapping
        return [
            .font: NSFont.systemFont(ofSize: a.style.fontSize, weight: .semibold),
            .foregroundColor: a.style.textColor.nsColor,
            .paragraphStyle: p,
        ]
    }

    static let textPadding: CGFloat = 8
    static let maxTextWidth: CGFloat = 360

    static func textSize(_ a: Annotation) -> CGSize {
        let s = NSAttributedString(string: a.text.isEmpty ? " " : a.text, attributes: textAttributes(a))
        let r = s.boundingRect(with: CGSize(width: maxTextWidth, height: .greatestFiniteMagnitude),
                               options: [.usesLineFragmentOrigin, .usesFontLeading])
        return CGSize(width: ceil(r.width), height: ceil(r.height))
    }

    static func bounds(of a: Annotation) -> CGRect {
        switch a.kind {
        case .counter:
            let r = a.style.size
            return CGRect(x: a.start.x - r, y: a.start.y - r, width: r * 2, height: r * 2)
        case .text:
            let s = textSize(a)
            return CGRect(x: a.start.x, y: a.start.y, width: s.width + textPadding * 2, height: s.height + textPadding * 2)
        case .arrow:
            let half = a.style.arrowStyle == .comic ? comicHalfWidths(width: a.style.lineWidth, headLength: a.style.size).head : 0
            let room = max(a.style.size / 2, half) + 2
            return a.rect.insetBy(dx: -room, dy: -room)
        default:
            return a.rect
        }
    }

    /// With `outlineOnly`, rectangles and ellipses are hit only near their outline, so a drawing
    /// tool can still start a new shape inside one; filled shapes are hit anywhere inside.
    static func hitTest(_ p: CGPoint, in canvas: StepCanvas, tolerance: CGFloat = 6, outlineOnly: Bool = false) -> UUID? {
        // Where a picture is in front of an annotation, a click is on the picture.
        for a in canvas.layered.reversed() where !canvas.imagesCovering(a).contains(where: { $0.frame.contains(p) }) {
            switch a.kind {
            case .arrow:
                if distance(p, segmentFrom: a.start, to: a.end) <= max(tolerance + 2, a.style.lineWidth) { return a.id }
            case .counter:
                if hypot(p.x - a.start.x, p.y - a.start.y) <= a.style.size + tolerance { return a.id }
            case .rectangle where outlineOnly, .spotlight where outlineOnly:
                let edge = tolerance + a.style.lineWidth / 2 + 2
                let r = a.rect
                if r.insetBy(dx: -edge, dy: -edge).contains(p), !r.insetBy(dx: edge, dy: edge).contains(p) { return a.id }
            case .ellipse where outlineOnly, .magnifier where outlineOnly:
                let edge = tolerance + a.style.lineWidth / 2 + 2
                let r = a.rect
                let rx = max(r.width / 2, 1), ry = max(r.height / 2, 1)
                let dx = p.x - r.midX, dy = p.y - r.midY
                let angle = atan2(dy / ry, dx / rx)
                let onEdge = CGPoint(x: r.midX + rx * cos(angle), y: r.midY + ry * sin(angle))
                if hypot(p.x - onEdge.x, p.y - onEdge.y) <= edge { return a.id }
            default:
                if bounds(of: a).insetBy(dx: -tolerance, dy: -tolerance).contains(p) { return a.id }
            }
        }
        return nil
    }

    /// Annotations in the order you'd meet them moving a cursor over the picture: top to
    /// bottom, and left to right within a row (tops within 24 points count as one row).
    /// VoiceOver and Tab both use this order.
    static func readingOrder(_ annotations: [Annotation]) -> [Annotation] {
        let byTop = annotations.sorted { bounds(of: $0).minY < bounds(of: $1).minY }
        var rows: [[Annotation]] = []
        for a in byTop {
            if let top = rows.last?.first, bounds(of: a).minY - bounds(of: top).minY <= 24 { rows[rows.count - 1].append(a) }
            else { rows.append([a]) }
        }
        return rows.flatMap { $0.sorted { bounds(of: $0).minX < bounds(of: $1).minX } }
    }

    static func distance(_ p: CGPoint, segmentFrom a: CGPoint, to b: CGPoint) -> CGFloat {
        let dx = b.x - a.x, dy = b.y - a.y
        let len2 = dx * dx + dy * dy
        guard len2 > 0 else { return hypot(p.x - a.x, p.y - a.y) }
        let t = max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / len2))
        return hypot(p.x - (a.x + t * dx), p.y - (a.y + t * dy))
    }

    /// Drag handles: two ends for arrows, four corners for boxes, none for counters and text.
    static func handles(of a: Annotation) -> [CGPoint] {
        switch a.kind {
        case .arrow: return [a.start, a.end]
        case .counter, .text: return []
        default:
            let r = a.rect
            return [CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY),
                    CGPoint(x: r.minX, y: r.maxY), CGPoint(x: r.maxX, y: r.maxY)]
        }
    }

    /// Moves one handle to `p`. The other end, or the opposite corner, stays where it is.
    /// `constrain` (Shift) keeps boxes square, ellipses round and arrows at 45° steps.
    static func moveHandle(_ index: Int, of a: inout Annotation, to p: CGPoint, constrain: Bool = false) {
        func target(from anchor: CGPoint) -> CGPoint { constrain || a.kind.isAlwaysEven ? constrained(from: anchor, to: p, kind: a.kind) : p }
        if a.kind == .arrow {
            if index == 0 { a.start = target(from: a.end) } else { a.end = target(from: a.start) }
            return
        }
        let corners = handles(of: a)
        guard corners.indices.contains(index) else { return }
        let anchor = corners[3 - index]
        a.end = target(from: anchor)
        a.start = anchor
    }

    /// The point nearest `p` that makes an arrow a multiple of 45°, or anything else a square.
    static func constrained(from s: CGPoint, to p: CGPoint, kind: AnnotationKind) -> CGPoint {
        let dx = p.x - s.x, dy = p.y - s.y
        if kind == .arrow {
            let angle = (atan2(dy, dx) / (.pi / 4)).rounded() * (.pi / 4)
            let len = hypot(dx, dy)
            return CGPoint(x: s.x + cos(angle) * len, y: s.y + sin(angle) * len)
        }
        let m = max(abs(dx), abs(dy))
        return CGPoint(x: s.x + (dx < 0 ? -m : m), y: s.y + (dy < 0 ? -m : m))
    }

    /// The path and pattern for a dashed or dotted outline, in proportion to its thickness and
    /// stretched slightly so a whole number fits. Dots are dashes with no length and round ends.
    /// `count` is how many dashes or dots it has. Nil for a solid line.
    static func dashedOutline(_ style: LineStyle, of r: CGRect, ellipse: Bool, cornerRadius: CGFloat,
                              width w: CGFloat) -> (path: CGPath, lengths: [CGFloat], count: Int)? {
        let dash: CGFloat, gap: CGFloat
        switch style {
        case .solid: return nil
        case .dashed: dash = max(w * 3, 6); gap = max(w * 2, 4)
        case .dotted: dash = 0; gap = max(w * 2, 3)
        }
        guard w > 0, r.width > 0, r.height > 0 else { return nil }
        /// One dash and gap, stretched so a whole number of them fits in `length`.
        func fitted(_ length: CGFloat) -> (n: Int, dash: CGFloat, gap: CGFloat) {
            let n = max(1, Int((length / (dash + gap)).rounded()))
            let k = length / CGFloat(n) / (dash + gap)
            return (n, dash * k, gap * k)
        }
        if ellipse {
            let a = r.width / 2, b = r.height / 2
            let around = .pi * (3 * (a + b) - sqrt((3 * a + b) * (a + 3 * b)))   // Ramanujan's approximation.
            let f = fitted(around)
            return (CGPath(ellipseIn: r, transform: nil), [f.dash, f.gap], f.n)
        }
        // Each side is fitted by itself, from the middle of one corner to the middle of the next,
        // starting and ending halfway through a dash. So every corner has a whole dash, or a dot.
        let c = min(cornerRadius, r.width / 2, r.height / 2)
        let corners = [CGPoint(x: r.minX + c, y: r.minY + c), CGPoint(x: r.maxX - c, y: r.minY + c),
                       CGPoint(x: r.maxX - c, y: r.maxY - c), CGPoint(x: r.minX + c, y: r.maxY - c)]
        let path = CGMutablePath()
        let diagonal = c * CGFloat(0.5).squareRoot()
        path.move(to: CGPoint(x: corners[0].x - diagonal, y: corners[0].y - diagonal))
        // The fifth is the first again: the last dash carries on around the corner it started from.
        for (n, corner) in (corners + [corners[0], corners[1]]).enumerated() {
            guard c > 0 else { path.addLine(to: corner); continue }
            let quarter = CGFloat.pi / 2, start = .pi + quarter * CGFloat(n)
            path.addArc(center: corner, radius: c, startAngle: n == 0 ? start + quarter / 2 : start,
                        endAngle: start + quarter, clockwise: false)
        }
        var lengths: [CGFloat] = [], count = 0, half: CGFloat = 0
        for side in 0..<4 {
            let f = fitted((side % 2 == 0 ? r.width : r.height) - 2 * c + .pi * c / 2)
            for n in 0..<f.n { lengths += [n == 0 ? half + f.dash / 2 : f.dash, f.gap] }
            half = f.dash / 2
            count += f.n
        }
        lengths += [half + lengths[0], 100_000]   // Then nothing more.
        return (path, lengths, count)
    }

    /// Half the thickness of a comic arrow's tail, of its shaft at the head, and of the head.
    static func comicHalfWidths(width w: CGFloat, headLength: CGFloat) -> (tail: CGFloat, neck: CGFloat, head: CGFloat) {
        let neck = w * 0.8   // Wider than a standard arrow, to make up for the thin tail.
        return (max(0.5, w * 0.1), neck, max(headLength * 0.6, neck * 1.8))
    }

    /// An arrow that starts thin and widens toward its head.
    static func comicArrowPath(from s: CGPoint, to e: CGPoint, width w: CGFloat, head h: CGFloat) -> CGPath {
        let len = hypot(e.x - s.x, e.y - s.y)
        let path = CGMutablePath()
        guard len > 0.5 else { return path }
        let headLen = min(h, len * 0.8), neckX = len - headLen
        let half = comicHalfWidths(width: w, headLength: headLen)
        let top: [CGPoint] = [.init(x: 0, y: -half.tail), .init(x: neckX, y: -half.neck), .init(x: neckX, y: -half.head)]
        let bottom = top.reversed().map { CGPoint(x: $0.x, y: -$0.y) }
        path.addLines(between: top + [CGPoint(x: len, y: 0)] + bottom,
                      transform: CGAffineTransform(translationX: s.x, y: s.y).rotated(by: atan2(e.y - s.y, e.x - s.x)))
        path.closeSubpath()
        return path
    }

    static func arrowPath(from s: CGPoint, to e: CGPoint, width w: CGFloat, head h: CGFloat, heads: ArrowHeads) -> CGPath {
        let len = hypot(e.x - s.x, e.y - s.y)
        let path = CGMutablePath()
        guard len > 0.5 else { return path }
        let angle = atan2(e.y - s.y, e.x - s.x)
        let hw = w / 2
        let headLen = heads == .none ? 0 : min(h, len * (heads == .both ? 0.45 : 0.8))
        let headHalf = max(headLen * 0.55, hw * 1.8)
        var pts: [CGPoint]
        switch heads {
        case .none:
            pts = [.init(x: 0, y: -hw), .init(x: len, y: -hw), .init(x: len, y: hw), .init(x: 0, y: hw)]
        case .end:
            pts = [.init(x: 0, y: -hw), .init(x: len - headLen, y: -hw), .init(x: len - headLen, y: -headHalf),
                   .init(x: len, y: 0),
                   .init(x: len - headLen, y: headHalf), .init(x: len - headLen, y: hw), .init(x: 0, y: hw)]
        case .both:
            pts = [.init(x: 0, y: 0), .init(x: headLen, y: -headHalf), .init(x: headLen, y: -hw),
                   .init(x: len - headLen, y: -hw), .init(x: len - headLen, y: -headHalf), .init(x: len, y: 0),
                   .init(x: len - headLen, y: headHalf), .init(x: len - headLen, y: hw),
                   .init(x: headLen, y: hw), .init(x: headLen, y: headHalf)]
        }
        let t = CGAffineTransform(translationX: s.x, y: s.y).rotated(by: angle)
        path.addLines(between: pts, transform: t)
        path.closeSubpath()
        return path
    }
}

// MARK: - Drawing (one renderer for the screen and for export)

struct CanvasRenderer {
    let canvas: StepCanvas
    let counterStart: Int
    let counterStyle: CounterStyle
    let images: [String: Data]
    /// On screen: device pixels per canvas point. Images are then drawn from copies scaled to
    /// that size instead of the full-resolution screenshots, which is much faster.
    var screenScale: CGFloat?

    init(step: Step, canvas: StepCanvas? = nil, images: [String: Data], screenScale: CGFloat? = nil) {
        self.canvas = canvas ?? step.canvas
        self.counterStart = step.counterStart
        self.counterStyle = step.counterStyle
        self.images = images
        self.screenScale = screenScale
    }

    /// Draws into a context whose origin is top-left with y pointing down.
    func draw(in ctx: CGContext) {
        drawBase(in: ctx)
        drawAnnotations(in: ctx)
    }

    /// Background, images, blur, spotlights and magnifiers: everything that doesn't change while an annotation is dragged.
    func drawBase(in ctx: CGContext) {
        ctx.saveGState()
        drawPictures(in: ctx)
        drawSpotlights(ctx: ctx)
        for a in canvas.annotations where a.kind == .magnifier { drawMagnifier(a, ctx: ctx) }
        ctx.restoreGState()
    }

    private func picture(_ img: PlacedImage) -> CGImage? {
        screenScale.map { ImageStore.scaled(id: img.imageID, data: images[img.imageID], pixelWidth: img.frame.width * $0) }
            ?? ImageStore.cgImage(id: img.imageID, data: images[img.imageID])
    }

    /// The background and images with their blur. Anything that shows the pictures again, such as
    /// a magnifier, must use this, so it can never show what a blur hides.
    private func drawPictures(in ctx: CGContext) {
        ctx.setFillColor(canvas.background.cgColor)
        ctx.fill(CGRect(origin: .zero, size: canvas.size))

        for img in canvas.images {
            guard let cg = picture(img) else { continue }
            ctx.saveGState()
            if img.shadow { Self.setShadow(ctx, size: 8, direction: .lowerRight, alpha: 0.45) }
            Self.drawImage(cg, in: img.frame, ctx: ctx)
            ctx.restoreGState()
            if img.border {
                ctx.setStrokeColor(CGColor(gray: 0.6, alpha: 1)); ctx.setLineWidth(1)
                ctx.stroke(img.frame.insetBy(dx: 0.5, dy: 0.5))
            }
        }

        // Blur sits right on top of the pictures, under every other annotation.
        for a in canvas.annotations where a.kind == .blur { drawBlur(a, ctx: ctx) }
    }

    /// The pictures again, enlarged around the magnifier's center and cut to its circle. Spotlights
    /// don't dim what's inside.
    private func drawMagnifier(_ a: Annotation, ctx: CGContext) {
        let r = a.rect
        guard r.width > 1, r.height > 1 else { return }
        let circle = CGPath(ellipseIn: r, transform: nil)
        ctx.saveGState()
        if a.style.shadow { Self.setShadow(ctx, size: a.style.shadowSize, direction: a.style.shadowDirection, alpha: 0.5) }
        ctx.addPath(circle); ctx.setFillColor(canvas.background.cgColor); ctx.fillPath()
        ctx.restoreGState()

        ctx.saveGState()
        ctx.addPath(circle); ctx.clip()
        let k = a.style.magnification
        ctx.translateBy(x: r.midX, y: r.midY)
        ctx.scaleBy(x: k, y: k)
        ctx.translateBy(x: -r.midX, y: -r.midY)
        var enlarged = self
        enlarged.screenScale = screenScale.map { $0 * k }   // Sharp, not a stretched copy.
        enlarged.drawPictures(in: ctx)
        ctx.restoreGState()

        drawOutline(a, path: circle, ellipse: true, ctx: ctx)
    }

    /// Every annotation except blur, spotlights and magnifiers.
    func drawAnnotations(in ctx: CGContext) {
        ctx.saveGState()
        for a in canvas.arrangeable {
            let covering = canvas.imagesCovering(a).filter { $0.frame.intersects(CanvasGeometry.bounds(of: a).insetBy(dx: -40, dy: -40)) }
            ctx.saveGState()
            defer { ctx.restoreGState() }
            if !covering.isEmpty {
                // The pictures are already drawn, so cut their shapes out of the annotation.
                if a.kind == .highlight { ctx.setBlendMode(.multiply) }
                ctx.beginTransparencyLayer(auxiliaryInfo: nil)
                ctx.saveGState()
            }
            defer {
                if !covering.isEmpty {
                    ctx.restoreGState()
                    ctx.setBlendMode(.destinationOut)
                    for img in covering { if let cg = picture(img) { Self.drawImage(cg, in: img.frame, ctx: ctx) } }
                    ctx.endTransparencyLayer()
                }
            }
            if a.style.shadow { Self.setShadow(ctx, size: a.style.shadowSize, direction: a.style.shadowDirection, alpha: 0.5) }
            switch a.kind {
            case .arrow: drawArrow(a, ctx: ctx)
            case .rectangle: drawBox(a, ctx: ctx, ellipse: false)
            case .ellipse: drawBox(a, ctx: ctx, ellipse: true)
            case .highlight:
                ctx.setBlendMode(.multiply)
                ctx.setFillColor(a.style.fill.cgColor)
                ctx.fill(a.rect)
            case .text: drawText(a, ctx: ctx)
            case .counter:
                drawCounter(a, label: counterStyle.label(counterStart + (canvas.counterIndex(of: a.id) ?? 0)), ctx: ctx)
            case .blur, .spotlight, .magnifier: break
            }
        }
        ctx.restoreGState()
    }

    /// Core Graphics measures shadow offsets and blur in device space, which ignores the flip
    /// and zoom applied for drawing. Map the canvas-space offset through the current transform
    /// so the shadow falls the same way on screen, in images and in PDFs.
    static func setShadow(_ ctx: CGContext, size: Double, direction: ShadowDirection, alpha: CGFloat) {
        let m = ctx.ctm
        let v = direction.vector
        let dist = CGFloat(size) * 0.75
        let off = CGSize(width: (m.a * v.width + m.c * v.height) * dist, height: (m.b * v.width + m.d * v.height) * dist)
        let scale = sqrt(abs(m.a * m.d - m.b * m.c))
        ctx.setShadow(offset: off, blur: CGFloat(size) * 1.25 * scale, color: CGColor(gray: 0, alpha: alpha))
    }

    static func drawImage(_ img: CGImage, in r: CGRect, ctx: CGContext) {
        ctx.saveGState()
        ctx.translateBy(x: r.minX, y: r.maxY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(img, in: CGRect(origin: .zero, size: r.size))
        ctx.restoreGState()
    }

    private func drawArrow(_ a: Annotation, ctx: CGContext) {
        let path = a.style.arrowStyle == .comic
            ? CanvasGeometry.comicArrowPath(from: a.start, to: a.end, width: a.style.lineWidth, head: a.style.size)
            : CanvasGeometry.arrowPath(from: a.start, to: a.end, width: a.style.lineWidth,
                                       head: a.style.size, heads: a.style.arrowHeads)
        ctx.addPath(path)
        ctx.setFillColor(a.style.stroke.cgColor)
        ctx.fillPath()
    }

    private func drawBox(_ a: Annotation, ctx: CGContext, ellipse: Bool) {
        let path = ellipse ? CGPath(ellipseIn: a.rect, transform: nil) : Self.boxPath(a)
        if a.style.filled {
            ctx.addPath(path); ctx.setFillColor(a.style.fill.cgColor); ctx.fillPath()
            ctx.setShadow(offset: .zero, blur: 0, color: nil)
        }
        drawOutline(a, path: path, ellipse: ellipse, ctx: ctx)
    }

    private func drawOutline(_ a: Annotation, path: CGPath, ellipse: Bool, ctx: CGContext) {
        let dashed = CanvasGeometry.dashedOutline(a.style.lineStyle, of: a.rect, ellipse: ellipse,
                                                  cornerRadius: a.style.cornerRadius, width: a.style.lineWidth)
        if a.style.lineWidth > 0 {
            ctx.addPath(dashed?.path ?? path)
            ctx.setStrokeColor(a.style.stroke.cgColor)
            ctx.setLineWidth(a.style.lineWidth)
            if let dashed {
                ctx.setLineDash(phase: 0, lengths: dashed.lengths)
                ctx.setLineCap(a.style.lineStyle == .dotted ? .round : .butt)
            }
            ctx.strokePath()
            ctx.setLineDash(phase: 0, lengths: [])
            ctx.setLineCap(.butt)
        }
    }

    private func drawCounter(_ a: Annotation, label: String, ctx: CGContext) {
        let r = CanvasGeometry.bounds(of: a)
        ctx.addEllipse(in: r); ctx.setFillColor(a.style.fill.cgColor); ctx.fillPath()
        ctx.setShadow(offset: .zero, blur: 0, color: nil)
        if a.style.lineWidth > 0 {
            ctx.addEllipse(in: r.insetBy(dx: a.style.lineWidth / 2, dy: a.style.lineWidth / 2))
            ctx.setStrokeColor(a.style.stroke.cgColor); ctx.setLineWidth(a.style.lineWidth); ctx.strokePath()
        }
        let fontSize = min(a.style.fontSize, a.style.size * (label.count > 1 ? 0.95 : 1.2))
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: fontSize, weight: .bold),
            .foregroundColor: a.style.textColor.nsColor,
        ]
        let s = NSAttributedString(string: label, attributes: attrs)
        let size = s.size()
        Self.withFlippedAppKit(ctx) {
            s.draw(at: CGPoint(x: r.midX - size.width / 2, y: r.midY - size.height / 2))
        }
    }

    private func drawText(_ a: Annotation, ctx: CGContext) {
        let r = CanvasGeometry.bounds(of: a)
        if a.style.filled {
            ctx.addPath(CGPath(roundedRect: r, cornerWidth: min(a.style.cornerRadius, r.height / 2),
                               cornerHeight: min(a.style.cornerRadius, r.height / 2), transform: nil))
            ctx.setFillColor(a.style.fill.cgColor); ctx.fillPath()
            ctx.setShadow(offset: .zero, blur: 0, color: nil)
        }
        let s = NSAttributedString(string: a.text.isEmpty ? "Text" : a.text, attributes: CanvasGeometry.textAttributes(a))
        let p = CanvasGeometry.textPadding
        Self.withFlippedAppKit(ctx) {
            s.draw(with: r.insetBy(dx: p, dy: p), options: [.usesLineFragmentOrigin, .usesFontLeading])
        }
    }

    /// Dims the pictures everywhere except inside the spotlights. The dimming has the pictures'
    /// own shape, so the see-through corners of a window screenshot and the margin stay clean.
    private func drawSpotlights(ctx: CGContext) {
        guard let dimming = canvas.dimming else { return }
        ctx.saveGState()
        ctx.setAlpha(CGFloat(dimming) / 10)
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        for img in canvas.images {
            if let cg = picture(img) { Self.drawImage(cg, in: img.frame, ctx: ctx) }
        }
        ctx.setBlendMode(.sourceIn)
        ctx.setFillColor(CGColor(gray: 0, alpha: 1))
        ctx.fill(CGRect(origin: .zero, size: canvas.size))
        ctx.setBlendMode(.clear)
        let spotlights = canvas.annotations.filter { $0.kind == .spotlight }.map(bordered)
        for a in spotlights {
            if a.style.lineWidth > 0 { ctx.addPath(Self.boxPath(a)); ctx.fillPath() } else { ctx.fill(a.rect) }
        }
        ctx.endTransparencyLayer()
        ctx.restoreGState()
        // Borders go on after all the dimming, so one spotlight's never cuts into another's.
        for a in spotlights where a.style.lineWidth > 0 {
            ctx.saveGState()
            if a.style.shadow { Self.setShadow(ctx, size: a.style.shadowSize, direction: a.style.shadowDirection, alpha: 0.5) }
            drawOutline(a, path: Self.boxPath(a), ellipse: false, ctx: ctx)
            ctx.restoreGState()
        }
    }

    /// A spotlight at the edge of the picture doesn't make the canvas bigger, so its border is moved
    /// in far enough to show its whole thickness.
    private func bordered(_ a: Annotation) -> Annotation {
        let inset = a.style.lineWidth / 2
        let r = a.rect.intersection(CGRect(origin: .zero, size: canvas.size).insetBy(dx: inset, dy: inset))
        guard inset > 0, !r.isNull, r.width > 0, r.height > 0 else { return a }
        var b = a
        b.start = r.origin; b.end = CGPoint(x: r.maxX, y: r.maxY)
        return b
    }

    /// A rectangle with its rounded corners.
    private static func boxPath(_ a: Annotation) -> CGPath {
        let r = a.rect
        return CGPath(roundedRect: r, cornerWidth: min(a.style.cornerRadius, r.width / 2),
                      cornerHeight: min(a.style.cornerRadius, r.height / 2), transform: nil)
    }

    private func drawBlur(_ a: Annotation, ctx: CGContext) {
        let area = a.rect
        guard area.width > 1, area.height > 1 else { return }
        for img in canvas.images {
            let overlap = area.intersection(img.frame)
            guard !overlap.isNull, overlap.width > 1, overlap.height > 1,
                  let cg = ImageStore.cgImage(id: img.imageID, data: images[img.imageID]) else { continue }
            let sx = CGFloat(cg.width) / img.frame.width, sy = CGFloat(cg.height) / img.frame.height
            let px = CGRect(x: (overlap.minX - img.frame.minX) * sx, y: (overlap.minY - img.frame.minY) * sy,
                            width: overlap.width * sx, height: overlap.height * sy).integral
            guard let crop = cg.cropping(to: px) else { continue }
            let block = max(4, a.style.size)
            let w = max(1, Int(overlap.width / block)), h = max(1, Int(overlap.height / block))
            guard let small = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { continue }
            small.interpolationQuality = .medium
            small.draw(crop, in: CGRect(x: 0, y: 0, width: w, height: h))
            guard let tiny = small.makeImage() else { continue }
            ctx.saveGState()
            ctx.interpolationQuality = .none
            Self.drawImage(tiny, in: overlap, ctx: ctx)
            ctx.restoreGState()
        }
    }

    static func withFlippedAppKit(_ ctx: CGContext, _ body: () -> Void) {
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        body()
        NSGraphicsContext.restoreGraphicsState()
    }

    // MARK: Export

    func makeImage(scale: CGFloat = 2) -> CGImage? {
        let w = Int(ceil(canvas.size.width * scale)), h = Int(ceil(canvas.size.height * scale))
        guard w > 0, h > 0,
              let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        ctx.translateBy(x: 0, y: CGFloat(h))
        ctx.scaleBy(x: scale, y: -scale)
        draw(in: ctx)
        return ctx.makeImage()
    }

    func pngData(scale: CGFloat = 2) -> Data? {
        makeImage(scale: scale).flatMap { ImageStore.pngData($0, dpi: 72 * scale) }
    }
}
