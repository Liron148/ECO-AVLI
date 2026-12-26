import AppIntents
import SwiftUI
import WidgetKit

struct NoteEntry: TimelineEntry {
    var date: Date
    var state: WidgetState
    var preferences: WidgetPreferences
    var image: UIImage?

    static func current(at date: Date = .now) -> NoteEntry {
        let store = SharedStore.shared
        let state = store.state
        return NoteEntry(date: date, state: state, preferences: store.preferences,
                         image: state.note.flatMap { $0.sealed ? nil : store.image(for: $0.id) })
    }
}

struct NoteProvider: TimelineProvider {
    func placeholder(in context: Context) -> NoteEntry {
        NoteEntry(date: .now, state: WidgetState(coupled: true), preferences: WidgetPreferences())
    }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (NoteEntry) -> Void) {
        completion(.current())
    }

    /// Runs after a WidgetKit push, after the notification extension asks for it, after the app
    /// asks for it, and at the latest when the policy below expires.
    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<NoteEntry>) -> Void) {
        Task {
            try? await FeedClient().refresh() // offline: the last saved note stays
            let entry = NoteEntry.current()
            var next = Date.now.addingTimeInterval(20 * 60)
            if entry.state.note?.sealed == true, let open = entry.state.note?.openDate {
                // The server opens surprises on the minute; check shortly after.
                next = min(next, max(open, .now).addingTimeInterval(75))
            }
            completion(Timeline(entries: [entry], policy: .after(next)))
        }
    }
}

struct SendHeartIntent: AppIntent {
    static let title: LocalizedStringResource = "שליחת לב"
    static let description = IntentDescription("שולח ❤️ על הפתק האחרון שקיבלת")
    static let isDiscoverable = false

    @Parameter(title: "Note") var noteId: String

    init() {}
    init(noteId: String) { self.noteId = noteId }

    func perform() async throws -> some IntentResult {
        try? await FeedClient().react(Reaction.heart.rawValue, to: noteId) // kept and retried if offline
        return .result()
    }
}

struct LoveNoteWidgetView: View {
    @Environment(\.widgetFamily) private var family
    var entry: NoteEntry

    var body: some View {
        NoteFace(size: family == .systemSmall ? .small : family == .systemMedium ? .medium : .large,
                 state: entry.state, preferences: entry.preferences, image: entry.image, date: entry.date,
                 heart: heart)
            .padding(NoteFace.margin)
            .containerBackground(for: .widget) { PaperFill(paper: NoteFace.paper(entry.state, entry.preferences)) }
            .widgetURL(DeepLink.drawURL)
    }

    private var heart: AnyView? {
        guard let note = entry.state.note, !note.sealed else { return nil }
        let sent = note.myReaction != nil
        return AnyView(
            Button(intent: SendHeartIntent(noteId: note.id)) {
                Group {
                    if let mine = note.myReaction, mine != Reaction.heart.rawValue {
                        Text(mine).font(.body)
                    } else {
                        Image(systemName: sent ? "heart.fill" : "heart").font(.body.weight(.semibold))
                            .foregroundStyle(Theme.heart).contentTransition(.symbolEffect(.replace))
                    }
                }
                .frame(width: 34, height: 34)
                .background(.white.opacity(0.7), in: .circle)
                .contentShape(.rect.inset(by: -6))
            }
            .buttonStyle(.plain)
            .invalidatableContent()
            .accessibilityLabel(sent ? "הלב נשלח" : "שליחת לב"))
    }
}

/// WidgetKit push (iOS 26 and later): the server can reload the widget directly.
@available(iOS 26.0, *)
struct NotePushHandler: WidgetPushHandler {
    init() {}

    func pushTokenDidChange(_ pushInfo: WidgetPushInfo, widgets: [WidgetInfo]) {
        let token = pushInfo.token.map { String(format: "%02x", $0) }.joined()
        SharedStore.shared.widgetToken = token
        Task { try? await FeedClient().register(widgetToken: token) } // the app re-sends it as well
    }
}

struct LoveNoteWidget: Widget {
    var body: some WidgetConfiguration { configuration() }

    private func configuration() -> some WidgetConfiguration {
        let base = StaticConfiguration(kind: AppEnvironment.widgetKind, provider: NoteProvider()) {
            LoveNoteWidgetView(entry: $0)
        }
        .configurationDisplayName("פתק אהבה")
        .description("הציור האחרון שקיבלת, ישר על מסך הבית.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
        .contentMarginsDisabled() // NoteFace.margin gives the drawing a little more room

        if #available(iOS 26.0, *) {
            return base.pushHandler(NotePushHandler.self)
        } else {
            return base
        }
    }
}

@main
struct LoveNoteWidgets: WidgetBundle {
    var body: some Widget { LoveNoteWidget() }
}
