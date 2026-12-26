import SwiftUI
import UIKit

/// The drawing surface. Finished ink lives in a bitmap; only what moved is redrawn, and touch
/// prediction draws slightly ahead of the finger to hide display latency.
final class InkCanvasUIView: UIView {
    var makeStroke: (() -> InkStroke)?
    var onPoints: ((InkStroke, ArraySlice<InkPoint>) -> Void)?
    var onEnd: ((InkStroke) -> Void)?
    var onCancel: (() -> Void)?

    private var bitmap: CGContext?
    private var document = DrawingDocument()
    private var base: UIImage?
    private var rendered: [String] = [] // ids of the strokes already in the bitmap, in order
    private var partner: InkStroke?

    private var active: InkStroke?
    private var activeTouch: UITouch?
    private var drawnSegments = 0
    private var predicted: [InkPoint] = []
    private var lastSample: (point: CGPoint, time: TimeInterval, weight: Double)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        contentMode = .redraw
        isMultipleTouchEnabled = false
        isAccessibilityElement = true
        accessibilityLabel = "משטח ציור"
        accessibilityTraits = .allowsDirectInteraction
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private var unit: CGFloat { bounds.width / NoteCanvas.side }

    // MARK: Content

    func update(document new: DrawingDocument, base newBase: UIImage?, partner newPartner: InkStroke?) {
        let ids = new.strokes.map(\.id)
        let onlyAppended = bitmap != nil && newBase === base && new.showsBase == document.showsBase && ids.starts(with: rendered)
        document = new
        base = newBase
        if !onlyAppended {
            rebuild()
        } else if ids.count > rendered.count, let bitmap {
            for stroke in new.strokes[rendered.count...] { InkRenderer.draw(stroke, in: bitmap) }
            rendered = ids
            setNeedsDisplay()
        }
        if partner != newPartner {
            partner = newPartner
            setNeedsDisplay()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let pixels = Int((bounds.width * traitCollection.displayScale).rounded())
        if pixels > 0, bitmap?.width != pixels { rebuild() }
    }

    private func rebuild() {
        let pixels = Int((bounds.width * traitCollection.displayScale).rounded())
        guard pixels > 0 else { return }
        if bitmap?.width != pixels {
            bitmap = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                               space: CGColorSpace(name: CGColorSpace.sRGB)!,
                               bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
            // UIKit coordinates: origin at the top left, note units.
            bitmap?.translateBy(x: 0, y: CGFloat(pixels))
            bitmap?.scaleBy(x: CGFloat(pixels) / NoteCanvas.side, y: -CGFloat(pixels) / NoteCanvas.side)
        }
        guard let bitmap else { return }
        let full = CGRect(x: 0, y: 0, width: NoteCanvas.side, height: NoteCanvas.side)
        bitmap.clear(full)
        if document.showsBase, let base {
            UIGraphicsPushContext(bitmap)
            base.draw(in: full)
            UIGraphicsPopContext()
        }
        document.strokes.forEach { InkRenderer.draw($0, in: bitmap) }
        rendered = document.strokes.map(\.id)
        if let active, active.tool != .marker { InkRenderer.drawSegments(of: active, from: 0, in: bitmap) }
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext(), let image = bitmap?.makeImage() else { return }
        context.saveGState()
        context.translateBy(x: 0, y: bounds.height)
        context.scaleBy(x: 1, y: -1)
        context.draw(image, in: bounds)
        context.restoreGState()
        context.scaleBy(x: unit, y: unit)
        if let partner { InkRenderer.draw(partner, in: context) }
        if var stroke = active {
            // Marker: the whole line. Others: the finished part is already in the bitmap.
            let first = stroke.tool == .marker ? 0 : drawnSegments
            stroke.points += predicted
            InkRenderer.drawSegments(of: stroke, from: first, in: context)
            InkRenderer.drawTail(of: stroke, in: context)
        }
    }

    // MARK: Touches

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard activeTouch == nil, let touch = touches.first, let stroke = makeStroke?() else { return }
        activeTouch = touch
        active = stroke
        drawnSegments = 0
        lastSample = nil
        append([touch])
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = activeTouch, touches.contains(touch) else { return }
        predicted = (event?.predictedTouches(for: touch) ?? []).map { point($0, weight: lastSample?.weight ?? 1) }
        append(event?.coalescedTouches(for: touch) ?? [touch])
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = activeTouch, touches.contains(touch) else { return }
        predicted = []
        append(event?.coalescedTouches(for: touch) ?? [touch])
        guard let stroke = active, let bitmap else { return }
        if stroke.tool == .marker {
            InkRenderer.draw(stroke, in: bitmap)
        } else {
            InkRenderer.drawTail(of: stroke, in: bitmap)
        }
        rendered.append(stroke.id)
        reset()
        onEnd?(stroke)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = activeTouch, touches.contains(touch) else { return }
        reset()
        rebuild()
        onCancel?()
    }

    private func reset() {
        activeTouch = nil
        active = nil
        predicted = []
        setNeedsDisplay()
    }

    private func append(_ samples: [UITouch]) {
        guard var stroke = active else { return }
        let start = stroke.points.count
        for sample in samples {
            let next = PointCodec.quantize(point(sample, weight: weight(sample)))
            if let last = stroke.points.last, hypot(next.x - last.x, next.y - last.y) < 1.2 { continue }
            stroke.points.append(next)
        }
        active = stroke
        if let bitmap, stroke.tool != .marker, stroke.points.count > start {
            InkRenderer.drawSegments(of: stroke, from: drawnSegments, in: bitmap)
            drawnSegments = InkRenderer.segmentCount(stroke)
        }
        setNeedsDisplay()
        if stroke.points.count > start { onPoints?(stroke, stroke.points[start...]) }
    }

    private func point(_ touch: UITouch, weight: Double) -> InkPoint {
        let location = touch.preciseLocation(in: self)
        return InkPoint(x: location.x / unit, y: location.y / unit, weight: weight)
    }

    /// Apple Pencil uses pressure. A finger has none, so quick strokes get slightly thinner.
    private func weight(_ touch: UITouch) -> Double {
        if touch.type == .pencil, touch.maximumPossibleForce > 0 {
            return 0.35 + 1.1 * touch.force / touch.maximumPossibleForce
        }
        let location = touch.preciseLocation(in: self)
        defer { lastSample = (location, touch.timestamp, lastSample?.weight ?? 1) }
        guard let last = lastSample, touch.timestamp > last.time else { return lastSample?.weight ?? 1 }
        let speed = hypot(location.x - last.point.x, location.y - last.point.y) / (touch.timestamp - last.time)
        let target = 1.15 - min(speed / 2200, 1) * 0.6
        let smooth = last.weight + (target - last.weight) * 0.18
        lastSample?.weight = smooth
        return smooth
    }
}

struct InkCanvas: UIViewRepresentable {
    var model: DrawingModel
    // Read in the parent's body, so every change triggers `updateUIView`.
    var document: DrawingDocument
    var base: UIImage?
    var partner: InkStroke?

    func makeUIView(context: Context) -> InkCanvasUIView {
        let view = InkCanvasUIView()
        view.makeStroke = { [model] in model.newStroke() }
        view.onPoints = { [model] in model.strokeMoved($0, new: $1) }
        view.onEnd = { [model] in model.finish($0) }
        view.onCancel = { [model] in model.strokeCancelled() }
        return view
    }

    func updateUIView(_ view: InkCanvasUIView, context: Context) {
        view.update(document: document, base: base, partner: partner)
    }
}
