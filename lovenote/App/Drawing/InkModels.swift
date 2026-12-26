import Foundation

enum InkTool: String, Codable, CaseIterable, Identifiable, Sendable {
    case pen, pencil, marker, eraser
    var id: String { rawValue }

    var title: String {
        switch self {
        case .pen: "עט"
        case .pencil: "עיפרון"
        case .marker: "טוש"
        case .eraser: "מחק"
        }
    }

    var symbol: String {
        switch self {
        case .pen: "pencil.tip"
        case .pencil: "pencil"
        case .marker: "highlighter"
        case .eraser: "eraser"
        }
    }

    var defaultWidth: Double {
        switch self {
        case .pen: 12
        case .pencil: 14
        case .marker: 44
        case .eraser: 60
        }
    }

    var widthRange: ClosedRange<Double> {
        switch self {
        case .pen: 4...40
        case .pencil: 6...40
        case .marker: 20...100
        case .eraser: 20...140
        }
    }
}

/// Every note is a 1000 × 1000 square, whatever the size of the iPhone it was drawn on.
enum NoteCanvas {
    static let side: Double = 1000
}

struct InkPoint: Equatable, Sendable {
    var x: Double
    var y: Double
    /// Relative thickness, 0.1…1.5 (from Apple Pencil pressure or finger speed).
    var weight: Double
}

struct InkStroke: Identifiable, Equatable, Sendable {
    var id: String
    var tool: InkTool
    var color: String // RRGGBB
    var width: Double
    /// Server-clock milliseconds at which the stroke began. Gives both phones the same layering.
    var order: Double
    var points: [InkPoint]
}

struct CanvasItem: Identifiable, Equatable, Codable, Sendable {
    enum Kind: String, Codable, Sendable { case text, sticker }

    var id: String
    var kind: Kind
    var text: String
    var color: String
    var x: Double
    var y: Double
    var scale: Double
    var rotation: Double // degrees
    var order: Double
}

/// Points travel as base64 of little-endian Int16 triples: small, and identical on both phones.
enum PointCodec {
    static func encode(_ points: some Collection<InkPoint>) -> String {
        var bytes = Data(capacity: points.count * 6)
        func put(_ value: Double) {
            let clamped = Int16(max(-32000, min(32000, value.rounded())))
            withUnsafeBytes(of: clamped.littleEndian) { bytes.append(contentsOf: $0) }
        }
        for p in points {
            put(p.x * 10)
            put(p.y * 10)
            put(p.weight * 1000)
        }
        return bytes.base64EncodedString()
    }

    static func decode(_ text: String) -> [InkPoint] {
        guard let data = Data(base64Encoded: text) else { return [] }
        let bytes = [UInt8](data)
        func value(_ index: Int) -> Double {
            Double(Int16(bitPattern: UInt16(bytes[index]) | UInt16(bytes[index + 1]) << 8))
        }
        return stride(from: 0, to: bytes.count - bytes.count % 6, by: 6).map {
            InkPoint(x: value($0) / 10, y: value($0 + 2) / 10, weight: value($0 + 4) / 1000)
        }
    }

    /// What the other phone will see after the round trip.
    static func quantize(_ point: InkPoint) -> InkPoint {
        InkPoint(x: (point.x * 10).rounded() / 10, y: (point.y * 10).rounded() / 10,
                 weight: (point.weight * 1000).rounded() / 1000)
    }
}

extension InkStroke: Codable {
    private enum CodingKeys: String, CodingKey { case id, tool, color, width, order, points }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: try c.decode(String.self, forKey: .id), tool: try c.decode(InkTool.self, forKey: .tool),
                  color: try c.decode(String.self, forKey: .color), width: try c.decode(Double.self, forKey: .width),
                  order: try c.decode(Double.self, forKey: .order),
                  points: PointCodec.decode(try c.decode(String.self, forKey: .points)))
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(tool, forKey: .tool)
        try c.encode(color, forKey: .color)
        try c.encode(width, forKey: .width)
        try c.encode(order, forKey: .order)
        try c.encode(PointCodec.encode(points), forKey: .points)
    }
}

struct DrawingDocument: Equatable, Codable, Sendable {
    private(set) var strokes: [InkStroke] = []
    private(set) var items: [CanvasItem] = []
    /// False once "clear" also removed the partner's drawing underneath.
    var showsBase = true

    var isEmpty: Bool { strokes.isEmpty && items.isEmpty }

    mutating func apply(_ change: CanvasChange) {
        let goneStrokes = Set(change.removedStrokes.map(\.id)), goneItems = Set(change.removedItems.map(\.id))
        strokes.removeAll { goneStrokes.contains($0.id) }
        items.removeAll { goneItems.contains($0.id) }
        change.addedStrokes.forEach { put($0) }
        change.addedItems.forEach { put($0) }
        if change.hidesBase { showsBase = false }
        if change.showsBase { showsBase = true }
    }

    mutating func put(_ stroke: InkStroke) {
        strokes.removeAll { $0.id == stroke.id }
        let index = strokes.lastIndex { ($0.order, $0.id) < (stroke.order, stroke.id) }.map { $0 + 1 } ?? 0
        strokes.insert(stroke, at: index)
    }

    mutating func put(_ item: CanvasItem) {
        items.removeAll { $0.id == item.id }
        let index = items.lastIndex { ($0.order, $0.id) < (item.order, item.id) }.map { $0 + 1 } ?? 0
        items.insert(item, at: index)
    }

    mutating func removeStroke(_ id: String) { strokes.removeAll { $0.id == id } }
    mutating func removeItem(_ id: String) { items.removeAll { $0.id == id } }
}

/// One undoable step. It names only the elements it touched, so on the shared canvas my "undo"
/// never removes something my partner drew.
struct CanvasChange: Equatable, Sendable {
    var removedStrokes: [InkStroke] = []
    var addedStrokes: [InkStroke] = []
    var removedItems: [CanvasItem] = []
    var addedItems: [CanvasItem] = []
    var hidesBase = false
    var showsBase = false

    var inverse: CanvasChange {
        CanvasChange(removedStrokes: addedStrokes, addedStrokes: removedStrokes, removedItems: addedItems,
                     addedItems: removedItems, hidesBase: showsBase, showsBase: hidesBase)
    }
}
