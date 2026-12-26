import SwiftUI

enum DrawingRequest: Identifiable {
    case fresh
    case live
    case over(UIImage, PaperColor)

    var id: String {
        switch self {
        case .fresh: "fresh"
        case .live: "live"
        case .over: "over"
        }
    }
}

struct DrawingScreen: View {
    @Environment(CoupleSpace.self) private var space
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var request: DrawingRequest

    @State private var model: DrawingModel?
    @State private var delivery: Delivery = .now
    @State private var sheet: Sheet?
    @State private var flying = false
    @State private var sentCount = 0
    @State private var toast: String?
    @State private var confirmsClear = false
    @State private var message: String?

    private enum Sheet: String, Identifiable { case text, stickers, timing; var id: String { rawValue } }

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            if let model { content(model) }
            if flying { HeartsRising().ignoresSafeArea() }
        }
        .foregroundStyle(Theme.text)
        .onAppear(perform: prepare)
        .onDisappear { model?.stopLive() }
        .onChange(of: scenePhase) { _, phase in if phase != .active { model?.saveDraftNow() } }
        .sensoryFeedback(.success, trigger: sentCount)
        .interactiveDismissDisabled()
    }

    private func prepare() {
        guard model == nil else { return }
        let clock = { [space] in space.serverNow() }
        switch request {
        case .fresh:
            model = DrawingModel(draftURL: AppModel.draftURL, clock: clock)
        case .live:
            let new = DrawingModel(live: space.live, clock: clock)
            new.paper = .cream
            new.startLive()
            model = new
        case .over(let image, let paper):
            let new = DrawingModel(clock: clock)
            new.drawOver(image, paper: paper)
            model = new
        }
    }

    private var isLive: Bool { if case .live = request { true } else { false } }

    // MARK: Layout

    private func content(_ model: DrawingModel) -> some View {
        VStack(spacing: 0) {
            topBar(model)
            Spacer(minLength: 8)
            if isLive { presence }
            NoteSurface(model: model)
                .padding(.horizontal, 14)
                .scaleEffect(flying && !reduceMotion ? 0.12 : 1)
                .rotationEffect(.degrees(flying && !reduceMotion ? 14 : 0))
                .offset(x: flying && !reduceMotion ? -140 : 0, y: flying && !reduceMotion ? -520 : 0)
                .opacity(flying ? 0 : 1)
            Spacer(minLength: 8)
            DrawingTools(model: model, onText: { sheet = .text }, onStickers: { sheet = .stickers }, onClear: { confirmsClear = true })
                .disabled(flying)
        }
        .overlay(alignment: .top) {
            if let toast {
                Text(toast).font(.subheadline.weight(.semibold)).padding(.horizontal, 18).padding(.vertical, 11)
                    .background(Theme.surface, in: .capsule).shadow(color: .black.opacity(0.12), radius: 10, y: 4)
                    .padding(.top, 60).transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .confirmationDialog("לנקות את הפתק?", isPresented: $confirmsClear, titleVisibility: .visible) {
            Button("ניקוי", role: .destructive) { model.clear() }
        } message: { Text(isLive ? "הציור יימחק אצל שניכם." : "אפשר להתחרט עם ״ביטול פעולה״.") }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .text: TextSheet(color: model.color) { model.add(.text, $0) }
            case .stickers: StickerSheet { model.add(.sticker, $0) }
            case .timing: TimingSheet(delivery: $delivery)
            }
        }
        .alert("הפתק לא נשלח", isPresented: .constant(message != nil)) {
            Button("הבנתי") { message = nil }
        } message: { Text(message ?? "") }
    }

    private func topBar(_ model: DrawingModel) -> some View {
        HStack(spacing: 4) {
            icon("xmark", "סגירה") {
                model.saveDraftNow()
                dismiss()
            }
            Spacer()
            icon("arrow.uturn.backward", "ביטול פעולה", enabled: model.canUndo) { model.undo() }
            icon("arrow.uturn.forward", "ביצוע מחדש", enabled: model.canRedo) { model.redo() }
            Spacer()
            icon(delivery == .now ? "clock" : "clock.badge.checkmark", "זמן שליחה") { sheet = .timing }
            Button { send(model) } label: {
                Image(systemName: "paperplane.fill").font(.title3).foregroundStyle(.white)
                    .frame(width: 58, height: 46).background(Theme.heart, in: .capsule)
                    .opacity(model.canSend ? 1 : 0.4)
            }
            .disabled(!model.canSend || flying)
            .accessibilityLabel("שליחה \(space.partnerName.prefixed("ל"))").accessibilityIdentifier("send")
        }
        .padding(.horizontal, 12).padding(.top, 6)
        .environment(\.layoutDirection, .rightToLeft)
    }

    private func icon(_ name: String, _ label: String, enabled: Bool = true, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: name).font(.title3).frame(width: 46, height: 46).contentShape(.rect) }
            .disabled(!enabled).opacity(enabled ? 1 : 0.35).foregroundStyle(Theme.text).accessibilityLabel(label)
    }

    private var presence: some View {
        HStack(spacing: 8) {
            Avatar(profile: space.partner, size: 28)
            Text(!space.live.isConnected ? "מתחברים…" : space.live.partnerIsHere
                 ? "ציור משותף עם \(space.partnerName)" : "שלחנו הזמנה. מחכים \(space.partnerName.prefixed("ל"))")
                .font(.subheadline)
        }
        .foregroundStyle(space.live.partnerIsHere ? Theme.text : Theme.textSoft)
        .padding(.bottom, 12)
        .animation(.spring, value: space.live.partnerIsHere)
        .accessibilityIdentifier("presence")
    }

    // MARK: Sending

    private func send(_ model: DrawingModel) {
        model.selectedItem = nil
        guard let png = InkRenderer.exportPNG(model.document, base: model.base) else {
            message = LoveError.imageTooLarge.localizedDescription
            return
        }
        do {
            try space.send(png: png, paper: model.paper, delivery: delivery)
        } catch {
            message = "אין מספיק מקום פנוי במכשיר."
            return
        }
        sentCount += 1
        if isLive { // stay on the shared page
            show("נשלח כפתק")
            return
        }
        model.reset()
        model.saveDraftNow()
        withAnimation(reduceMotion ? .easeOut(duration: 0.3) : .spring(duration: 0.9, bounce: 0.12)) { flying = true }
        Task {
            try? await Task.sleep(for: .seconds(reduceMotion ? 0.6 : 1.35))
            dismiss()
        }
    }

    private func show(_ text: String) {
        withAnimation(.spring) { toast = text }
        Task {
            try? await Task.sleep(for: .seconds(2))
            withAnimation(.spring) { toast = nil }
        }
    }
}

