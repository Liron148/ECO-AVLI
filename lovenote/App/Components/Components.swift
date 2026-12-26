import SwiftUI

/// A square of paper with a soft shadow. Everything a note is shown on.
struct PaperCard<Content: View>: View {
    var paper: PaperColor
    var radius: CGFloat = 26
    @ViewBuilder var content: Content

    var body: some View {
        Color.clear.aspectRatio(1, contentMode: .fit)
            .overlay { PaperFill(paper: paper) }
            .overlay { content }
            .clipShape(.rect(cornerRadius: radius, style: .continuous))
            .shadow(color: Color(UIColor(hex: 0x3B2230)).opacity(0.16), radius: radius * 0.6, y: radius * 0.35)
    }
}

struct NoteCard: View {
    @Environment(CoupleSpace.self) private var space
    var note: Note
    var radius: CGFloat = 26

    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        PaperCard(paper: note.paper, radius: radius) {
            if note.sealed {
                SealedFace(openAt: note.openAt, isMine: space.isMine(note), compact: radius < 22)
            } else if let image {
                Image(uiImage: image).resizable().scaledToFit().padding(radius * 0.3).transition(.opacity)
            } else if failed {
                VStack(spacing: 6) {
                    Image(systemName: "wifi.slash")
                    if radius >= 22 { Text("הציור ייטען כשיהיה חיבור").font(.footnote) }
                }
                .foregroundStyle(Theme.inkSoft)
            } else {
                ProgressView().tint(Theme.ink)
            }
        }
        .environment(\.colorScheme, .light) // paper stays paper in dark mode
        .task(id: "\(note.id)-\(note.sealed)") {
            guard !note.sealed else { return }
            failed = false
            while !Task.isCancelled && image == nil {
                do {
                    let loaded = try await space.image(for: note)
                    withAnimation(.easeOut(duration: 0.25)) { image = loaded }
                } catch {
                    failed = true
                    try? await Task.sleep(for: .seconds(6))
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(note.sealed ? "פתק הפתעה סגור" : space.isMine(note) ? "פתק ממני" : "פתק מאת \(space.partnerName)")
    }
}

struct SealedFace: View {
    var openAt: Date?
    var isMine: Bool
    var compact = false

    var body: some View {
        VStack(spacing: compact ? 4 : 10) {
            Image(systemName: "envelope.fill").font(.system(size: compact ? 30 : 68)).foregroundStyle(Theme.heart)
            Text(isMine ? "ההפתעה שלך" : "הפתעה").font(Theme.hand(compact ? 20 : 38))
            if let openAt {
                Text(openAt > .now ? "נפתחת \(NoteDate.short(openAt))" : "נפתחת עוד רגע")
                    .font(compact ? .caption : .subheadline).foregroundStyle(Theme.inkSoft)
            }
        }
        .foregroundStyle(Theme.ink)
        .multilineTextAlignment(.center)
        .padding(8)
    }
}

struct Avatar: View {
    var profile: Profile?
    var size: CGFloat = 40

    var body: some View {
        Group {
            if let data = profile?.avatar, let image = UIImage(data: data) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                ZStack {
                    Theme.lavender
                    Text(profile?.name.prefix(1) ?? "♥").font(.system(size: size * 0.44, weight: .semibold)).foregroundStyle(Theme.ink)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(.circle)
        .accessibilityHidden(true)
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.title3.bold())
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(Theme.heart, in: .rect(cornerRadius: 20, style: .continuous))
            .opacity(isEnabled ? 1 : 0.45)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(duration: 0.3), value: configuration.isPressed)
    }
}

struct QuietButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(Theme.text)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(Theme.quietFill, in: .rect(cornerRadius: 18, style: .continuous))
            .opacity(isEnabled ? 1 : 0.45)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(duration: 0.3), value: configuration.isPressed)
    }
}

/// The four quick reactions.
struct ReactionBar: View {
    var selected: Reaction?
    var onPick: (Reaction?) -> Void

    var body: some View {
        HStack(spacing: 6) {
            ForEach(Reaction.allCases) { reaction in
                let isOn = selected == reaction
                Button { onPick(isOn ? nil : reaction) } label: {
                    Text(reaction.rawValue).font(.title2)
                        .frame(width: 52, height: 48)
                        .background(isOn ? Theme.pink : .clear, in: .capsule)
                        .scaleEffect(isOn ? 1.12 : 1)
                        .animation(.spring(duration: 0.35, bounce: 0.45), value: isOn)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(reaction.title)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .padding(5)
        .background(Theme.surface, in: .capsule)
        .sensoryFeedback(.impact(weight: .light), trigger: selected)
    }
}

/// A few hearts drifting up. Played once when a note is sent.
struct HeartsRising: View {
    @State private var start = Date.now
    @State private var hearts = HeartsFrame.make()

    var body: some View {
        TimelineView(.animation) { HeartsFrame(hearts: hearts, time: $0.date.timeIntervalSince(start)) }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// One moment of the animation.
struct HeartsFrame: View {
    typealias Heart = (x: Double, delay: Double, size: Double, sway: Double, tint: Bool)
    var hearts: [Heart]
    var time: Double

    static func make() -> [Heart] { (0..<14).map { _ in
        (x: Double.random(in: 0.12...0.88), delay: Double.random(in: 0...0.45), size: Double.random(in: 14...34),
         sway: Double.random(in: -26...26), tint: Bool.random())
    } }

    var body: some View {
            Canvas { context, size in
                for heart in hearts {
                    let t = (time - heart.delay) / 1.25
                    guard t > 0, t < 1 else { continue }
                    let eased = 1 - pow(1 - t, 3)
                    let rect = CGRect(x: heart.x * size.width + sin(t * 4) * heart.sway - heart.size / 2,
                                      y: size.height * (0.86 - 0.72 * eased), width: heart.size, height: heart.size)
                    context.opacity = min(1, t * 6) * (1 - pow(t, 3))
                    context.draw(Text(Image(systemName: "heart.fill")).font(.system(size: heart.size))
                        .foregroundStyle(heart.tint ? Theme.heart : Color(UIColor(hex: 0xFF9DB0))), in: rect)
                }
            }
    }
}

/// Runs an async action, shows progress on its button and an alert if it fails.
struct AsyncButton<Label: View>: View {
    var role: ButtonRole?
    var action: () async throws -> Void
    @ViewBuilder var label: Label

    @State private var running = false
    @State private var message: String?

    var body: some View {
        Button(role: role) {
            running = true
            Task {
                defer { running = false }
                do { try await action() } catch is CancellationError {} catch { message = LoveError.message(error) }
            }
        } label: {
            ZStack {
                label.opacity(running ? 0 : 1)
                if running { ProgressView() }
            }
        }
        .disabled(running)
        .alert("לא הצלחנו", isPresented: .constant(message != nil)) {
            Button("הבנתי") { message = nil }
        } message: { Text(message ?? "") }
    }
}
