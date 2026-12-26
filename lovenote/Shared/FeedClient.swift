import Foundation

/// Tiny HTTP client used by the app, the widget, the heart button and the notification extension.
struct FeedClient: Sendable {
    var store = SharedStore.shared

    enum Failure: Error { case notConfigured, server(Int) }

    private struct Response: Decodable {
        var coupled: Bool
        var authorName: String?
        var note: WidgetNote?
        var image: Data? // base64 in JSON
    }

    /// Fetches the newest received note and stores it for the widget. Keeps the old one on failure.
    func refresh() async throws {
        if let pending = store.pendingReaction {
            try? await send(pending)
        }
        let known = store.state.note.flatMap { store.hasImage(for: $0.id) ? $0.id : nil } ?? ""
        let data = try await call("GET", "feed", query: [URLQueryItem(name: "have", value: known)])
        let response = try JSONDecoder().decode(Response.self, from: data)
        var note = response.note
        if let pending = store.pendingReaction, pending.noteId == note?.id { note?.myReaction = pending.emoji }
        try store.save(WidgetState(coupled: response.coupled, authorName: response.authorName, note: note),
                       image: response.image)
    }

    /// Shows the reaction immediately, then sends it. When offline it waits for the next refresh.
    func react(_ emoji: String, to noteId: String) async throws {
        store.setMyReaction(emoji, noteId: noteId)
        let pending = SharedStore.PendingReaction(noteId: noteId, emoji: emoji)
        store.pendingReaction = pending
        try await send(pending)
    }

    func register(widgetToken: String?) async throws {
        _ = try await call("POST", "widget-token", body: ["token": widgetToken])
    }

    private func send(_ reaction: SharedStore.PendingReaction) async throws {
        do {
            _ = try await call("POST", "react", body: ["noteId": reaction.noteId, "emoji": reaction.emoji])
            store.pendingReaction = nil
        } catch Failure.server(400) {
            store.pendingReaction = nil // the note no longer exists
        }
    }

    private func call(_ method: String, _ path: String, query: [URLQueryItem] = [],
                      body: [String: String?]? = nil) async throws -> Data {
        guard let base = store.apiBaseURL, let credential = DeviceCredential.load() else { throw Failure.notConfigured }
        var request = URLRequest(url: base.appending(path: path).appending(queryItems: query),
                                 cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.httpMethod = method
        request.setValue("Device \(credential.secret)", forHTTPHeaderField: "Authorization")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(body)
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw Failure.server(status) }
        return data
    }
}