// MARK: The note

private struct NoteSurface: View {
    @Environment(\.displayScale) private var displayScale
    var model: DrawingModel

    var body: some View {
        PaperCard(paper: model.paper, radius: 28) {
            GeometryReader { proxy in
                let unit = proxy.size.width / NoteCanvas.side
                ZStack {
                    InkCanvas(model: model, document: model.document, base: model.base, partner: model.partnerStroke)
                    ForEach(model.document.items) { item in
                        ItemView(item: item, unit: unit, pixelsPerUnit: unit * displayScale, model: model)
                    }
                }
                .environment(\.layoutDirection, .leftToRight) // canvas coordinates always run left to right
            }
        }
        .accessibilityIdentifier("note-surface")
    }
}

/// Text or sticker: drag, pinch, rotate; tap to select.
private struct ItemView: View {
    var item: CanvasItem
    var unit: CGFloat
    var pixelsPerUnit: CGFloat
    var model: DrawingModel

    @GestureState private var drag: CGSize = .zero
    @GestureState private var pinch: CGFloat = 1
    @GestureState private var turn: Angle = .zero

    private var isSelected: Bool { model.selectedItem == item.id }

    var body: some View {
        let size = InkRenderer.size(of: item)
        let scale = item.scale * unit * pinch
        Image(uiImage: InkRenderer.image(of: item, pixelsPerUnit: pixelsPerUnit))
            .resizable()
            .frame(width: size.width * scale, height: size.height * scale)
            .padding(8)
            .overlay {
                if isSelected {
                    RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.heart, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                }
            }
            .contentShape(.rect)
            .rotationEffect(.degrees(item.rotation) + turn)
            .overlay(alignment: .top) {
                if isSelected {
                    Button { model.deleteSelected() } label: {
                        Image(systemName: "trash.fill").font(.footnote).foregroundStyle(.white)
                            .frame(width: 32, height: 32).background(Theme.ink, in: .circle).padding(6).contentShape(.rect)
                    }
                    .offset(y: -44).accessibilityLabel("מחיקת הפריט")
                }
            }
            .position(x: item.x * unit + drag.width, y: item.y * unit + drag.height)
            .gesture(move.simultaneously(with: MagnifyGesture()
                .updating($pinch) { value, state, _ in state = value.magnification }
                .onEnded { value in
                    change { $0.scale = min(6, max(0.25, $0.scale * value.magnification)) }
                })
                .simultaneously(with: RotateGesture()
                    .updating($turn) { value, state, _ in state = value.rotation }
                    .onEnded { value in change { $0.rotation += value.rotation.degrees } }))
            .onTapGesture { model.selectedItem = isSelected ? nil : item.id }
            .accessibilityLabel(item.text)
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    private var move: some Gesture {
        DragGesture(minimumDistance: 2)
            .updating($drag) { value, state, _ in state = value.translation }
            .onEnded { value in
                change {
                    $0.x = min(1000, max(0, $0.x + value.translation.width / unit))
                    $0.y = min(1000, max(0, $0.y + value.translation.height / unit))
                }
            }
    }

    private func change(_ edit: (inout CanvasItem) -> Void) {
        // Read the latest version: pinch, rotation and drag can end one after the other.
        guard var latest = model.document.items.first(where: { $0.id == item.id }) else { return }
        edit(&latest)
        model.selectedItem = latest.id
        model.update(latest)
    }
}

// MARK: Tools

private struct DrawingTools: View {
    @Bindable var model: DrawingModel
    var onText: () -> Void
    var onStickers: () -> Void
    var onClear: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                Circle().fill(Theme.text).frame(width: 5, height: 5)
                Slider(value: $model.width, in: model.tool.widthRange).tint(Theme.heart).accessibilityLabel("עובי הקו")
                Circle().fill(Theme.text).frame(width: 16, height: 16)
            }
            .environment(\.layoutDirection, .leftToRight)
            .padding(.horizontal, 20)
            ScrollView(.horizontal) {
                HStack(spacing: 4) {
                    ForEach(Array(zip(InkPalette.colors, InkPalette.names)), id: \.0) { hex, name in swatch(hex, name) }
                }
                .padding(.horizontal, 14)
            }
            .scrollIndicators(.hidden)
            .opacity(model.tool == .eraser ? 0.35 : 1)
            HStack(spacing: 0) {
                ForEach(InkTool.allCases) { tool in
                    let isOn = model.tool == tool
                    Button { model.tool = tool } label: {
                        VStack(spacing: 3) {
                            Image(systemName: tool.symbol).font(.title3).frame(height: 24)
                            Text(tool.title).font(.caption2)
                        }
                        .foregroundStyle(isOn ? Theme.accentText : Theme.text)
                        .frame(maxWidth: .infinity, minHeight: 54)
                        .background(isOn ? Theme.quietFill : .clear, in: .rect(cornerRadius: 16, style: .continuous))
                    }
                    .accessibilityAddTraits(isOn ? .isSelected : []).accessibilityIdentifier("tool-\(tool.rawValue)")
                }
                Divider().frame(height: 34).padding(.horizontal, 4)
                extra("textformat", "טקסט", action: onText)
                extra("face.smiling", "מדבקה", action: onStickers)
                Menu {
                    Picker("צבע הפתק", selection: $model.paper) { ForEach(PaperColor.allCases) { Text($0.title).tag($0) } }
                    Button("ניקוי הפתק", systemImage: "trash", role: .destructive, action: onClear).disabled(model.isEmpty)
                } label: { extraLabel("ellipsis.circle", "פתק") }
                    .accessibilityIdentifier("note-menu")
            }
            .padding(6)
            .background(Theme.surface, in: .rect(cornerRadius: 22, style: .continuous))
            .padding(.horizontal, 12)
        }
        .buttonStyle(.plain)
        .padding(.bottom, 8)
        .sensoryFeedback(.selection, trigger: model.tool)
        .sensoryFeedback(.selection, trigger: model.color)
    }

    private func swatch(_ hex: String, _ name: String) -> some View {
        let isOn = model.color == hex
        return Button {
            model.color = hex
            if model.tool == .eraser { model.tool = .pen }
        } label: {
            Circle().fill(Color(UIColor(hexString: hex)))
                .overlay(Circle().strokeBorder(Theme.text.opacity(0.18), lineWidth: 1))
                .frame(width: isOn ? 28 : 30, height: isOn ? 28 : 30)
                .padding(4)
                .overlay { if isOn { Circle().strokeBorder(Theme.text, lineWidth: 2) } }
                .frame(width: 44, height: 44).contentShape(.rect)
        }
        .accessibilityLabel(name).accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func extra(_ symbol: String, _ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { extraLabel(symbol, title) }
    }

    private func extraLabel(_ symbol: String, _ title: String) -> some View {
        VStack(spacing: 3) {
            Image(systemName: symbol).font(.title3).frame(height: 24)
            Text(title).font(.caption2)
        }
        .foregroundStyle(Theme.text).frame(maxWidth: .infinity, minHeight: 54).contentShape(.rect)
    }
}

