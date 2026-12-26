import Photos
import SwiftUI

struct GalleryView: View {
    private enum Filter: String, CaseIterable, Identifiable {
        case all = "הכול", received = "קיבלתי", sent = "שלחתי", favorites = "מועדפים"
        var id: String { rawValue }
    }

    @Environment(CoupleSpace.self) private var space
    @State private var filter = Filter.all

    private var notes: [Note] {
        switch filter {
        case .all: space.notes
        case .received: space.notes.filter { !space.isMine($0) }
        case .sent: space.notes.filter { space.isMine($0) }
        case .favorites: space.notes.filter { space.isFavorite($0) }
        }
    }

    var body: some View {
        ScrollView {
            Picker("סינון", selection: $filter) { ForEach(Filter.allCases) { Text($0.rawValue).tag($0) } }
                .pickerStyle(.segmented).padding(.bottom, 14)
            if !space.waiting.isEmpty, filter == .all || filter == .sent { waiting }
            if notes.isEmpty {
                ContentUnavailableView(filter == .favorites ? "עוד אין מועדפים" : "כאן ייאספו הזיכרונות",
                                       systemImage: filter == .favorites ? "star" : "photo.on.rectangle",
                                       description: Text(filter == .favorites ? "לוחצים על הכוכב בתוך פתק כדי לשמור אותו כאן." : "כל פתק שתשלחו זה לזה נשמר כאן."))
                    .padding(.top, 60)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 16)], spacing: 20) {
                ForEach(notes) { note in
                    NavigationLink(value: HomeView.Route.note(note.id)) {
                        VStack(spacing: 8) {
                            NoteCard(note: note, radius: 18)
                                .rotationEffect(.degrees(note.id.hashValue.isMultiple(of: 2) ? 0.9 : -0.9))
                            HStack(spacing: 4) {
                                if space.isFavorite(note) { Image(systemName: "star.fill").foregroundStyle(Theme.accentText) }
                                Text("\u{200F}\(space.isMine(note) ? "ממני" : space.partnerName), \(NoteDate.short(note.createdAt))").lineLimit(1)
                            }
                            .font(.caption).foregroundStyle(Theme.textSoft)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .contentMargins(20, for: .scrollContent)
        .background(Theme.background)
        .navigationTitle("הזיכרונות שלנו")
    }

    private var waiting: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(space.waiting) { note in
                HStack {
                    Image(systemName: { if case .surprise = note.delivery { "envelope" } else { "clock" } }())
                    Text("\({ if case .surprise = note.delivery { "הפתעה תיפתח" } else { "פתק יישלח" } }()) \(NoteDate.short(note.delivery.date ?? .now))")
                    Spacer()
                    Button("ביטול", role: .destructive) { space.cancel(note) }.foregroundStyle(.red).frame(minHeight: 44)
                }
                .font(.subheadline)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 4)
        .background(Theme.surface, in: .rect(cornerRadius: 18, style: .continuous))
        .padding(.bottom, 18)
    }
}

struct NoteDetailView: View {
    @Environment(CoupleSpace.self) private var space
    @Environment(\.dismiss) private var dismiss
    var noteId: String
    var onDraw: (DrawingRequest) -> Void

    @State private var message: String?
    @State private var confirmsDelete = false

    private var note: Note? { space.notes.first { $0.id == noteId } }

    var body: some View {
        ScrollView {
            if let note {
                VStack(spacing: 20) {
                    NoteCard(note: note, radius: 30)
                    HStack(spacing: 6) {
                        Text("\u{200F}\(space.isMine(note) ? "ממני" : space.partnerName), \(NoteDate.short(note.createdAt))")
                        if let theirs = note.reactions[space.partnerId] { Text("\(space.partnerName) \(theirs.rawValue)") }
                    }
                    .font(.subheadline).foregroundStyle(Theme.textSoft)
                    if !note.sealed {
                        if !space.isMine(note) {
                            ReactionBar(selected: note.reactions[space.uid]) { space.react($0, to: note) }
                        }
                        AsyncButton { onDraw(.over(try await space.image(for: note), note.paper)) } label: {
                            Label("לצייר על הפתק ולהחזיר", systemImage: "scribble")
                        }
                        .buttonStyle(QuietButtonStyle())
                    }
                }
                .padding(24)
            } else if space.hasLoaded {
                ContentUnavailableView("הפתק כבר לא כאן", systemImage: "heart.slash").padding(.top, 80)
            } else {
                ProgressView().padding(.top, 120)
            }
        }
        .background(Theme.background)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let note, !note.sealed {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button { space.toggleFavorite(note) } label: {
                        Image(systemName: space.isFavorite(note) ? "star.fill" : "star").contentTransition(.symbolEffect(.replace))
                    }
                    .accessibilityLabel(space.isFavorite(note) ? "הסרה מהמועדפים" : "הוספה למועדפים")
                    .sensoryFeedback(.impact, trigger: space.isFavorite(note))
                    Menu {
                        Button("שמירה בתמונות", systemImage: "square.and.arrow.down") { Task { await save(note) } }
                        if space.isMine(note) {
                            Button("מחיקה אצל שנינו", systemImage: "trash", role: .destructive) { confirmsDelete = true }
                        }
                    } label: { Image(systemName: "ellipsis.circle") }
                        .accessibilityLabel("עוד")
                }
            }
        }
        .alert(message ?? "", isPresented: .constant(message != nil)) { Button("סגירה") { message = nil } }
        .confirmationDialog("למחוק את הפתק?", isPresented: $confirmsDelete, titleVisibility: .visible) {
            Button("מחיקה", role: .destructive) {
                if let note { space.delete(note) }
                dismiss()
            }
        } message: { Text("הפתק יימחק גם אצל \(space.partnerName). אי אפשר לשחזר.") }
    }

    private func save(_ note: Note) async {
        guard let image = try? await space.image(for: note) else {
            message = "הציור עוד לא ירד למכשיר. מנסים שוב כשיש חיבור."
            return
        }
        guard await PHPhotoLibrary.requestAuthorization(for: .addOnly) == .authorized else {
            message = "אין הרשאה לשמור בתמונות. אפשר לאשר בהגדרות האייפון."
            return
        }
        guard let data = InkRenderer.picture(image, on: note.paper).jpegData(compressionQuality: 0.95) else { return }
        do {
            try await PHPhotoLibrary.shared().performChanges { @Sendable in
                PHAssetCreationRequest.forAsset().addResource(with: .photo, data: data, options: nil)
            }
            message = "נשמר בתמונות"
        } catch {
            message = "השמירה לא הצליחה. כדאי לבדוק שיש מקום פנוי."
        }
    }
}
