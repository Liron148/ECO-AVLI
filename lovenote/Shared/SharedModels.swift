import Foundation

enum PaperColor: String, Codable, CaseIterable, Identifiable, Sendable {
    case yellow, pink, cream, lavender
    var id: String { rawValue }

    var title: String {
        switch self {
        case .yellow: "צהוב פתקים"
        case .pink: "ורוד"
        case .cream: "שמנת"
        case .lavender: "לבנדר"
        }
    }
}

enum Reaction: String, Codable, CaseIterable, Identifiable, Sendable {
    case heart = "❤️", touched = "🥹", kiss = "😘", laugh = "😂"
    var id: String { rawValue }

    var title: String {
        switch self {
        case .heart: "לב"
        case .touched: "מתרגשים"
        case .kiss: "נשיקה"
        case .laugh: "צוחקים"
        }
    }
}

extension String {
    /// "לנועה", but "ל-Noa": a Hebrew prefix letter needs a hyphen before a Latin name, and the
    /// name is isolated so the sentence keeps its right-to-left order.
    func prefixed(_ letter: String) -> String {
        let isHebrew = unicodeScalars.first.map { (0x05D0...0x05EA).contains($0.value) } ?? true
        return isHebrew ? letter + self : "\(letter)-\u{2068}\(self)\u{2069}"
    }
}

/// The newest note received from the partner, as the widget sees it.
struct WidgetNote: Codable, Equatable, Sendable {
    var id: String
    var createdAt: Double
    var paper: String
    var sealed: Bool
    var openAt: Double?
    var myReaction: String?

    var date: Date { Date(timeIntervalSince1970: createdAt / 1000) }
    var openDate: Date? { openAt.map { Date(timeIntervalSince1970: $0 / 1000) } }
    var paperColor: PaperColor { PaperColor(rawValue: paper) ?? .yellow }
}

struct WidgetState: Codable, Equatable, Sendable {
    var coupled = false
    var authorName: String?
    var note: WidgetNote?
}

struct WidgetPreferences: Codable, Equatable, Sendable {
    enum Decoration: String, Codable, CaseIterable, Identifiable, Sendable {
        case tape, pin, none
        var id: String { rawValue }
        var title: String {
            switch self {
            case .tape: "סרט הדבקה"
            case .pin: "נעץ"
            case .none: "נקי"
            }
        }
    }

    /// nil means "the colour my partner chose".
    var paper: PaperColor?
    var decoration: Decoration = .tape
    var showsName = true
    var showsTime = true
}
