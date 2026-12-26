import Foundation

/// Values shared by the app, the widget and the notification extension.
enum AppEnvironment {
    /// Comes from `LN_APP_GROUP` in Config/LoveNote.xcconfig, through each target's Info.plist.
    static let appGroup = Bundle.main.object(forInfoDictionaryKey: "LNAppGroup") as? String ?? ""

    static let widgetKind = "LoveNoteWidget"

    /// Folder both the app and its extensions can read.
    static let container: URL = {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    }()

    static let defaults = UserDefaults(suiteName: appGroup) ?? .standard
}

enum DeepLink: Equatable {
    case draw
    case live
    case note(String)
    case join(code: String?)

    static let drawURL = URL(string: "lovenote://draw")!

    init?(url: URL) {
        let parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let query = { (name: String) in parts?.queryItems?.first { $0.name == name }?.value }
        let action = url.scheme == "lovenote" ? url.host() : url.pathComponents.dropFirst().first
        switch action {
        case "draw": self = .draw
        case "live": self = .live
        case "note": self = query("id").map(DeepLink.note) ?? .draw
        case "join": self = .join(code: query("code").flatMap(InviteCode.normalize))
        default: return nil
        }
    }
}

enum InviteCode {
    /// Accepts "abcd-efgh", "ABCD EFGH"… and returns 8 characters, or nil.
    static func normalize(_ raw: String) -> String? {
        let clean = raw.uppercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
        return clean.count == 8 ? clean : nil
    }

    static func pretty(_ code: String) -> String {
        code.count == 8 ? "\(code.prefix(4))-\(code.suffix(4))" : code
    }
}
