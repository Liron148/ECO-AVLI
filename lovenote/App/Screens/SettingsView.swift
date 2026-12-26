import SwiftUI
import UserNotifications

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(CoupleSpace.self) private var space
    @State private var metDate = Date.now
    @State private var hasMetDate = false
    @State private var notifications: UNAuthorizationStatus?
    @State private var confirm: Confirm?
    @State private var running = false
    @State private var message: String?

    private enum Confirm: String, Identifiable {
        case signOut, unpair, delete
        var id: String { rawValue }
        var title: String {
            switch self {
            case .signOut: "להתנתק מהמכשיר הזה?"
            case .unpair: "לסיים את החיבור ביניכם?"
            case .delete: "למחוק את החשבון?"
            }
        }
        var detail: String {
            switch self {
            case .signOut: "הפתקים נשארים שמורים ויחזרו כשמתחברים שוב."
            case .unpair: "כל הפתקים המשותפים יימחקו אצל שניכם, בלי אפשרות לשחזר. כדאי לשמור קודם בתמונות את מה שחשוב."
            case .delete: "החשבון וכל הפתקים המשותפים יימחקו אצל שניכם, בלי אפשרות לשחזר."
            }
        }
        var action: String {
            switch self {
            case .signOut: "התנתקות"
            case .unpair: "סיום ומחיקה"
            case .delete: "מחיקת החשבון"
            }
        }
    }

    var body: some View {
        Form {
            Section {
                NavigationLink { ProfileView(isFirstTime: false) } label: {
                    HStack(spacing: 14) {
                        Avatar(profile: model.profile, size: 52)
                        VStack(alignment: .leading) {
                            Text(model.profile?.name ?? "").font(.headline)
                            Text("מחוברים: \(space.partnerName)").font(.subheadline).foregroundStyle(Theme.textSoft)
                        }
                    }
                }
            }
            Section {
                Toggle("מונה ימים", isOn: $hasMetDate)
                if hasMetDate {
                    DatePicker("הכרנו בתאריך", selection: $metDate, in: ...Date.now, displayedComponents: .date)
                }
            } footer: { Text("התאריך משותף לשניכם.") }
            Section("הווידג'ט") {
                NavigationLink("עיצוב הפתק במסך הבית", value: HomeView.Route.widget)
                NavigationLink("איך מוסיפים למסך הבית", value: HomeView.Route.guide)
            }
            Section {
                LabeledContent("התראות") {
                    switch notifications {
                    case .authorized, .provisional, .ephemeral: Text("פעילות")
                    case .notDetermined: Button("הפעלה", action: askForNotifications).foregroundStyle(Theme.accentText)
                    default: Link("הפעלה בהגדרות", destination: URL(string: UIApplication.openSettingsURLString)!)
                    }
                }
            } footer: { Text("בגרסאות iOS שלפני 26, ההתראה היא גם מה שמעדכן את הווידג'ט מיד.") }
            Section {
                Button("התנתקות") { confirm = .signOut }
                Button("סיום החיבור ומחיקת הפתקים", role: .destructive) { confirm = .unpair }.foregroundStyle(.red)
                Button("מחיקת החשבון", role: .destructive) { confirm = .delete }.foregroundStyle(.red)
            } footer: {
                Text("רק שניכם יכולים לראות את הפתקים. אין פרסומות ואין מעקב.\nגופן כתב היד: Gveret Levin, רישיון OFL.")
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("הגדרות")
        .disabled(running)
        .overlay { if running { ProgressView().controlSize(.large) } }
        .onAppear {
            hasMetDate = space.metDate != nil
            metDate = space.metDate ?? .now
        }
        .onChange(of: hasMetDate) { _, on in
            if on != (space.metDate != nil) { space.setMetDate(on ? metDate : nil) }
        }
        .onChange(of: metDate) { _, date in if hasMetDate, date != space.metDate { space.setMetDate(date) } }
        .task { await loadNotificationStatus() }
        .confirmationDialog(confirm?.title ?? "", isPresented: .init(get: { confirm != nil }, set: { if !$0 { confirm = nil } }),
                            titleVisibility: .visible, presenting: confirm) { item in
            Button(item.action, role: .destructive) { run(item) }
        } message: { Text($0.detail) }
        .alert("לא הצלחנו", isPresented: .constant(message != nil)) { Button("הבנתי") { message = nil } } message: { Text(message ?? "") }
    }

    private func run(_ item: Confirm) {
        running = true
        Task {
            defer { running = false }
            do {
                switch item {
                case .signOut: try await model.signOut()
                case .unpair: try await model.unpair()
                case .delete: try await model.deleteAccount()
                }
            } catch is CancellationError {} catch { message = LoveError.message(error) }
        }
    }

    private func askForNotifications() {
        Task {
            _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
            await loadNotificationStatus()
        }
    }

    private func loadNotificationStatus() async {
        notifications = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }
}
