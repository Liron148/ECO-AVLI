import UIKit

/// Draws strokes and items with Core Graphics in the 1000 × 1000 note space.
/// Pen, pencil and eraser are built from independent segments, so drawing them piece by piece
/// while the finger moves gives the same pixels as drawing the finished stroke.
enum InkRenderer {
    static func segmentCount(_ stroke: InkStroke) -> Int { max(0, stroke.points.count - 1) }

    static func draw(_ stroke: InkStroke, in context: CGContext) {
        drawSegments(of: stroke, from: 0, in: context)
        drawTail(of: stroke, in: context)
    }

    /// Segments from `first` on, without the last half-step (see `drawTail`).
    static func drawSegments(of stroke: InkStroke, from first: Int, in context: CGContext) {
        context.saveGState()
        defer { context.restoreGState() }
        if stroke.tool == .marker {
            drawMarker(stroke, in: context)
            return
        }
        prepare(stroke, in: context)
        for index in first..<max(first, segmentCount(stroke)) {
            let segment = Segment(stroke.points, index)
            if stroke.tool == .pencil {
                drawPencil(segment, index: index, stroke: stroke, in: context)
            } else {
                context.setLineWidth(width(stroke, index))
                context.move(to: segment.start)
                context.addQuadCurve(to: segment.end, control: segment.control)
                context.strokePath()
            }
        }
    }

    /// The end of the line, up to the fingertip. A single tap becomes a dot.
    static func drawTail(of stroke: InkStroke, in context: CGContext) {
        guard stroke.tool != .marker, let last = stroke.points.last else { return }
        context.saveGState()
        defer { context.restoreGState() }
        prepare(stroke, in: context)
        let count = stroke.points.count
        let start = count > 1 ? mid(stroke.points[count - 2], last) : last.cg
        if stroke.tool == .pencil {
            drawPencil(Segment(start: start, control: mid(start, last.cg), end: last.cg), index: count, stroke: stroke, in: context)
        } else {
            context.setLineWidth(width(stroke, count - 1))
            context.move(to: start)
            context.addLine(to: last.cg)
            context.strokePath()
        }
    }

    // MARK: Tools

    private static func prepare(_ stroke: InkStroke, in context: CGContext) {
        context.setLineCap(.round)
        context.setLineJoin(.round)
        if stroke.tool == .eraser {
            context.setBlendMode(.clear)
            context.setStrokeColor(UIColor.black.cgColor)
        } else {
            context.setStrokeColor(UIColor(hexString: stroke.color).cgColor)
            context.setFillColor(UIColor(hexString: stroke.color).cgColor)
        }
    }

    private static func width(_ stroke: InkStroke, _ index: Int) -> CGFloat {
        stroke.tool == .eraser ? stroke.width : stroke.width * stroke.points[index].weight
    }

    /// One path, one alpha: a marker never darkens where its own line crosses itself.
    private static func drawMarker(_ stroke: InkStroke, in context: CGContext) {
        guard let first = stroke.points.first, let last = stroke.points.last else { return }
        let path = CGMutablePath()
        path.move(to: first.cg)
        for index in 0..<segmentCount(stroke) {
            let segment = Segment(stroke.points, index)
            path.addQuadCurve(to: segment.end, control: segment.control)
        }
        path.addLine(to: last.cg)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        context.setLineWidth(stroke.width)
        context.setAlpha(0.45)
        context.setStrokeColor(UIColor(hexString: stroke.color).cgColor)
        context.addPath(path)
        context.strokePath()
    }

    /// Graphite: grains scattered across the line. The grain is seeded by the stroke id, so both
    /// phones and the exported picture show the same texture.
    private static func drawPencil(_ segment: Segment, index: Int, stroke: InkStroke, in context: CGContext) {
        var random = SeededRandom(stroke.id, index)
        let radius = stroke.width * min(1, stroke.points[min(index, stroke.points.count - 1)].weight) / 2
        let steps = max(1, Int((segment.length / 1.6).rounded(.up)))
        context.setAlpha(0.5)
        for step in 0..<steps {
            let center = segment.point(at: (Double(step) + 0.5) / Double(steps))
            for _ in 0..<max(3, Int(radius)) {
                let angle = random.next() * 2 * .pi
                let distance = random.next().squareRoot() * radius
                let grain = 0.7 + random.next() * 1.5
                context.addEllipse(in: CGRect(x: center.x + cos(angle) * distance - grain / 2,
                                              y: center.y + sin(angle) * distance - grain / 2, width: grain, height: grain))
            }
        }
        context.fillPath()
    }

    // MARK: Text and stickers

    static let textSize: Double = 110
    static let stickerSize: Double = 190

    /// Words ("לילה טוב") become a paper label; a single emoji is drawn as is.
    static func isLabel(_ item: CanvasItem) -> Bool {
        item.kind == .sticker && item.text.unicodeScalars.contains { $0.properties.isAlphabetic }
    }

    static func attributedText(for item: CanvasItem) -> NSAttributedString {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        style.baseWritingDirection = .natural
        let label = isLabel(item)
        let font: UIFont = item.kind == .sticker && !label
            ? .systemFont(ofSize: stickerSize)
            : UIFont(name: Theme.handwriting, size: label ? 84 : textSize) ?? .systemFont(ofSize: textSize)
        return NSAttributedString(string: item.text, attributes: [
            .font: font, .paragraphStyle: style, .foregroundColor: label ? UIColor.white : UIColor(hexString: item.color),
        ])
    }

    /// The handwriting face leans past its measured width, so it always gets room around it.
    private static func margin(of item: CanvasItem) -> CGSize {
        if isLabel(item) { return CGSize(width: 60, height: 24) }
        return item.kind == .text ? CGSize(width: 34, height: 14) : .zero
    }

