import SwiftUI
import WidgetKit

/// Draws a note exactly as it appears on the Home Screen. Used by the widget itself and by the
/// preview in the "customise widget" screen.
struct NoteFace: View {
    enum Size { case small, medium, large }

    static let margin: CGFloat = 12

    var size: Size
    var state: WidgetState
    var preferences: WidgetPreferences
    var image: UIImage?
    var date: Date
    /// The heart button is only live inside the real widget.
    var heart: AnyView?

    static func paper(_ state: WidgetState, _ preferences: WidgetPreferences) -> PaperColor {
        preferences.paper ?? state.note?.paperColor ?? .yellow
    }

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .top) { decoration }
            .foregroundStyle(Theme.ink)
            .environment(\.layoutDirection, .rightToLeft)
            .environment(\.locale, Locale(identifier: "he_IL"))
    }

    @ViewBuilder private var content: some View {
        if let note = state.note {
            switch size {
            case .small: small(note)
            case .medium: medium(note)
            case .large: large(note)
            }
        } else {
            empty
        }
    }

    private func small(_ note: WidgetNote) -> some View {
        drawing(note)
            .padding(.top, 4).padding(.bottom, 12)
            .overlay(alignment: .bottomTrailing) { heart }
            .overlay(alignment: .bottomLeading) { caption(note).padding(.bottom, 4) }
    }

    private func medium(_ note: WidgetNote) -> some View {
        HStack(spacing: 12) {
            drawing(note).aspectRatio(1, contentMode: .fit)
            VStack(alignment: .leading, spacing: 4) {
                Spacer(minLength: 0)
                if preferences.showsName, let name = state.authorName {
                    Text(name).font(Theme.hand(26)).lineLimit(1).minimumScaleFactor(0.6)
                }
                if preferences.showsTime { time(note).font(.footnote).foregroundStyle(Theme.inkSoft) }
                Spacer(minLength: 0)
                HStack { Spacer(); heart }
            }
        }
    }

    private func large(_ note: WidgetNote) -> some View {
        VStack(spacing: 6) {
            drawing(note).padding(.top, 10)
            HStack(alignment: .bottom) {
                caption(note)
                Spacer(minLength: 8)
                heart
            }
        }
    }

    @ViewBuilder private func drawing(_ note: WidgetNote) -> some View {
        if note.sealed {
            sealed(note).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let image {
            Image(uiImage: image).resizable().fullColorInTintedMode().scaledToFit()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityLabel("ציור \((state.authorName ?? "בן או בת הזוג").prefixed("מ"))")
        } else {
            Image(systemName: "envelope").font(.title).foregroundStyle(Theme.inkSoft)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func sealed(_ note: WidgetNote) -> some View {
        VStack(spacing: 6) {
            Image(systemName: "envelope.fill")
                .font(.system(size: size == .large ? 64 : 34)).foregroundStyle(Theme.heart)
            Text("הפתעה").font(Theme.hand(size == .large ? 34 : 22))
            if let open = note.openDate {
                Text(open > date ? "נפתחת \(NoteDate.short(open, now: date))" : "נפתחת עוד רגע")
                    .font(.caption).foregroundStyle(Theme.inkSoft).multilineTextAlignment(.center)
            }
        }
    }

    @ViewBuilder private func caption(_ note: WidgetNote) -> some View {
        HStack(spacing: 4) {
            if preferences.showsName, let name = state.authorName {
                Text(name).fontWeight(.semibold).lineLimit(1)
            }
            if preferences.showsTime { time(note) }
        }
        .font(size == .large ? .footnote : .caption2)
        .foregroundStyle(Theme.inkSoft)
    }

    private func time(_ note: WidgetNote) -> some View { Text(NoteDate.short(note.date, now: date)).lineLimit(1) }

    private var empty: some View {
        VStack(spacing: 8) {
            SketchHeart().stroke(Theme.heart, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                .frame(width: size == .large ? 84 : 42, height: size == .large ? 78 : 39)
            Text(state.coupled ? "כאן יופיע הפתק הבא" : "פותחים את LoveNote ומתחברים")
                .font(Theme.hand(size == .large ? 26 : 18)).multilineTextAlignment(.center)
        }
        .padding(8)
    }

    @ViewBuilder private var decoration: some View {
        switch preferences.decoration {
        case .tape:
            RoundedRectangle(cornerRadius: 1.5).fill(.white.opacity(0.55))
                .overlay(RoundedRectangle(cornerRadius: 1.5).strokeBorder(Theme.ink.opacity(0.06)))
                .frame(width: size == .small ? 46 : 64, height: size == .small ? 13 : 17)
                .rotationEffect(.degrees(-2.5)).offset(y: size == .small ? -7 : -8)
        case .pin:
            Circle().fill(Theme.heart)
                .overlay(alignment: .topLeading) { Circle().fill(.white.opacity(0.55)).frame(width: 4, height: 4).offset(x: 3, y: 3) }
                .frame(width: 13, height: 13)
                .shadow(color: Theme.ink.opacity(0.35), radius: 1.5, y: 2).offset(y: -4)
        case .none:
            EmptyView()
        }
    }
}

enum NoteDate {
    /// "14:05", "אתמול 14:05", "3 במאי".
    static func short(_ date: Date, now: Date = .now) -> String {
        var calendar = Calendar.current
        calendar.locale = Locale(identifier: "he_IL")
        let time = date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute().locale(Locale(identifier: "he_IL")))
        if calendar.isDate(date, inSameDayAs: now) { return time }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
        if days == -1 { return "אתמול \(time)" }
        if days == 1 { return "מחר \(time)" }
        let day = date.formatted(.dateTime.day().month(.wide).locale(Locale(identifier: "he_IL")))
        return days > 0 ? "\(day) \(time)" : day
    }
}

private extension Image {
    /// Keeps the drawing in full colour when the Home Screen uses tinted or clear icons.
    @ViewBuilder func fullColorInTintedMode() -> some View {
        if #available(iOS 18.0, *) { widgetAccentedRenderingMode(.fullColor) } else { self }
    }
}
