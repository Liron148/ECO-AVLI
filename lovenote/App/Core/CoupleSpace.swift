import FirebaseDatabase
import FirebaseStorage
import SwiftUI
import WidgetKit

/// Everything the two partners share, kept up to date by the server.
@MainActor @Observable
final class CoupleSpace {
    let coupleId: String
    let uid: String
    let partnerId: String

    private(set) var partner: Profile?
    private(set) var notes: [Note] = [] // newest first
    private(set) var waiting: [WaitingNote] = []
    private(set) var metDate: Date?
    private(set) var hasLoaded = false

    let outbox: Outbox
    let live: LiveCanvas

    @ObservationIgnored private let backend: Backend
    @ObservationIgnored private let images: NoteImages
    @ObservationIgnored private var observers: [(DatabaseReference, DatabaseHandle)] = []
    @ObservationIgnored private var clockOffset: Double = 0
    @ObservationIgnored private var newestReceived: Note?

    init(backend: Backend, coupleId: String, uid: String, partnerId: String, storageRoot: URL = .applicationSupportDirectory) {
        self.backend = backend
        self.coupleId = coupleId
        self.uid = uid
        self.partnerId = partnerId
        images = NoteImages(storage: backend.storage, coupleId: coupleId, root: storageRoot)
        outbox = Outbox(backend: backend, coupleId: coupleId, uid: uid, root: storageRoot)
        live = LiveCanvas(backend: backend, coupleId: coupleId, uid: uid, partnerId: partnerId)
        observe()
        outbox.sendNow()
    }

    private func observe() {
        func on(_ path: String, _ run: @escaping @MainActor (DataSnapshot) -> Void) {
            let ref = backend.ref(path)
            observers.append((ref, ref.observe(.value) { snapshot in MainActor.assumeIsolated { run(snapshot) } }))
        }
        on("users/\(partnerId)/profile") { [weak self] in self?.partner = Profile($0) }
        on("couples/\(coupleId)/metDate") { [weak self] in
            self?.metDate = ($0.value as? String).flatMap(DayStamp.date)
        }
        on("notes/\(coupleId)") { [weak self] in self?.received($0) }
        on("pending/\(coupleId)/\(uid)") { [weak self] in
            self?.waiting = ($0.children.allObjects as? [DataSnapshot] ?? []).compactMap(WaitingNote.init)
                .sorted { ($0.delivery.date ?? .now) < ($1.delivery.date ?? .now) }
        }
        on(".info/serverTimeOffset") { [weak self] in self?.clockOffset = $0.value as? Double ?? 0 }
    }

    func stop() {
        observers.forEach { $0.0.removeObserver(withHandle: $0.1) }
        observers = []
        live.stop()
        outbox.stop()
    }

    private func received(_ snapshot: DataSnapshot) {
        notes = (snapshot.children.allObjects as? [DataSnapshot] ?? []).compactMap(Note.init)
            .sorted { $0.createdAt > $1.createdAt }
        hasLoaded = true
        let newest = latestReceived
        if newest != newestReceived {
            newestReceived = newest
            Task { // the app is open: refresh the widget without waiting for a push
                try? await FeedClient().refresh()
                WidgetCenter.shared.reloadAllTimelines()
            }
        }
    }

    // MARK: Reading

    var latestReceived: Note? { notes.first { $0.authorId == partnerId } }
    var partnerName: String { partner?.name ?? "בן/בת הזוג" }
    /// Milliseconds on the server's clock, so both phones agree on what was drawn first.
    func serverNow() -> Double { Date.now.timeIntervalSince1970 * 1000 + clockOffset }

    var daysTogether: Int? {
        metDate.flatMap { Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: $0),
                                                          to: Calendar.current.startOfDay(for: .now)).day }
    }

    func image(for note: Note) async throws -> UIImage {
        do {
            return try await images.image(note.id)
        } catch let error as NSError where error.domain == StorageErrorDomain && error.code == StorageErrorCode.unauthorized.rawValue {
            try await backend.refreshToken()
            return try await images.image(note.id)
        }
    }

    // MARK: Writing

    @discardableResult
    func send(png: Data, paper: PaperColor, delivery: Delivery) throws -> Outbox.Item {
        let item = try outbox.enqueue(png: png, paper: paper, delivery: delivery)
        images.seed(item.id, png: png)
        return item
    }

    func react(_ reaction: Reaction?, to note: Note) {
        backend.ref("notes/\(coupleId)/\(note.id)/reactions/\(uid)").setValue(reaction?.rawValue)
        SharedStore.shared.setMyReaction(reaction?.rawValue, noteId: note.id)
        WidgetCenter.shared.reloadAllTimelines()
    }

    func toggleFavorite(_ note: Note) {
        backend.ref("notes/\(coupleId)/\(note.id)/favorites/\(uid)").setValue(note.favorites.contains(uid) ? nil : true)
    }

    func delete(_ note: Note) { backend.ref("notes/\(coupleId)/\(note.id)").removeValue() }
    func cancel(_ note: WaitingNote) { backend.ref("pending/\(coupleId)/\(uid)/\(note.id)").removeValue() }
    func setMetDate(_ date: Date?) { backend.ref("couples/\(coupleId)/metDate").setValue(date.map(DayStamp.string)) }
    func isFavorite(_ note: Note) -> Bool { note.favorites.contains(uid) }
    func isMine(_ note: Note) -> Bool { note.authorId == uid }
}

/// A calendar day without a time zone, "2020-02-14".
enum DayStamp {
    private static var calendar: Calendar { Calendar(identifier: .gregorian) }

    static func string(_ date: Date) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    static func date(_ text: String) -> Date? {
        let parts = text.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }
}

/// Note pictures: memory, then disk (works offline), then Firebase Storage.
@MainActor
final class NoteImages {
    private let storage: Storage
    private let coupleId: String
    private let folder: URL
    private let memory = NSCache<NSString, UIImage>()
    private var running: [String: Task<UIImage, Error>] = [:]

    init(storage: Storage, coupleId: String, root: URL) {
        self.storage = storage
        self.coupleId = coupleId
        folder = root.appending(path: "Notes/\(coupleId)", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        memory.countLimit = 40
    }

    private func file(_ id: String) -> URL { folder.appending(path: "\(id).png") }

    func seed(_ id: String, png: Data) { try? png.write(to: file(id), options: [.atomic, .completeFileProtection]) }

    func image(_ id: String) async throws -> UIImage {
        if let hit = memory.object(forKey: id as NSString) { return hit }
        if let task = running[id] { return try await task.value }
        let url = file(id), ref = storage.reference(withPath: "couples/\(coupleId)/notes/\(id).png")
        let task = Task.detached(priority: .userInitiated) { () throws -> UIImage in
            if let data = try? Data(contentsOf: url), let image = UIImage(data: data) { return image.preparingForDisplay() ?? image }
            let data = try await ref.data(maxSize: 4 * 1024 * 1024)
            guard let image = UIImage(data: data) else { throw LoveError.unknown }
            try? data.write(to: url, options: [.atomic, .completeFileProtection])
            return image.preparingForDisplay() ?? image
        }
        running[id] = task
        defer { running[id] = nil }
        let image = try await task.value
        memory.setObject(image, forKey: id as NSString)
        return image
    }

    static func eraseAll(root: URL = .applicationSupportDirectory) {
        try? FileManager.default.removeItem(at: root.appending(path: "Notes"))
    }
}
