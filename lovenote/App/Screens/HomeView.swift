import SwiftUI
import UserNotifications

struct HomeView: View {
    enum Route: Hashable { case gallery, settings, guide, widget, note(String) }

    @Environment(AppModel.self) private var model
    @Environment(CoupleSpace.self) private var space
    @State private var path: [Route] = []
    @State private var drawing: DrawingRequest?
    @State private var asksForNotifications = false
    @AppStorage("sawWidgetTip") private var sawWidgetTip = false

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(spacing: 22) {
                    header
                    latest
                    if asksForNotifications { notificationPrompt } else if !sawWidgetTip { widgetPrompt }
                }
                .padding(.horizontal, 24).padding(.bottom, 24)
            }
            .scrollBounceBehavior(.basedOnSize)
            .safeAreaInset(edge: .bottom) { actions }
            .background(Theme.background)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { path.append(.gallery) } label: { Image(systemName: "square.grid.2x2") }.accessibilityLabel("גלריית זיכרונות")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { path.append(.settings) } label: { Image(systemName: "gearshape") }.accessibilityLabel("הגדרות")
                }
            }
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .gallery: GalleryView()
                case .settings: SettingsView()
                case .guide: WidgetGuideView()
                case .widget: WidgetStyleView()
                case .note(let id): NoteDetailView(noteId: id) { drawing = $0 }
                }
            }
        }
        .fullScreenCover(item: $drawing) { DrawingScreen(request: $0).environment(space) }
        .onAppear(perform: follow)
        .onChange(of: model.link) { follow() }
        .task { await checkNotifications() }
        .sensoryFeedback(.success, trigger: space.latestReceived?.id) { old, new in old != nil && old != new }
    }

    private var header: some View {
        HStack(spacing: 12) {
            HStack(spacing: -12) {
                Avatar(profile: model.profile, size: 46).overlay(Circle().strokeBorder(Theme.background, lineWidth: 3))
                Avatar(profile: space.partner, size: 46).overlay(Circle().strokeBorder(Theme.background, lineWidth: 3))
            }
            VStack(alignment: .leading, spacing: 1) {
                Text("\u{200F}\(model.profile?.name ?? "") \(space.partnerName.prefixed("ו"))").font(.headline).lineLimit(1)
                if let days = space.daysTogether, days >= 0 {
                    Text(days == 0 ? "היום הראשון שלנו" : "\(days.formatted()) ימים מאז שהכרנו")
                        .font(.subheadline).foregroundStyle(Theme.textSoft).contentTransition(.numericText())
                } else {
                    Button("מתי הכרנו?") { path.append(.settings) }.font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accentText)
                }
            }
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder private var latest: some View {
        if let note = space.latestReceived {
            VStack(spacing: 16) {
                Button { path.append(.note(note.id)) } label: { NoteCard(note: note, radius: 30) }
                    .buttonStyle(.plain).rotationEffect(.degrees(-1.2)).padding(.top, 8)
                    .id(note.id)
                    .transition(.scale(scale: 0.86).combined(with: .opacity))
                Text("\u{200F}\(space.partnerName), \(NoteDate.short(note.createdAt))").font(.subheadline).foregroundStyle(Theme.textSoft)
                if !note.sealed { ReactionBar(selected: note.reactions[space.uid]) { space.react($0, to: note) } }
            }
            .animation(.spring(duration: 0.55, bounce: 0.3), value: note.id)
        } else if space.hasLoaded {
            PaperCard(paper: .yellow, radius: 30) {
                VStack(spacing: 14) {
                    SketchHeart().stroke(Theme.heart, style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round))
                        .frame(width: 84, height: 78).environment(\.layoutDirection, .leftToRight)
                    Text("הפתק הראשון עוד בדרך").font(Theme.hand(32)).multilineTextAlignment(.center)
                    Text("אפשר גם להתחיל אותו בעצמך").font(.subheadline).foregroundStyle(Theme.inkSoft)
                }
                .foregroundStyle(Theme.ink).padding(20)
            }
            .rotationEffect(.degrees(-1.2)).padding(.top, 8)
        } else {
            ProgressView().frame(minHeight: 300)
        }
    }

    private var actions: some View {
        VStack(spacing: 10) {
            if let count = space.outbox.items.count as Int?, count > 0 {
                Label(count == 1 ? "פתק אחד ממתין לשליחה" : "\(count) פתקים ממתינים לשליחה", systemImage: "arrow.up.circle")
                    .font(.footnote).foregroundStyle(Theme.textSoft)
            }
            HStack(spacing: 10) {
                Button { drawing = .fresh } label: { Label("פתק חדש", systemImage: "scribble.variable") }
                    .buttonStyle(PrimaryButtonStyle()).accessibilityIdentifier("new-note")
                Button { drawing = .live } label: { Label("ביחד", systemImage: "person.2") }
                    .buttonStyle(QuietButtonStyle()).frame(width: 118)
                    .accessibilityLabel("לצייר ביחד").accessibilityIdentifier("draw-together")
            }
        }
        .padding(.horizontal, 24).padding(.top, 12).padding(.bottom, 8)
        .background(Theme.background)
    }

    private var notificationPrompt: some View {
        prompt("לדעת כשמגיע פתק", "ההתראה גם מרעננת את הווידג'ט מיד.", button: "הפעלה") {
            Task {
                _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
                await checkNotifications()
            }
        }
    }

    private var widgetPrompt: some View {
        prompt("עוד לא על מסך הבית?", "ככה מוסיפים את הפתק למסך הבית.", button: "איך עושים") {
            sawWidgetTip = true
            path.append(.guide)
        }
    }

    private func prompt(_ title: String, _ text: String, button: String, action: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(text).font(.footnote).foregroundStyle(Theme.textSoft)
            }
            Spacer(minLength: 0)
            Button(button, action: action).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accentText).frame(minHeight: 44)
        }
        .padding(.horizontal, 18).padding(.vertical, 10)
        .background(Theme.surface, in: .rect(cornerRadius: 20, style: .continuous))
    }

    private func checkNotifications() async {
        let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        withAnimation { asksForNotifications = status == .notDetermined }
    }

    /// Widget tap, notification tap or link.
    private func follow() {
        guard let link = model.link else { return }
        model.link = nil
        switch link {
        case .draw: if drawing == nil { drawing = .fresh }
        case .live: drawing = .live
        case .note(let id):
            drawing = nil
            path = [.note(id)]
        case .join: break // already paired
        }
    }
}
