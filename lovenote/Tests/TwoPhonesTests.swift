import FirebaseAuth
import FirebaseCore
import FirebaseDatabase
import SwiftUI
import XCTest
@testable import LoveNote

/// Two independent Firebase connections run the app's real sending and receiving code against the
/// Firebase emulators. Skipped when the emulators are not running.
@MainActor
final class TwoPhonesTests: XCTestCase {
    private struct Phone {
        var backend: Backend
        var space: CoupleSpace
        var root: URL
    }

    private func waitFor(_ what: String, seconds: Double = 20, _ condition: () -> Bool) async throws {
        let end = Date.now.addingTimeInterval(seconds)
        while !condition() {
            guard Date.now < end else { return XCTFail("timed out: \(what)") }
            try await Task.sleep(for: .milliseconds(30))
        }
    }

    private func makeBackend(_ name: String) async throws -> Backend {
        let id = "\(name)-\(UUID().uuidString)"
        FirebaseApp.configure(name: id, options: Backend.emulatorOptions())
        let backend = Backend(app: try XCTUnwrap(FirebaseApp.app(name: id)), emulatorHost: "127.0.0.1")
        try await backend.auth.createUser(withEmail: "\(UUID().uuidString)@test.dev", password: "password")
        try await backend.ref("users/\(backend.uid!)/profile").setValue(["name": name, "updatedAt": ServerValue.timestamp()])
        return backend
    }

