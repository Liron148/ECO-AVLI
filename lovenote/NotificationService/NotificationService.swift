import UserNotifications
import WidgetKit

/// iOS runs this for every new-note notification, even when the app is closed. It downloads the
/// drawing into the App Group and asks WidgetKit to redraw. Main refresh path below iOS 26.
final class NotificationService: UNNotificationServiceExtension {
    private var work: Task<Void, Never>?
    private var finish: (() -> Void)?

    override func didReceive(_ request: UNNotificationRequest,
                             withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void) {
        let content = request.content
        finish = { contentHandler(content) }
        work = Task { @MainActor [weak self] in
            try? await FeedClient().refresh()
            WidgetCenter.shared.reloadAllTimelines()
            self?.complete()
        }
    }

    override func serviceExtensionTimeWillExpire() {
        work?.cancel()
        complete()
    }

    private func complete() {
        finish?()
        finish = nil
    }
}
