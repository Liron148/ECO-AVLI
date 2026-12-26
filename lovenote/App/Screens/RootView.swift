import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model
    @State private var showsSplash = true

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            if showsSplash {
                SplashView { withAnimation(.easeOut(duration: 0.35)) { showsSplash = false } }
            } else {
                switch model.phase {
                case .needsSetup: SetupMissingView()
                case .loading: LoadingView()
                case .signedOut: SignInView()
                case .needsProfile: ProfileView(isFirstTime: true)
                case .needsPartner: PairingView()
                case .ready:
                    if let space = model.space { HomeView().environment(space) }
                }
            }
        }
        .animation(.spring(duration: 0.45), value: model.phase)
        .foregroundStyle(Theme.text)
    }
}

/// The logo draws itself, one pen stroke.
struct SplashView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var progress: CGFloat = 0
    var onDone: () -> Void

    var body: some View {
        VStack(spacing: 26) {
            SketchHeart().trim(from: 0, to: progress)
                .stroke(Theme.heart, style: StrokeStyle(lineWidth: 11, lineCap: .round, lineJoin: .round))
                .frame(width: 132, height: 122)
                .environment(\.layoutDirection, .leftToRight)
            Text("LoveNote").font(Theme.hand(46, relativeTo: .largeTitle)).foregroundStyle(Theme.text)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("LoveNote")
        .task {
            if reduceMotion { progress = 1 } else { withAnimation(.easeInOut(duration: 0.95)) { progress = 1 } }
            try? await Task.sleep(for: .seconds(reduceMotion ? 0.5 : 1.15))
            onDone()
        }
    }
}

struct LoadingView: View {
    @State private var slow = false
    var body: some View {
        VStack(spacing: 14) {
            ProgressView()
            if slow { Text("מתחברים… כדאי לוודא שיש אינטרנט").font(.subheadline).foregroundStyle(Theme.textSoft) }
        }
        .task {
            try? await Task.sleep(for: .seconds(4))
            slow = true
        }
    }
}

/// Shown when the Firebase configuration file is missing from the build.
struct SetupMissingView: View {
    var body: some View {
        ContentUnavailableView("חסר קובץ חיבור", systemImage: "externaldrive.badge.questionmark",
            description: Text("צריך להוסיף את הקובץ GoogleService-Info.plist לתיקייה App ולהריץ שוב. ההוראות נמצאות בקובץ docs/1-SETUP.md."))
    }
}

struct SignInView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @State private var busy = false
    @State private var message: String?

    var body: some View {
        VStack(spacing: 0) {
            Spacer()
            PaperCard(paper: .yellow, radius: 30) {
                SketchHeart().stroke(Theme.heart, style: StrokeStyle(lineWidth: 12, lineCap: .round, lineJoin: .round))
                    .padding(62).environment(\.layoutDirection, .leftToRight)
            }
            .frame(maxWidth: 240).rotationEffect(.degrees(-3))
            Text("פתק קטן, ישר למסך הבית").font(Theme.hand(38, relativeTo: .largeTitle))
                .multilineTextAlignment(.center).padding(.top, 40)
            Text("מציירים כאן, וזה מופיע אצל האהבה שלך. רק שניכם רואים.")
                .font(.body).foregroundStyle(Theme.textSoft).multilineTextAlignment(.center).padding(.top, 8)
            Spacer()
            Button { signIn { try await model.signInWithApple() } } label: {
                Label("התחברות עם Apple", systemImage: "apple.logo").font(.title3.weight(.semibold))
                    .foregroundStyle(scheme == .dark ? .black : .white)
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .background(scheme == .dark ? .white : .black, in: .rect(cornerRadius: 20, style: .continuous))
            }
            .disabled(busy)
            #if DEBUG
            if model.allowsTestSignIn {
                Button("כניסת בדיקה") { signIn { try await model.testSignIn() } }.padding(.top, 14)
                    .accessibilityIdentifier("test-sign-in")
            }
            #endif
        }
        .padding(24)
        .alert("ההתחברות לא הושלמה", isPresented: .constant(message != nil)) {
            Button("הבנתי") { message = nil }
        } message: { Text(message ?? "") }
    }

    private func signIn(_ action: @escaping () async throws -> Void) {
        busy = true
        Task {
            defer { busy = false }
            do { try await action() } catch is CancellationError {} catch { message = LoveError.message(error) }
        }
    }
}
