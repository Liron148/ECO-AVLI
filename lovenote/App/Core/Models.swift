import FirebaseDatabase
import Foundation

struct Profile: Equatable, Sendable {
    var name: String
    var avatar: Data?

    init(name: String, avatar: Data? = nil) {
        self.name = name
        self.avatar = avatar
    }

    init?(_ snapshot: DataSnapshot) {
        guard let name = snapshot.childSnapshot(forPath: "name").value as? String else { return nil }
        self.name = name
        avatar = (snapshot.childSnapshot(forPath: "avatar").value as? String).flatMap { Data(base64Encoded: $0) }
    }
}

struct Note: Identifiable, Equatable, Hashable, Sendable {
    var id: String
    var authorId: String
    var createdAt: Date
    var paper: PaperColor
    var sealed: Bool
    var openAt: Date?
    var reactions: [String: Reaction]
    var favorites: Set<String>

    init?(_ snapshot: DataSnapshot) {
        guard let value = snapshot.value as? [String: Any], let author = value["authorId"] as? String,
              let created = value["createdAt"] as? Double else { return nil }
        id = snapshot.key
        authorId = author
        createdAt = Date(timeIntervalSince1970: created / 1000)
        paper = (value["paper"] as? String).flatMap(PaperColor.init) ?? .yellow
        sealed = value["sealed"] as? Bool ?? false
        openAt = (value["openAt"] as? Double).map { Date(timeIntervalSince1970: $0 / 1000) }
        reactions = (value["reactions"] as? [String: String] ?? [:]).compactMapValues(Reaction.init)
        favorites = Set((value["favorites"] as? [String: Bool] ?? [:]).keys)
    }
}

enum Delivery: Equatable, Codable, Sendable {
    case now
    /// The partner sees nothing until the chosen time.
    case scheduled(Date)
    /// The partner sees a sealed envelope right away; it opens at the chosen time.
    case surprise(Date)

    var date: Date? {
        switch self {
        case .now: nil
        case .scheduled(let date), .surprise(let date): date
        }
    }
}

/// A scheduled or surprise note of mine that is still waiting on the server.
struct WaitingNote: Identifiable, Equatable, Sendable {
    var id: String
    var delivery: Delivery
    var paper: PaperColor

    init?(_ snapshot: DataSnapshot) {
        guard let value = snapshot.value as? [String: Any], let due = value["dueAt"] as? Double else { return nil }
        let date = Date(timeIntervalSince1970: due / 1000)
        id = snapshot.key
        delivery = value["mode"] as? String == "surprise" ? .surprise(date) : .scheduled(date)
        paper = (value["paper"] as? String).flatMap(PaperColor.init) ?? .yellow
    }
}