    private func makePair() async throws -> (Phone, Phone) {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["LN_EMULATOR_HOST"] != nil, "emulators are not running")
        let a = try await makeBackend("דני"), b = try await makeBackend("נועה")
        let invite = try await a.call("createInvite")
        let code = try XCTUnwrap(invite["code"] as? String)
        let pairing = try await b.call("redeemInvite", ["code": code])
        let couple = try XCTUnwrap(pairing["coupleId"] as? String)
        try await a.refreshToken()
        try await b.refreshToken()
        func phone(_ mine: Backend, _ other: Backend) -> Phone {
            let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
            return Phone(backend: mine, space: CoupleSpace(backend: mine, coupleId: couple, uid: mine.uid!, partnerId: other.uid!, storageRoot: root), root: root)
        }
        return (phone(a, b), phone(b, a))
    }

    private func drawing(_ y: Double) throws -> Data {
        var document = DrawingDocument()
        document.put(InkStroke(id: UUID().uuidString, tool: .pen, color: "FF4D6D", width: 30, order: 1,
                               points: stride(from: 100.0, through: 900, by: 8).map { InkPoint(x: $0, y: y + sin($0 / 60) * 80, weight: 1) }))
        return try XCTUnwrap(InkRenderer.exportPNG(document, base: nil))
    }

    func testNotesTravelInBothDirections() async throws {
        let (dani, noa) = try await makePair()
        for (from, to, y) in [(dani, noa, 300.0), (noa, dani, 700.0)] {
            let png = try drawing(y)
            let started = Date.now
            let item = try from.space.send(png: png, paper: .pink, delivery: .now)
            try await waitFor("note arrives") { to.space.latestReceived?.id == item.id }
            let note = try XCTUnwrap(to.space.latestReceived)
            let image = try await to.space.image(for: note)
            print("LN_LATENCY \(Int(Date.now.timeIntervalSince(started) * 1000)) ms, send to visible drawing (local emulator)")
            XCTAssertEqual(note.authorId, from.backend.uid)
            XCTAssertEqual(note.paper, .pink)
            XCTAssertEqual(image.size.width * image.scale, 900)
            XCTAssertEqual(try Data(contentsOf: to.root.appending(path: "Notes/\(to.space.coupleId)/\(item.id).png")), png)
            try await waitFor("outbox empties") { from.space.outbox.items.isEmpty }
            to.space.react(.kiss, to: note)
            try await waitFor("reaction comes back") {
                from.space.notes.first { $0.id == item.id }?.reactions[to.backend.uid!] == .kiss
            }
        }
    }

    func testNoteDrawnOfflineIsSentWhenTheConnectionReturns() async throws {
        let (dani, noa) = try await makePair()
        // A queue saved on disk by a previous launch, with a stopped sender = phone was offline and closed.
        let offline = Outbox(backend: dani.backend, coupleId: dani.space.coupleId, uid: dani.backend.uid!, root: dani.root.appending(path: "late"))
        offline.stop()
        let folder = dani.root.appending(path: "late/Outbox/\(dani.backend.uid!)")
        let item = Outbox.Item(id: "offline-note-1", coupleId: dani.space.coupleId, paper: .cream, delivery: .now, queuedAt: .now)
        try drawing(500).write(to: folder.appending(path: "\(item.id).png"))
        try JSONEncoder().encode(item).write(to: folder.appending(path: "\(item.id).json"))
        XCTAssertNil(noa.space.latestReceived)

        let relaunched = Outbox(backend: dani.backend, coupleId: dani.space.coupleId, uid: dani.backend.uid!, root: dani.root.appending(path: "late"))
        XCTAssertEqual(relaunched.items.map(\.id), [item.id])
        relaunched.sendNow()
        try await waitFor("late note arrives") { noa.space.latestReceived?.id == item.id }
        try await waitFor("queue empties") { relaunched.items.isEmpty }
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appending(path: "\(item.id).json").path))

        // Sending the very same item again (answer lost on the way) must not get stuck.
        try drawing(500).write(to: folder.appending(path: "\(item.id).png"))
        try JSONEncoder().encode(item).write(to: folder.appending(path: "\(item.id).json"))
        let again = Outbox(backend: dani.backend, coupleId: dani.space.coupleId, uid: dani.backend.uid!, root: dani.root.appending(path: "late"))
        again.sendNow()
        try await waitFor("duplicate is recognised") { again.items.isEmpty }
        XCTAssertEqual(noa.space.notes.count, 1)
    }

    func testScheduledAndSurprise() async throws {
        let (dani, noa) = try await makePair()
        let later = Date.now.addingTimeInterval(3600)
        let hidden = try dani.space.send(png: drawing(300), paper: .cream, delivery: .scheduled(later))
        let surprise = try dani.space.send(png: drawing(600), paper: .lavender, delivery: .surprise(later))
        try await waitFor("teaser") { noa.space.latestReceived?.id == surprise.id }
        XCTAssertEqual(noa.space.latestReceived?.sealed, true)
        XCTAssertFalse(noa.space.notes.contains { $0.id == hidden.id })
        try await waitFor("sender sees both waiting") { dani.space.waiting.count == 2 }
        dani.space.waiting.forEach { dani.space.cancel($0) }
        try await waitFor("cancelled") { noa.space.notes.isEmpty && dani.space.waiting.isEmpty }
    }

    func testSharedCanvasShowsTheLineWhileItIsDrawn() async throws {
        let (dani, noa) = try await makePair()
        let his = DrawingModel(live: dani.space.live), hers = DrawingModel(live: noa.space.live)
        his.startLive()
        hers.startLive()
        try await waitFor("both present") { dani.space.live.partnerIsHere && noa.space.live.partnerIsHere }

        for (drawer, watcher) in [(his, hers), (hers, his)] {
            var stroke = drawer.newStroke()
            for step in 0..<12 {
                let point = InkPoint(x: 100 + Double(step) * 50, y: 400, weight: 1)
                stroke.points.append(point)
                drawer.strokeMoved(stroke, new: [point][...])
                try await Task.sleep(for: .milliseconds(20))
            }
            try await waitFor("half-drawn line is visible") { watcher.partnerStroke?.id == stroke.id && watcher.partnerStroke!.points.count > 3 }
            XCTAssertFalse(watcher.document.strokes.contains { $0.id == stroke.id })
            drawer.finish(stroke)
            try await waitFor("finished line") { watcher.document.strokes.contains(stroke) && watcher.partnerStroke == nil }
        }
        XCTAssertEqual(his.document, hers.document)
        his.undo()
        try await waitFor("undo reaches the other phone") { hers.document.strokes.count == 1 }
        XCTAssertEqual(his.document, hers.document)
        his.add(.text, "אוהב אותך")
        try await waitFor("text arrives") { hers.document.items.first?.text == "אוהב אותך" }
        hers.clear()
        try await waitFor("clear reaches the other phone") { his.isEmpty }
        noa.space.live.stop()
        try await waitFor("leaving is noticed") { !dani.space.live.partnerIsHere }
        dani.space.live.stop()
    }

    /// The exact path the widget uses: device secret → HTTP feed → App Group files.
    func testWidgetFeedAndHeart() async throws {
        let (dani, noa) = try await makePair()
        var last = Date.now
        func step(_ name: String) {
            print("LN_STEP \(name): \(Int(Date.now.timeIntervalSince(last) * 1000)) ms")
            last = .now
        }
        let store = SharedStore.shared
        store.clear()
        store.apiBaseURL = noa.backend.apiBaseURL
        let credential = try DeviceCredential.loadOrCreate()
        try await noa.backend.call("registerDevice", ["deviceId": credential.deviceId, "secretHash": credential.secretHash, "env": "sandbox"])
        step("register device")

        let png = try drawing(500)
        let item = try dani.space.send(png: png, paper: .yellow, delivery: .now)
        try await waitFor("note") { noa.space.latestReceived?.id == item.id }
        step("note visible")
        // The local emulator freezes for up to 15 s while it starts its function processes. The app
        // recovers at its next refresh, and so does this. Any other error still fails the test.
        for attempt in 1...3 {
            do {
                try await FeedClient().refresh()
                break
            } catch let error as URLError where error.code == .timedOut && attempt < 3 {
                print("LN_RETRY feed: attempt \(attempt) timed out")
            }
        }
        step("feed with picture")
        XCTAssertEqual(store.state.note?.id, item.id)
        XCTAssertEqual(store.state.authorName, "דני")
        XCTAssertTrue(store.hasImage(for: item.id))
        try await FeedClient().react("❤️", to: item.id)
        step("heart")
        XCTAssertNil(store.pendingReaction)
        try await waitFor("heart reaches the author") { dani.space.notes.first?.reactions[noa.backend.uid!] == .heart }

        // Offline: the last note stays, and a tapped heart waits.
        store.apiBaseURL = URL(string: "http://127.0.0.1:1/none")
        try? await FeedClient().refresh()
        try? await FeedClient().react("😂", to: item.id)
        XCTAssertEqual(store.state.note?.id, item.id)
        XCTAssertEqual(store.pendingReaction?.emoji, "😂")
        store.apiBaseURL = noa.backend.apiBaseURL
        try await FeedClient().refresh()
        try await waitFor("late reaction") { dani.space.notes.first?.reactions[noa.backend.uid!] == .laugh }

        for (name, size, frame) in [("small", NoteFace.Size.small, CGSize(width: 170, height: 170)),
                                    ("medium", .medium, CGSize(width: 364, height: 170)), ("large", .large, CGSize(width: 364, height: 382))] {
            let view = NoteFace(size: size, state: store.state, preferences: WidgetPreferences(), image: store.image(for: item.id), date: .now,
                                heart: AnyView(Image(systemName: "heart.fill").foregroundStyle(Theme.heart).frame(width: 34, height: 34).background(.white.opacity(0.7), in: .circle)))
                .padding(NoteFace.margin).frame(width: frame.width, height: frame.height).background { PaperFill(paper: .yellow) }
                .clipShape(.rect(cornerRadius: 24))
            let renderer = ImageRenderer(content: view)
            renderer.scale = 3
            let attachment = XCTAttachment(image: try XCTUnwrap(renderer.uiImage))
            attachment.name = "widget-\(name)"
            attachment.lifetime = .keepAlways
            add(attachment)
        }
    }

    func testStrangerIsLockedOut() async throws {
        let (dani, _) = try await makePair()
        let stranger = try await makeBackend("זר")
        do {
            _ = try await stranger.ref("notes/\(dani.space.coupleId)").getData()
            XCTFail("a stranger read the notes")
        } catch {}
    }
}
