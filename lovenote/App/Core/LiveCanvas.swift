import FirebaseDatabase
import Foundation

/// The shared canvas: finished strokes are stored one by one, and the stroke being drawn right now
/// is streamed in small chunks, so the partner sees the line grow.
@MainActor @Observable
final class LiveCanvas {
    enum Event {
        case stroke(InkStroke), strokeRemoved(String)
        case item(CanvasItem), itemRemoved(String)
        case partnerStroke(InkStroke?)
    }

    private(set) var partnerIsHere = false
    private(set) var isConnected = false

    @ObservationIgnored private let backend: Backend
    @ObservationIgnored private let root: DatabaseReference
    @ObservationIgnored private let uid: String
    @ObservationIgnored private let partnerId: String
    @ObservationIgnored private var observers: [(DatabaseReference, DatabaseHandle)] = []

    @ObservationIgnored private var buffer: [InkPoint] = []
    @ObservationIgnored private var chunk = 0
    @ObservationIgnored private var flushTask: Task<Void, Never>?

    init(backend: Backend, coupleId: String, uid: String, partnerId: String) {
        self.backend = backend
        self.uid = uid
        self.partnerId = partnerId
        root = backend.ref("live/\(coupleId)")
    }

    private var myPartial: DatabaseReference { root.child("partials/\(uid)") }
    private var myPresence: DatabaseReference { root.child("presence/\(uid)") }

    // MARK: Receiving

    func start(_ handler: @escaping @MainActor (Event) -> Void) {
        guard observers.isEmpty else { return }
        func on(_ ref: DatabaseReference, _ type: DataEventType, _ run: @escaping @MainActor (DataSnapshot) -> Void) {
            // Firebase calls back on the main queue.
            observers.append((ref, ref.observe(type) { snapshot in MainActor.assumeIsolated { run(snapshot) } }))
        }
        let strokes = root.child("strokes"), items = root.child("items")
        for type in [DataEventType.childAdded, .childChanged] {
            on(strokes, type) { if let stroke = Self.stroke($0) { handler(.stroke(stroke)) } }
            on(items, type) { if let item = Self.item($0) { handler(.item(item)) } }
        }
        on(strokes, .childRemoved) { handler(.strokeRemoved($0.key)) }
        on(items, .childRemoved) { handler(.itemRemoved($0.key)) }
        on(root.child("partials/\(partnerId)"), .value) { handler(.partnerStroke(Self.partial($0))) }
        on(root.child("presence/\(partnerId)"), .value) { [weak self] in self?.partnerIsHere = $0.exists() }
        on(backend.ref(".info/connected"), .value) { [weak self] in
            guard let self else { return }
            isConnected = $0.value as? Bool ?? false
            guard isConnected else { return }
            // Re-announced after every reconnect; the server cleans up if the phone disappears.
            myPresence.onDisconnectRemoveValue()
            myPartial.onDisconnectRemoveValue()
            myPresence.setValue(ServerValue.timestamp())
        }
    }

    func stop() {
        flushTask?.cancel()
        flushTask = nil
        observers.forEach { $0.0.removeObserver(withHandle: $0.1) }
        observers = []
        myPartial.removeValue()
        myPresence.removeValue()
        partnerIsHere = false
    }

    // MARK: Sending

    func begin(_ stroke: InkStroke) {
        buffer = []
        chunk = 0
        myPartial.setValue(["id": stroke.id, "tool": stroke.tool.rawValue, "color": stroke.color,
                            "width": stroke.width, "order": stroke.order])
    }

    func extend(with points: ArraySlice<InkPoint>) {
        buffer.append(contentsOf: points)
        guard flushTask == nil else { return }
        flushTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(45)) // about 20 updates a second
            guard !Task.isCancelled else { return }
            self?.flush()
        }
    }

    private func flush() {
        flushTask = nil
        guard !buffer.isEmpty else { return }
        myPartial.child("chunks/\(String(format: "%05d", chunk))").setValue(PointCodec.encode(buffer))
        buffer = []
        chunk += 1
    }

    func cancelStroke() {
        flushTask?.cancel()
        flushTask = nil
        buffer = []
        myPartial.removeValue()
    }

    /// Finished strokes, items, undo and clear all arrive here, as one atomic update.
    func publish(_ change: CanvasChange) {
        flushTask?.cancel()
        flushTask = nil
        buffer = []
        var update: [String: Any] = [:]
        change.removedStrokes.forEach { update["strokes/\($0.id)"] = NSNull() }
        change.removedItems.forEach { update["items/\($0.id)"] = NSNull() }
        change.addedStrokes.forEach { update["strokes/\($0.id)"] = Self.encode($0) }
        change.addedItems.forEach { update["items/\($0.id)"] = Self.encode($0) }
        update["partials/\(uid)"] = NSNull()
        root.updateChildValues(update)
    }

    // MARK: Format

    private static func encode(_ s: InkStroke) -> [String: Any] {
        ["tool": s.tool.rawValue, "color": s.color, "width": s.width, "order": s.order, "points": PointCodec.encode(s.points)]
    }

    private static func encode(_ i: CanvasItem) -> [String: Any] {
        ["kind": i.kind.rawValue, "text": i.text, "color": i.color, "x": i.x, "y": i.y,
         "scale": i.scale, "rotation": i.rotation, "order": i.order]
    }

    private static func stroke(_ snapshot: DataSnapshot) -> InkStroke? {
        guard let v = snapshot.value as? [String: Any], let points = v["points"] as? String else { return nil }
        return header(v, id: snapshot.key, points: PointCodec.decode(points))
    }

    private static func partial(_ snapshot: DataSnapshot) -> InkStroke? {
        guard let v = snapshot.value as? [String: Any], let id = v["id"] as? String else { return nil }
        // Order matters, and keys like "00000" may arrive as an array or a dictionary, so walk the children.
        let chunks = snapshot.childSnapshot(forPath: "chunks").children.allObjects as? [DataSnapshot] ?? []
        let points = chunks.sorted { $0.key < $1.key }.flatMap { PointCodec.decode($0.value as? String ?? "") }
        return points.isEmpty ? nil : header(v, id: id, points: points)
    }

    private static func header(_ v: [String: Any], id: String, points: [InkPoint]) -> InkStroke? {
        guard let tool = (v["tool"] as? String).flatMap(InkTool.init), let color = v["color"] as? String,
              let width = v["width"] as? Double, let order = v["order"] as? Double else { return nil }
        return InkStroke(id: id, tool: tool, color: color, width: width, order: order, points: points)
    }

    private static func item(_ snapshot: DataSnapshot) -> CanvasItem? {
        guard let v = snapshot.value as? [String: Any], let kind = (v["kind"] as? String).flatMap(CanvasItem.Kind.init),
              let text = v["text"] as? String, let color = v["color"] as? String, let x = v["x"] as? Double,
              let y = v["y"] as? Double, let scale = v["scale"] as? Double, let rotation = v["rotation"] as? Double,
              let order = v["order"] as? Double else { return nil }
        return CanvasItem(id: snapshot.key, kind: kind, text: text, color: color, x: x, y: y, scale: scale,
                          rotation: rotation, order: order)
    }
}
