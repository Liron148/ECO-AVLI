import SwiftUI
import WidgetKit

struct WidgetStyleView: View {
    @State private var preferences = SharedStore.shared.preferences
    @State private var size = NoteFace.Size.small
    private let store = SharedStore.shared

    var body: some View {
        let state = store.state
        Form {
            Section {
                VStack(spacing: 18) {
                    preview(state)
                    Picker("גודל", selection: $size) {
                        Text("קטן").tag(NoteFace.Size.small)
                        Text("בינוני").tag(NoteFace.Size.medium)
                        Text("גדול").tag(NoteFace.Size.large)
                    }
                    .pickerStyle(.segmented)
                }
                .listRowInsets(EdgeInsets()).listRowBackground(Color.clear).listRowSeparator(.hidden)
            }
            Section("צבע הפתק") {
                HStack(spacing: 6) {
                    paperButton(nil)
                    ForEach(PaperColor.allCases) { paperButton($0) }
                }
                .frame(maxWidth: .infinity)
            }
            Section("מה מחזיק את הפתק") {
                Picker("קישוט", selection: $preferences.decoration) {
                    ForEach(WidgetPreferences.Decoration.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
            }
            Section {
                Toggle("שם השולח", isOn: $preferences.showsName)
                Toggle("שעת השליחה", isOn: $preferences.showsTime)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("הפתק במסך הבית").navigationBarTitleDisplayMode(.inline)
        .animation(.spring(duration: 0.4), value: preferences)
        .animation(.spring(duration: 0.4), value: size)
        .onChange(of: preferences) { _, new in
            store.preferences = new
            WidgetCenter.shared.reloadAllTimelines()
        }
        .sensoryFeedback(.selection, trigger: preferences)
    }

    private func preview(_ state: WidgetState) -> some View {
        let frame = switch size {
        case .small: CGSize(width: 158, height: 158)
        case .medium: CGSize(width: 330, height: 155)
        case .large: CGSize(width: 330, height: 345)
        }
        return NoteFace(size: size, state: state, preferences: preferences,
                        image: state.note.flatMap { store.image(for: $0.id) }, date: .now,
                        heart: AnyView(Image(systemName: "heart").foregroundStyle(Theme.heart).frame(width: 34, height: 34)
                            .background(.white.opacity(0.7), in: .circle)))
            .padding(NoteFace.margin)
            .frame(width: frame.width, height: frame.height)
            .background { PaperFill(paper: NoteFace.paper(state, preferences)) }
            .clipShape(.rect(cornerRadius: 24, style: .continuous))
            .shadow(color: .black.opacity(0.14), radius: 14, y: 8)
            .environment(\.colorScheme, .light)
            .frame(maxWidth: .infinity).padding(.top, 14)
    }

    private func paperButton(_ paper: PaperColor?) -> some View {
        let isOn = preferences.paper == paper
        return Button { preferences.paper = paper } label: {
            VStack(spacing: 6) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous).fill(paper?.color ?? Theme.quietFill)
                    if paper == nil { Image(systemName: "wand.and.stars").foregroundStyle(Theme.text) }
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(isOn ? Theme.accentText : Theme.text.opacity(0.15), lineWidth: isOn ? 2.5 : 1)
                }
                .frame(width: 46, height: 46)
                Text(paper.map { $0 == .yellow ? "צהוב" : $0.title } ?? "של השולח").font(.caption2).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(paper?.title ?? "הצבע שבחר השולח").accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

struct WidgetGuideView: View {
    private let steps: [(String, String)] = [
        ("לוחצים לחיצה ארוכה על מקום ריק במסך הבית", "עד שהאייקונים מתחילים לרעוד."),
        ("לוחצים על ״עריכה״ למעלה", "ובוחרים ״הוספת וידג׳ט״. במכשירים עם iOS 17 יש שם כפתור +."),
        ("מחפשים LoveNote", "ובוחרים גודל: קטן, בינוני או גדול."),
        ("לוחצים ״הוספת וידג׳ט״", "וגוררים את הפתק למקום שהכי נוח לראות."),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                Text("הפתק חי על מסך הבית. מוסיפים אותו פעם אחת, והוא מתחלף לבד.").foregroundStyle(Theme.textSoft)
                ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                    HStack(alignment: .firstTextBaseline, spacing: 16) {
                        Text("\(index + 1)").font(Theme.hand(38)).foregroundStyle(Theme.accentText).frame(width: 30)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(step.0).font(.headline)
                            Text(step.1).font(.subheadline).foregroundStyle(Theme.textSoft)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("כמה מהר הוא מתעדכן?").font(.headline)
                    Text("בדרך כלל תוך שניות. לפעמים iOS דוחה את העדכון כדי לחסוך סוללה, למשל במצב צריכה נמוכה. פתיחת האפליקציה תמיד מרעננת אותו.")
                        .font(.subheadline).foregroundStyle(Theme.textSoft)
                }
                .padding(18).frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.surface, in: .rect(cornerRadius: 20, style: .continuous))
            }
            .padding(24)
        }
        .background(Theme.background)
        .navigationTitle("הוספה למסך הבית").navigationBarTitleDisplayMode(.inline)
    }
}
