import FirebaseDatabase
import FirebaseStorage
import Foundation
import Network
import UIKit

/// Every note goes through this queue on disk. It is removed only after the server accepted it, so
/// a note survives a dead battery, a tunnel or closing the app, and is sent when the network is back.
@MainActor @Observable
final class Outbox {
    struct Item: Codable, Identifiable, Equatable {
        var id: String
        var coupleId: String
        var paper: PaperColor
        var delivery: Delivery
        var queuedAt: Date
        var uploaded = false
    }

    private(set) var items: [Item] = []
    /// Raised for each accepted note.
    @ObservationIgnored var onSent: ((Item) -> Void)?

    @ObservationIgnored private let backend: Backend
    @ObservationIgnored private let uid: String
    @ObservationIgnored private let coupleId: String
    @ObservationIgnored private let folder: URL
    @ObservationIgnored private let monitor = NWPathMonitor()
    @ObservationIgnored private var worker: Task<Void, Never>?
    @ObservationIgnored private var retry: Task<Void, Never>?
    @ObservationIgnored private var failures = 0

    init(backend: Backend, coupleId: String, uid: String, root: URL = .applicationSupportDirectory) {
        self.backend = backend
        self.coupleId = coupleId
        self.uid = uid
        folder = root.appending(path: "Outbox/\(uid)", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        load()
        monitor.pathUpdateHandler = { [weak self] path in
            guard path.status == .satisfied else { return }
            Task { @MainActor in self?.sendNow() }
        }
        monitor.start(queue: DispatchQueue(label: "lovenote.network"))
    }

    deinit { monitor.cancel() }

    func stop() {
        worker?.cancel()
        retry?.cancel()
        monitor.cancel()
    }

    // MARK: Queue

    @discardableResult
    func enqueue(png: Data, paper: PaperColor, delivery: Delivery) throws -> Item {
        let id = backend.ref("notes/\(coupleId)").childByAutoId().key ?? UUID().uuidString
        let item = Item(id: id, coupleId: coupleId, paper: paper, delivery: delivery, queuedAt: .now)
        try png.write(to: file(id, "png"), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        try save(item)
        items.append(item)
        sendNow()
        return item
    }

    func sendNow() {
        guard worker == nil, !items.isEmpty else { return }
        retry?.cancel()
        worker = Task { [weak self] in
            await self?.drain()
            self?.worker = nil
        }
    }

    /// Used by the background refresh task.
    func waitUntilIdle() async { await worker?.value }

    private func drain() async {
        // Finish the send even if the person goes back to the Home Screen right away.
        let background = UIApplication.shared.beginBackgroundTask(withName: "send-note")
        defer { UIApplication.shared.endBackgroundTask(background) }
        while let item = items.first, !Task.isCancelled {
            do {
                try await send(item)
                failures = 0
                remove(item)
                onSent?(item)
            } catch {
                failures += 1
                scheduleRetry()
                return
            }
        }
    }

    private func scheduleRetry() {
        let delay = min(300, 4 * pow(2, Double(min(failures, 7))))
        retry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            self?.sendNow()
        }
    }

    // MARK: Sending

    private func send(_ item: Item) async throws {
        guard item.coupleId == coupleId, let png = try? Data(contentsOf: file(item.id, "png")) else { return } // stale
        let isNow = item.delivery == .now
        if !item.uploaded {
            let path = isNow ? "couples/\(coupleId)/notes/\(item.id).png" : "couples/\(coupleId)/pending/\(uid)/\(item.id).png"
            try await upload(png, to: backend.storage.reference(withPath: path))
            var done = item
            done.uploaded = true
            try save(done)
            items[0] = done
        }
        let ref: DatabaseReference
        var value: [String: Any] = ["paper": item.paper.rawValue, "createdAt": ServerValue.timestamp()]
        switch item.delivery {
        case .now:
            ref = backend.ref("notes/\(coupleId)/\(item.id)")
            value["authorId"] = uid
        case .scheduled(let date), .surprise(let date):
            ref = backend.ref("pending/\(coupleId)/\(uid)/\(item.id)")
            value["dueAt"] = (date.timeIntervalSince1970 * 1000).rounded()
            if case .surprise = item.delivery { value["mode"] = "surprise" } else { value["mode"] = "scheduled" }
        }
        do {
            try await write(value, to: ref)
        } catch {
            // Saved earlier, but the app was closed before hearing the answer? Then it is done.
            guard let saved = try? await ref.getData(), saved.exists() else { throw error }
        }
    }

    /// `setValue` never returns while offline, so it is raced against a timeout.
    private func write(_ value: [String: Any], to ref: DatabaseReference) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let once = Once()
            ref.setValue(value) { error, _ in
                once.run { error.map { continuation.resume(throwing: $0) } ?? continuation.resume() }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 20) {
                once.run { continuation.resume(throwing: LoveError.offline) }
            }
        }
    }

    private func upload(_ png: Data, to ref: StorageReference) async throws {
        let metadata = StorageMetadata()
        metadata.contentType = "image/png"
        do {
            _ = try await ref.putDataAsync(png, metadata: metadata)
        } catch let error as NSError where error.domain == StorageErrorDomain && error.code == StorageErrorCode.unauthorized.rawValue {
            // Either already uploaded (files cannot be replaced), or the token predates the pairing.
            if (try? await ref.getMetadata()) != nil { return }
            try await backend.refreshToken()
            _ = try await ref.putDataAsync(png, metadata: metadata)
        }
    }

    // MARK: Disk

    private func file(_ id: String, _ kind: String) -> URL { folder.appending(path: "\(id).\(kind)") }

    private func save(_ item: Item) throws {
        try JSONEncoder().encode(item).write(to: file(item.id, "json"), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    private func remove(_ item: Item) {
        items.removeAll { $0.id == item.id }
        for kind in ["json", "png"] { try? FileManager.default.removeItem(at: file(item.id, kind)) }
    }

    private func load() {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        items = files.filter { $0.pathExtension == "json" }
            .compactMap { try? JSONDecoder().decode(Item.self, from: Data(contentsOf: $0)) }
            .sorted { $0.queuedAt < $1.queuedAt }
    }

    static func erase(uid: String, root: URL = .applicationSupportDirectory) {
        try? FileManager.default.removeItem(at: root.appending(path: "Outbox/\(uid)"))
    }

    private final class Once: @unchecked Sendable {
        private let lock = NSLock()
        private var done = false
        func run(_ body: () -> Void) {
            lock.lock()
            defer { lock.unlock() }
            if !done { done = true; body() }
        }
    }
}
