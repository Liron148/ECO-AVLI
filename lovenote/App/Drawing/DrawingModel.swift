import SwiftUI

/// View model of the drawing screen, for both a private note and the shared live canvas.
@MainActor @Observable
final class DrawingModel {
    private(set) var document = DrawingDocument()
    /// The partner's drawing underneath, when drawing over a received note.
    private(set) var base: UIImage?
    /// The line the partner is drawing right now (shared canvas only).
    private(set) var partnerStroke: InkStroke?

    var tool: InkTool = .pen
    var color = InkPalette.colors[0]
    var paper: PaperColor = .yellow { didSet { saveDraft() } }
    var selectedItem: String?
    private var widths: [InkTool: Double] = [:]
    private var undoStack: [CanvasChange] = []
    private var redoStack: [CanvasChange] = []

    let live: LiveCanvas?
    private let draftURL: URL?
    private var draftTask: Task<Void, Never>?
    private var baseData: Data?
    private var isLoading = false
    private let clock: () -> Double

    /// `clock` returns server-aligned milliseconds.
    init(live: LiveCanvas? = nil, draftURL: URL? = nil, clock: @escaping () -> Double = { Date.now.timeIntervalSince1970 * 1000 }) {
        self.live = live
        self.draftURL = draftURL
        self.clock = clock
        loadDraft()
    }

    var width: Double {
        get { widths[tool] ?? tool.defaultWidth }
        set { widths[tool] = newValue }
    }

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }
    var isEmpty: Bool { document.isEmpty && (base == nil || !document.showsBase) }
    /// Sending the partner's own drawing back unchanged makes no sense.
    var canSend: Bool { !document.isEmpty }

    // MARK: Strokes

    func newStroke() -> InkStroke {
        selectedItem = nil
        let stroke = InkStroke(id: UUID().uuidString, tool: tool, color: color, width: width, order: clock(), points: [])
        live?.begin(stroke)
        return stroke
    }

    func strokeMoved(_ stroke: InkStroke, new: ArraySlice<InkPoint>) { live?.extend(with: new) }
    func strokeCancelled() { live?.cancelStroke() }
    func finish(_ stroke: InkStroke) { commit(CanvasChange(addedStrokes: [stroke])) }

    // MARK: Text and stickers

    func add(_ kind: CanvasItem.Kind, _ text: String) {
        let trimmed = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(120))
        guard !trimmed.isEmpty else { return }
        var item = CanvasItem(id: UUID().uuidString, kind: kind, text: trimmed, color: color,
                              x: 500 + .random(in: -40...40), y: 460 + .random(in: -40...40), scale: 1,
                              rotation: kind == .sticker ? .random(in: -8...8) : 0, order: clock())
        let width = Double(InkRenderer.size(of: item).width)
        item.scale = min(1.0, 880.0 / max(1.0, width))
        commit(CanvasChange(addedItems: [item]))
        selectedItem = item.id
    }

    func update(_ item: CanvasItem) {
        guard let old = document.items.first(where: { $0.id == item.id }), old != item else { return }
        commit(CanvasChange(removedItems: [old], addedItems: [item]))
    }

    func deleteSelected() {
        guard let item = document.items.first(where: { $0.id == selectedItem }) else { return }
        selectedItem = nil
        commit(CanvasChange(removedItems: [item]))
    }

    // MARK: History

    func clear() {
        guard !isEmpty else { return }
        selectedItem = nil
        commit(CanvasChange(removedStrokes: document.strokes, removedItems: document.items,
                            hidesBase: base != nil && document.showsBase))
    }

    func undo() {
        guard let change = undoStack.popLast() else { return }
        redoStack.append(change)
        perform(change.inverse)
    }

    func redo() {
        guard let change = redoStack.popLast() else { return }
        undoStack.append(change)
        perform(change)
    }

    private func commit(_ change: CanvasChange) {
        undoStack.append(change)
        redoStack.removeAll()
        perform(change)
    }

    private func perform(_ change: CanvasChange) {
        document.apply(change)
        if let selectedItem, !document.items.contains(where: { $0.id == selectedItem }) { self.selectedItem = nil }
        live?.publish(change)
        saveDraft()
    }

    // MARK: Base drawing

    func drawOver(_ image: UIImage, paper: PaperColor) {
        reset()
        base = image
        baseData = image.pngData()
        self.paper = paper
    }

    func reset() {
        document = DrawingDocument()
        base = nil
        baseData = nil
        undoStack = []
        redoStack = []
        selectedItem = nil
        saveDraft()
    }

    // MARK: Shared canvas

    func startLive() {
        live?.start { [weak self] event in
            guard let self else { return }
            switch event {
            case .stroke(let stroke): if !document.strokes.contains(stroke) { document.put(stroke) }
            case .strokeRemoved(let id): document.removeStroke(id)
            case .item(let item): if !document.items.contains(item) { document.put(item) }
            case .itemRemoved(let id): document.removeItem(id)
            case .partnerStroke(let stroke): partnerStroke = stroke
            }
        }
    }

    func stopLive() { live?.stop() }

    // MARK: Draft (a private note survives closing the app)

    private struct Draft: Codable { var document: DrawingDocument; var paper: PaperColor; var base: Data? }

    /// Waits for a short pause in drawing, then writes in the background.
    private func saveDraft() {
        guard draftURL != nil, !isLoading else { return }
        draftTask?.cancel()
        draftTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            self?.saveDraftNow()
        }
    }

    func saveDraftNow() {
        guard let draftURL else { return }
        draftTask?.cancel()
        if isEmpty {
            try? FileManager.default.removeItem(at: draftURL)
        } else if let data = try? JSONEncoder().encode(Draft(document: document, paper: paper, base: baseData)) {
            try? data.write(to: draftURL, options: [.atomic, .completeFileProtection])
        }
    }

    private func loadDraft() {
        guard let draftURL, let data = try? Data(contentsOf: draftURL),
              let draft = try? JSONDecoder().decode(Draft.self, from: data) else { return }
        isLoading = true
        defer { isLoading = false }
        baseData = draft.base
        base = draft.base.flatMap(UIImage.init(data:))
        document = draft.document
        paper = draft.paper
    }
}

enum InkPalette {
    static let colors = ["3B2230", "FF4D6D", "D6336C", "7B5CD6", "3D7DD8", "2F9E76", "F08C00", "8A5A44", "FFFFFF"]
    static let names = ["דיו", "אדום לב", "ורוד עמוק", "סגול", "כחול", "ירוק", "כתום", "חום", "לבן"]
    static let emoji = ["❤️", "🥰", "😘", "😂", "🥹", "😍", "🤗", "😴", "🌹", "🌸", "🌙", "☀️", "⭐️", "🔥", "🎈", "🎁",
                        "☕️", "🍕", "🍫", "🐶", "🐱", "🧸", "🐝", "🦄", "✈️", "🏠", "💍", "💌", "💋", "🌈", "🍓", "🎉"]
    static let labels = ["בוקר טוב", "לילה טוב", "געגועים", "חיבוק", "נשיקה", "מזל טוב", "סליחה", "תודה"]
}