// MARK: Sheets

private struct TextSheet: View {
    @Environment(\.dismiss) private var dismiss
    var color: String
    var onAdd: (String) -> Void
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            TextField("כותבים כאן…", text: $text, axis: .vertical)
                .font(Theme.hand(34)).multilineTextAlignment(.center).lineLimit(1...4).focused($focused)
                .foregroundStyle(color == "FFFFFF" ? Theme.ink : Color(UIColor(hexString: color)))
                .padding(20).frame(maxWidth: .infinity, minHeight: 130)
                .background(Theme.noteYellow, in: .rect(cornerRadius: 22, style: .continuous))
                .environment(\.colorScheme, .light)
                .padding(20).frame(maxHeight: .infinity, alignment: .top)
                .background(Theme.background)
                .navigationTitle("טקסט על הפתק").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("ביטול") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("הוספה") { onAdd(text); dismiss() }
                            .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
        }
        .presentationDetents([.medium])
        .onAppear { focused = true }
    }
}

private struct StickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    var onAdd: (String) -> Void
    @State private var own = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 10)], spacing: 10) {
                        ForEach(InkPalette.labels, id: \.self) { label in
                            Button { pick(label) } label: {
                                Text(label).font(Theme.hand(22)).lineLimit(1).minimumScaleFactor(0.7)
                                    .foregroundStyle(Theme.ink).frame(maxWidth: .infinity, minHeight: 46)
                                    .background(Theme.pink, in: .rect(cornerRadius: 14, style: .continuous))
                            }
                        }
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 52))], spacing: 8) {
                        ForEach(InkPalette.emoji, id: \.self) { emoji in
                            Button { pick(emoji) } label: { Text(emoji).font(.system(size: 34)).frame(width: 52, height: 52) }
                        }
                    }
                    TextField("אימוג'י אחר מהמקלדת", text: $own)
                        .padding(14).background(Theme.surface, in: .rect(cornerRadius: 16, style: .continuous))
                        .onChange(of: own) { _, value in
                            if let last = value.last, last.unicodeScalars.contains(where: { $0.properties.isEmojiPresentation || $0.value == 0xFE0F }) {
                                pick(String(last))
                            }
                        }
                }
                .padding(20)
            }
            .buttonStyle(.plain)
            .background(Theme.background)
            .navigationTitle("מדבקות").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("ביטול") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }

    private func pick(_ text: String) {
        onAdd(text)
        dismiss()
    }
}

