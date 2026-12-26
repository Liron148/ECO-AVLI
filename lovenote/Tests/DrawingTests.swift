import SwiftUI
import XCTest
@testable import LoveNote

final class DrawingTests: XCTestCase {
    private func stroke(_ id: String, _ tool: InkTool = .pen, order: Double = 0, y: Double = 500, width: Double = 40) -> InkStroke {
        InkStroke(id: id, tool: tool, color: "FF4D6D", width: width, order: order,
                  points: stride(from: 100.0, through: 900, by: 10).map { InkPoint(x: $0, y: y, weight: 1) })
    }

    private func alpha(_ image: UIImage, _ x: Int, _ y: Int) -> UInt8 {
        var pixel: [UInt8] = [0, 0, 0, 0]
        let context = CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let cg = image.cgImage!
        context.draw(cg, in: CGRect(x: -x, y: y - cg.height + 1, width: cg.width, height: cg.height))
        return pixel[3]
    }

    func testPointsSurviveTheTripBetweenPhones() {
        let points = [InkPoint(x: 0, y: 1000, weight: 1), InkPoint(x: -20.4, y: 512.3, weight: 0.355)]
        XCTAssertEqual(PointCodec.decode(PointCodec.encode(points)), points)
        XCTAssertEqual(PointCodec.decode("not base64!"), [])
        XCTAssertEqual(PointCodec.decode("AAAA").count, 0) // truncated
    }

    func testLayersFollowDrawingTimeNotArrivalTime() {
        var first = DrawingDocument(), second = DrawingDocument()
        let a = stroke("a", order: 1), b = stroke("b", order: 2), c = stroke("c", order: 3)
        [a, b, c].forEach { first.put($0) }
        [c, a, b, b].forEach { second.put($0) }
        XCTAssertEqual(first, second)
        XCTAssertEqual(first.strokes.map(\.id), ["a", "b", "c"])
    }

    @MainActor func testUndoRedoAndClear() {
        let model = DrawingModel()
        model.finish(stroke("a", order: 1))
        model.finish(stroke("b", order: 2))
        model.undo()
        XCTAssertEqual(model.document.strokes.map(\.id), ["a"])
        model.redo()
        XCTAssertEqual(model.document.strokes.map(\.id), ["a", "b"])
        model.clear()
        XCTAssertTrue(model.isEmpty)
        model.undo()
        XCTAssertEqual(model.document.strokes.count, 2)
        model.undo()
        model.finish(stroke("c", order: 3))
        XCTAssertFalse(model.canRedo)
    }

    func testUndoNeverTouchesPartnerStrokes() {
        var document = DrawingDocument()
        let mine = CanvasChange(addedStrokes: [stroke("mine", order: 1)])
        document.apply(mine)
        document.put(stroke("partner", order: 2))
        document.apply(mine.inverse)
        XCTAssertEqual(document.strokes.map(\.id), ["partner"])
    }

    func testEveryToolDrawsAndEraserErasesToTransparent() {
        for tool in [InkTool.pen, .pencil, .marker] {
            var document = DrawingDocument()
            document.put(stroke("s", tool, order: 1, width: 60))
            let image = InkRenderer.exportImage(document, base: nil, pixels: 500)
            let covered = (0..<20).filter { alpha(image, 100 + $0 * 12, 250) > 0 }.count
            XCTAssertGreaterThan(covered, 8, "\(tool)")
            XCTAssertEqual(alpha(image, 250, 60), 0, "paper stays transparent")
            document.put(stroke("e", .eraser, order: 2, width: 140))
            XCTAssertEqual(alpha(InkRenderer.exportImage(document, base: nil, pixels: 500), 250, 250), 0, "\(tool) erased")
        }
    }

    func testHebrewTextAndStickersAreExported() throws {
        var document = DrawingDocument()
        for (index, text) in ["אוהבים אותך", "Love you", "❤️", "לילה טוב"].enumerated() {
            document.put(CanvasItem(id: "\(index)", kind: index < 2 ? .text : .sticker, text: text, color: "3B2230",
                                    x: 500, y: 150 + Double(index) * 220, scale: 1, rotation: 0, order: Double(index)))
        }
        let image = InkRenderer.exportImage(document, base: nil)
        let attachment = XCTAttachment(image: image)
        attachment.name = "items"
        attachment.lifetime = .keepAlways
        add(attachment)
        let empty = InkRenderer.exportImage(DrawingDocument(), base: nil).pngData()!.count
        XCTAssertGreaterThan(image.pngData()!.count, empty * 3)
        XCTAssertNotNil(UIFont(name: Theme.handwriting, size: 20), "handwriting font is bundled")
    }

    @MainActor func testDraftSurvivesRestart() {
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let model = DrawingModel(draftURL: url)
        model.paper = .lavender
        model.finish(stroke("a", order: 1))
        model.saveDraftNow()
        let restored = DrawingModel(draftURL: url)
        XCTAssertEqual(restored.document, model.document)
        XCTAssertEqual(restored.paper, .lavender)
    }

    @MainActor func testHeartsAreVisibleMidway() throws {
        let view = HeartsFrame(hearts: HeartsFrame.make(), time: 0.75).frame(width: 390, height: 844).background(Theme.cream)
        let attachment = XCTAttachment(image: try XCTUnwrap(ImageRenderer(content: view).uiImage))
        attachment.name = "hearts"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testHebrewPrefixBeforeNames() {
        XCTAssertEqual("נועה".prefixed("ל"), "לנועה")
        XCTAssertEqual("Noa".prefixed("ל"), "ל-\u{2068}Noa\u{2069}")
    }

    func testLinksAndCodes() {
        XCTAssertEqual(InviteCode.normalize("abcd-efgh"), "ABCDEFGH")
        XCTAssertNil(InviteCode.normalize("ABC"))
        XCTAssertEqual(DeepLink(url: URL(string: "lovenote://join?code=abcdefgh")!), .join(code: "ABCDEFGH"))
        XCTAssertEqual(DeepLink(url: URL(string: "https://x.web.app/join?code=ABCD-EFGH")!), .join(code: "ABCDEFGH"))
        XCTAssertEqual(DeepLink(url: DeepLink.drawURL), .draw)
        XCTAssertNil(DeepLink(url: URL(string: "https://x.web.app/other")!))
        XCTAssertEqual(DayStamp.date("2020-02-14").map(DayStamp.string), "2020-02-14")
    }
}
