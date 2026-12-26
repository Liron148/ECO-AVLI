import AVFoundation
import CoreImage.CIFilterBuiltins
import SwiftUI

struct PairingView: View {
    @Environment(AppModel.self) private var model
    @State private var invite: (code: String, expires: Date)?
    @State private var typed = ""
    @State private var scanning = false
    @State private var message: String?
    @State private var joining = false
    @State private var confirmsDelete = false
    @FocusState private var typing: Bool

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 28) {
                    Text("מתחברים לאהבה שלך").font(Theme.hand(36, relativeTo: .largeTitle)).padding(.top, 12)
                    join
                    share
                }
                .padding(24)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.background)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("התנתקות") { run { try await model.signOut() } }
                        Button("מחיקת החשבון", role: .destructive) { confirmsDelete = true }
                    } label: { Image(systemName: "ellipsis.circle") }
                        .accessibilityLabel("אפשרויות")
                }
            }
        }
        .sheet(isPresented: $scanning) {
            ScannerSheet { code in
                scanning = false
                redeem(code)
            }
        }
        .confirmationDialog("למחוק את החשבון?", isPresented: $confirmsDelete, titleVisibility: .visible) {
            Button("מחיקת החשבון", role: .destructive) { run { try await model.deleteAccount() } }
        } message: { Text("אי אפשר לשחזר חשבון שנמחק.") }
        .alert("לא הצלחנו", isPresented: .constant(message != nil)) {
            Button("הבנתי") { message = nil }
        } message: { Text(message ?? "") }
        .onAppear(perform: useLink)
        .onChange(of: model.link) { useLink() }
    }

    private var join: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("קיבלתי קוד").font(.headline)
            HStack(spacing: 10) {
                TextField("ABCD-EFGH", text: $typed)
                    .font(.title3.monospaced()).textInputAutocapitalization(.characters).autocorrectionDisabled()
                    .keyboardType(.asciiCapable).environment(\.layoutDirection, .leftToRight).focused($typing)
                    .padding(.horizontal, 16).frame(height: 52)
                    .background(Theme.surface, in: .rect(cornerRadius: 18, style: .continuous))
                    .accessibilityLabel("קוד ההזמנה").accessibilityIdentifier("code-field")
                Button { scanning = true } label: {
                    Image(systemName: "qrcode.viewfinder").font(.title2).frame(width: 52, height: 52)
                        .background(Theme.quietFill, in: .rect(cornerRadius: 18, style: .continuous))
                }
                .accessibilityLabel("סריקת קוד QR")
            }
            Button { redeem(typed) } label: { if joining { ProgressView().tint(.white) } else { Text("להתחבר") } }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(InviteCode.normalize(typed) == nil || joining)
                .accessibilityIdentifier("join-button")
        }
    }

    @ViewBuilder private var share: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("או שאני אזמין").font(.headline)
            if let invite {
                PaperCard(paper: .yellow) {
                    VStack(spacing: 10) {
                        if let qr = Self.qr(model.inviteURL(invite.code).absoluteString) {
                            Image(uiImage: qr).interpolation(.none).resizable().scaledToFit().padding(.horizontal, 44)
                                .accessibilityLabel("קוד QR להזמנה")
                        }
                        Text(InviteCode.pretty(invite.code)).font(.title.monospaced().bold()).textSelection(.enabled)
                            .environment(\.layoutDirection, .leftToRight).accessibilityIdentifier("my-code")
                        Text("חד-פעמי, בתוקף עד \(NoteDate.short(invite.expires))").font(.footnote).foregroundStyle(Theme.inkSoft)
                    }
                    .padding(.vertical, 22).foregroundStyle(Theme.ink)
                }
                ShareLink(item: model.inviteURL(invite.code),
                          message: Text("מחכה לך ב-LoveNote 💌 הקוד שלך: \(InviteCode.pretty(invite.code))")) {
                    Label("שליחת קישור", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(QuietButtonStyle())
            } else {
                AsyncButton { invite = try await model.createInvite() } label: { Label("יצירת קוד הזמנה", systemImage: "qrcode") }
                    .buttonStyle(QuietButtonStyle())
            }
        }
    }

    /// Opened through an invite link: fill the code in, and let the person confirm.
    private func useLink() {
        guard case .join(let code) = model.link else { return }
        model.link = nil
        if let code { typed = InviteCode.pretty(code) }
    }

    private func redeem(_ raw: String) {
        guard let code = InviteCode.normalize(raw), !joining else { return }
        typed = InviteCode.pretty(code)
        typing = false
        joining = true
        Task {
            defer { joining = false }
            do { try await model.redeem(code) } catch { message = LoveError.message(error) }
        }
    }

    private func run(_ action: @escaping () async throws -> Void) {
        Task {
            do { try await action() } catch is CancellationError {} catch { message = LoveError.message(error) }
        }
    }

    private static func qr(_ text: String) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        let colors = CIFilter.falseColor()
        colors.inputImage = filter.outputImage
        colors.color0 = CIColor(color: UIColor(hex: 0x3B2230))
        colors.color1 = CIColor(color: UIColor(hex: 0xFFF8F0))
        guard let output = colors.outputImage, let image = CIContext().createCGImage(output, from: output.extent) else { return nil }
        return UIImage(cgImage: image)
    }
}

// MARK: Scanner

private struct ScannerSheet: View {
    var onCode: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var allowed: Bool?

    var body: some View {
        NavigationStack {
            Group {
                switch allowed {
                case true: Scanner(onCode: onCode).ignoresSafeArea(edges: .bottom)
                case false:
                    ContentUnavailableView {
                        Label("אין גישה למצלמה", systemImage: "camera")
                    } description: { Text("אפשר לאשר גישה בהגדרות, או להקליד את הקוד.") } actions: {
                        Link("פתיחת ההגדרות", destination: URL(string: UIApplication.openSettingsURLString)!)
                    }
                default: ProgressView()
                }
            }
            .navigationTitle("סריקת הקוד").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("ביטול") { dismiss() } } }
        }
        .task { allowed = await AVCaptureDevice.requestAccess(for: .video) }
    }
}

private struct Scanner: UIViewControllerRepresentable {
    var onCode: (String) -> Void
    func makeUIViewController(context: Context) -> ScannerController { ScannerController(onCode: onCode) }
    func updateUIViewController(_ controller: ScannerController, context: Context) {}
}

private final class ScannerController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
    private let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "lovenote.scanner")
    private lazy var preview = AVCaptureVideoPreviewLayer(session: session)
    private var onCode: ((String) -> Void)?

    init(onCode: @escaping (String) -> Void) {
        self.onCode = onCode
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        guard let camera = AVCaptureDevice.default(for: .video), let input = try? AVCaptureDeviceInput(device: camera),
              session.canAddInput(input) else { return }
        session.addInput(input)
        let output = AVCaptureMetadataOutput()
        guard session.canAddOutput(output) else { return }
        session.addOutput(output)
        output.setMetadataObjectsDelegate(self, queue: .main)
        output.metadataObjectTypes = [.qr]
        preview.videoGravity = .resizeAspectFill
        view.layer.addSublayer(preview)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        preview.frame = view.bounds
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        queue.async { [session] in session.startRunning() }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        queue.async { [session] in session.stopRunning() }
    }

    func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput objects: [AVMetadataObject], from connection: AVCaptureConnection) {
        guard let text = (objects.first as? AVMetadataMachineReadableCodeObject)?.stringValue,
              let url = URL(string: text), case .join(let code?) = DeepLink(url: url), let done = onCode else { return }
        onCode = nil
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        done(code)
    }
}