struct TimingSheet: View {
    private enum Mode: Hashable { case now, scheduled, surprise }

    @Environment(\.dismiss) private var dismiss
    @Binding var delivery: Delivery
    @State private var mode: Mode
    @State private var date: Date

    init(delivery: Binding<Delivery>) {
        _delivery = delivery
        switch delivery.wrappedValue {
        case .now: _mode = State(initialValue: .now)
        case .scheduled: _mode = State(initialValue: .scheduled)
        case .surprise: _mode = State(initialValue: .surprise)
        }
        _date = State(initialValue: delivery.wrappedValue.date ?? .now.addingTimeInterval(3600))
    }

    var body: some View {
        NavigationStack {
            Form {
                Picker("מתי לשלוח", selection: $mode) {
                    option("עכשיו", "ברגע שלוחצים על המטוס").tag(Mode.now)
                    option("בשעה שאבחר", "עד אז לא יופיע שום דבר בצד השני").tag(Mode.scheduled)
                    option("הפתעה סגורה", "מעטפה מופיעה מיד ונפתחת בשעה שתיבחר").tag(Mode.surprise)
                }
                .pickerStyle(.inline).labelsHidden()
                if mode != .now {
                    DatePicker("תאריך ושעה", selection: $date, in: Date.now.addingTimeInterval(60)...Date.now.addingTimeInterval(360 * 86400))
                }
            }
            .animation(.default, value: mode)
            .scrollContentBackground(.hidden).background(Theme.background)
            .navigationTitle("זמן שליחה").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("סיום") {
                        delivery = switch mode {
                        case .now: .now
                        case .scheduled: .scheduled(date)
                        case .surprise: .surprise(date)
                        }
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func option(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            Text(detail).font(.footnote).foregroundStyle(Theme.textSoft)
        }
    }
}
