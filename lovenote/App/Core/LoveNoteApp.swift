import BackgroundTasks
import SwiftUI
import UserNotifications

@main
struct LoveNoteApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(delegate.model)
                .environment(\.layoutDirection, .rightToLeft)
                .environment(\.locale, Locale(identifier: "he_IL"))
                .tint(Theme.accentText)
                .onOpenURL { delegate.model.link = DeepLink(url: $0) }
                .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { activity in
                    delegate.model.link = activity.webpageURL.flatMap(DeepLink.init(url:))
                }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { delegate.model.becameActive() }
            if phase == .background { AppDelegate.scheduleRefresh() }
        }
        .backgroundTask(.appRefresh(AppDelegate.refreshTask)) {
            // An extra chance to send waiting notes and refresh the widget, whenever iOS grants it.
            await delegate.backgroundRefresh()
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    static let refreshTask = "lovenote.refresh"

    @MainActor lazy var model = AppModel(backend: Backend.live())

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        let actions = Reaction.allCases.map {
            UNNotificationAction(identifier: $0.rawValue, title: "\($0.rawValue) \($0.title)", options: [])
        }
        center.setNotificationCategories([UNNotificationCategory(identifier: "LOVE_NOTE", actions: actions, intentIdentifiers: [])])
        application.registerForRemoteNotifications()
        _ = model
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken token: Data) {
        model.receivedPushToken(token)
    }

    /// The same push that shows the banner also wakes the app when iOS allows it.
    func application(_ application: UIApplication, didReceiveRemoteNotification info: [AnyHashable: Any]) async -> UIBackgroundFetchResult {
        await model.refreshWidget()
        return .newData
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        let type = info["type"] as? String
        let noteId = info["noteId"] as? String
        let action = response.actionIdentifier
        if let noteId, Reaction(rawValue: action) != nil {
            try? await FeedClient().react(action, to: noteId)
            await model.refreshWidget()
        } else if action == UNNotificationDefaultActionIdentifier {
            await MainActor.run {
                switch type {
                case "note", "reaction": model.link = noteId.map(DeepLink.note)
                case "live": model.link = .live
                default: break
                }
            }
        }
    }

    static func scheduleRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: refreshTask)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 20 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    @MainActor func backgroundRefresh() async {
        Self.scheduleRefresh()
        model.space?.outbox.sendNow()
        await model.space?.outbox.waitUntilIdle()
        await model.refreshWidget()
    }
}