    /// Unrotated, unscaled size in note units.
    static func size(of item: CanvasItem) -> CGSize {
        var size = attributedText(for: item).boundingRect(
            with: CGSize(width: 4000, height: 4000), options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil).size
        let margin = margin(of: item)
        return CGSize(width: ceil(size.width) + margin.width * 2, height: ceil(size.height) + margin.height * 2)
    }

    static func draw(_ item: CanvasItem, in context: CGContext) {
        let size = size(of: item)
        context.saveGState()
        context.translateBy(x: item.x, y: item.y)
        context.rotate(by: item.rotation * .pi / 180)
        context.scaleBy(x: item.scale, y: item.scale)
        drawContent(of: item, size: size, in: context)
        context.restoreGState()
    }

    /// Centred on the origin.
    private static func drawContent(of item: CanvasItem, size: CGSize, in context: CGContext) {
        var rect = CGRect(x: -size.width / 2, y: -size.height / 2, width: size.width, height: size.height)
        if isLabel(item) {
            context.setFillColor(UIColor(hexString: item.color).cgColor)
            context.addPath(CGPath(roundedRect: rect, cornerWidth: 34, cornerHeight: 34, transform: nil))
            context.fillPath()
        }
        rect = rect.insetBy(dx: margin(of: item).width, dy: margin(of: item).height)
        UIGraphicsPushContext(context)
        attributedText(for: item).draw(with: rect, options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
        UIGraphicsPopContext()
    }

    /// The bitmap shown on screen while an item is being moved, so the canvas and the final
    /// picture cannot differ.
    static func image(of item: CanvasItem, pixelsPerUnit: CGFloat) -> UIImage {
        let size = size(of: item)
        let format = UIGraphicsImageRendererFormat()
        format.scale = max(0.2, min(4, pixelsPerUnit * item.scale))
        format.opaque = false
        return UIGraphicsImageRenderer(size: size, format: format).image { renderer in
            renderer.cgContext.translateBy(x: size.width / 2, y: size.height / 2)
            drawContent(of: item, size: size, in: renderer.cgContext)
        }
    }

    // MARK: Export

    /// The drawing on a transparent background, so the widget can put it on any paper colour.
    static func exportImage(_ document: DrawingDocument, base: UIImage?, pixels: CGFloat = 900) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        return UIGraphicsImageRenderer(size: CGSize(width: pixels, height: pixels), format: format).image { renderer in
            let context = renderer.cgContext
            if document.showsBase { base?.draw(in: CGRect(x: 0, y: 0, width: pixels, height: pixels)) }
            context.scaleBy(x: pixels / NoteCanvas.side, y: pixels / NoteCanvas.side)
            document.strokes.forEach { draw($0, in: context) }
            document.items.forEach { draw($0, in: context) }
        }
    }

    /// Notes must stay under the 3 MB limit in storage.rules.
    static func exportPNG(_ document: DrawingDocument, base: UIImage?) -> Data? {
        for pixels in [900, 700, 500] as [CGFloat] {
            if let data = exportImage(document, base: base, pixels: pixels).pngData(), data.count < 2_800_000 { return data }
        }
        return nil
    }

    /// Drawing + paper, for the photo library.
    @MainActor static func picture(_ drawing: UIImage, on paper: PaperColor) -> UIImage {
        let side: CGFloat = 1500
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { renderer in
            let bounds = CGRect(x: 0, y: 0, width: side, height: side)
            paper.uiColor.setFill()
            renderer.fill(bounds)
            if let texture = UIImage(named: "PaperTexture") {
                renderer.cgContext.saveGState()
                renderer.cgContext.setBlendMode(.multiply)
                renderer.cgContext.setAlpha(0.55)
                UIColor(patternImage: texture).setFill()
                UIRectFillUsingBlendMode(bounds, .multiply)
                renderer.cgContext.restoreGState()
            }
            drawing.draw(in: bounds.insetBy(dx: side * 0.04, dy: side * 0.04))
        }
    }

    // MARK: Geometry

    private struct Segment {
        var start: CGPoint
        var control: CGPoint
        var end: CGPoint

        init(start: CGPoint, control: CGPoint, end: CGPoint) {
            (self.start, self.control, self.end) = (start, control, end)
        }

        /// Segment 0 runs from the first point to the first midpoint; segment i between midpoints.
        init(_ points: [InkPoint], _ index: Int) {
            end = mid(points[index], points[index + 1])
            control = points[index].cg
            start = index == 0 ? points[0].cg : mid(points[index - 1], points[index])
        }

        var length: Double {
            hypot(control.x - start.x, control.y - start.y) + hypot(end.x - control.x, end.y - control.y)
        }

        func point(at t: Double) -> CGPoint {
            let u = 1 - t
            return CGPoint(x: u * u * start.x + 2 * u * t * control.x + t * t * end.x,
                           y: u * u * start.y + 2 * u * t * control.y + t * t * end.y)
        }
    }

    private static func mid(_ a: InkPoint, _ b: InkPoint) -> CGPoint { CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }
    private static func mid(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }

    private struct SeededRandom {
        private var state: UInt64

        init(_ id: String, _ index: Int) {
            state = id.utf8.reduce(0xCBF2_9CE4_8422_2325) { ($0 ^ UInt64($1)) &* 0x100_0000_01B3 }
            state ^= UInt64(index) &* 0x9E37_79B9_7F4A_7C15
        }

        mutating func next() -> Double { // SplitMix64, 0..<1
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return Double((z ^ (z >> 31)) >> 11) / Double(1 << 53)
        }
    }
}

extension InkPoint {
    var cg: CGPoint { CGPoint(x: x, y: y) }
}
