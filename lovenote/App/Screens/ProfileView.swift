import PhotosUI
import SwiftUI

/// First-time profile, and later editing from Settings.
struct ProfileView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var isFirstTime: Bool

    @State private var name = ""
    @State private var avatar: Data?
    @State private var picked: PhotosPickerItem?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 22) {
            if isFirstTime {
                Text("איך יקראו לך על הפתק?").font(Theme.hand(36, relativeTo: .largeTitle)).padding(.top, 40)
            }
            PhotosPicker(selection: $picked, matching: .images) {
                Avatar(profile: Profile(name: name.isEmpty ? "♥" : name, avatar: avatar), size: 116)
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: "camera.fill").font(.footnote).foregroundStyle(.white)
                            .frame(width: 34, height: 34).background(Theme.heart, in: .circle)
                    }
            }
            .accessibilityLabel("בחירת תמונת פרופיל")
            TextField("השם שלך", text: $name)
                .font(.title3).multilineTextAlignment(.center).textContentType(.givenName).submitLabel(.done).focused($focused)
                .padding(.vertical, 15).padding(.horizontal, 16)
                .background(Theme.surface, in: .rect(cornerRadius: 18, style: .continuous))
                .accessibilityIdentifier("name-field")
            Spacer()
            AsyncButton {
                try await model.saveProfile(name: name, avatar: avatar)
                if !isFirstTime { dismiss() }
            } label: { Text(isFirstTime ? "המשך" : "שמירה") }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .padding(24)
        .background(Theme.background)
        .navigationTitle(isFirstTime ? "" : "הפרופיל שלי")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            name = model.profile?.name ?? model.suggestedName
            avatar = model.profile?.avatar
            focused = isFirstTime && name.isEmpty
        }
        .onChange(of: picked) { _, item in
            Task {
                guard let data = try? await item?.loadTransferable(type: Data.self), let image = UIImage(data: data) else { return }
                avatar = Self.thumbnail(image)
            }
        }
    }

    /// 256 px square JPEG, small enough to live next to the name in the database.
    private static func thumbnail(_ image: UIImage) -> Data? {
        let side: CGFloat = 256, scale = side / min(image.size.width, image.size.height)
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let square = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { _ in
            image.draw(in: CGRect(origin: CGPoint(x: (side - size.width) / 2, y: (side - size.height) / 2), size: size))
        }
        for quality in [0.75, 0.5, 0.3] {
            if let data = square.jpegData(compressionQuality: quality), data.count < 60_000 { return data }
        }
        return nil
    }
}
