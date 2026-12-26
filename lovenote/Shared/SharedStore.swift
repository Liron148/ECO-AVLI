import Foundation
import UIKit

/// What the widget draws, kept in the App Group so it also works with no internet.
struct SharedStore: Sendable {
    static let shared = SharedStore()

    private var folder: URL {
        let url = AppEnvironment.container.appending(path: "Widget", directoryHint: .isDirectory)
        if !FileManager.default.fileExists(atPath: url.path) {
            // Readable after the first unlock, because the Home Screen redraws while the phone is locked.
            try? FileManager.default.createDirectory(
                at: url, withIntermediateDirectories: true,
                attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        }
        return url
    }

    private var stateURL: URL { folder.appending(path: "state.json") }
    private func imageURL(_ id: String) -> URL { folder.appending(path: "\(id).png") }

    // MARK: State

    var state: WidgetState {
        guard let data = try? Data(contentsOf: stateURL) else { return WidgetState() }
        return (try? JSONDecoder().decode(WidgetState.self, from: data)) ?? WidgetState()
    }

    func hasImage(for id: String) -> Bool { FileManager.default.fileExists(atPath: imageURL(id).path) }

    func image(for id: String) -> UIImage? { UIImage(contentsOfFile: imageURL(id).path) }

    /// Image first, state second: the widget can never see a note without its drawing.
    func save(_ state: WidgetState, image: Data?) throws {
        if let image, let id = state.note?.id { try write(image, to: imageURL(id)) }
        try write(JSONEncoder().encode(state), to: stateURL)
        let keep = state.note.map { "\($0.id).png" }
        for file in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        where file.pathExtension == "png" && file.lastPathComponent != keep {
            try? FileManager.default.removeItem(at: file)
        }
    }

    func setMyReaction(_ emoji: String?, noteId: String) {
        var current = state
        guard current.note?.id == noteId else { return }
        current.note?.myReaction = emoji
        try? save(current, image: nil)
    }

    func clear() {
        try? save(WidgetState(), image: nil)
        AppEnvironment.defaults.removeObject(forKey: Key.pendingReaction)
    }

    private func write(_ data: Data, to url: URL) throws {
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    // MARK: Small values

    private enum Key {
        static let api = "apiBaseURL"
        static let preferences = "widgetPreferences"
        static let pendingReaction = "pendingReaction"
        static let widgetToken = "widgetPushToken"
    }

    /// Written by the app on launch from the Firebase configuration.
    var apiBaseURL: URL? {
        get { AppEnvironment.defaults.string(forKey: Key.api).flatMap(URL.init(string:)) }
        nonmutating set { AppEnvironment.defaults.set(newValue?.absoluteString, forKey: Key.api) }
    }

    var preferences: WidgetPreferences {
        get { decode(WidgetPreferences.self, Key.preferences) ?? WidgetPreferences() }
        nonmutating set { AppEnvironment.defaults.set(try? JSONEncoder().encode(newValue), forKey: Key.preferences) }
    }

    struct PendingReaction: Codable, Equatable { var noteId: String; var emoji: String }

    /// A reaction tapped while offline. It is sent with the next refresh.
    var pendingReaction: PendingReaction? {
        get { decode(PendingReaction.self, Key.pendingReaction) }
        nonmutating set {
            AppEnvironment.defaults.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: Key.pendingReaction)
        }
    }

    /// WidgetKit push token (iOS 26+), kept so it can be re-sent after signing in.
    var widgetToken: String? {
        get { AppEnvironment.defaults.string(forKey: Key.widgetToken) }
        nonmutating set { AppEnvironment.defaults.set(newValue, forKey: Key.widgetToken) }
    }

    private func decode<T: Decodable>(_ type: T.Type, _ key: String) -> T? {
        AppEnvironment.defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(type, from: $0) }
    }
}
