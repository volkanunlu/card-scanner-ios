import CoreGraphics
import CoreText
import XCTest
@testable import CardScanner
@testable import CardScannerCore

final class CardImageReaderTests: XCTestCase {
    /// A drawn card with dark digits.
    private func card(_ number: String, quarterTurns: Int = 0) throws -> CGImage {
        let (width, height) = (1000, 630)
        let size = quarterTurns % 2 == 0 ? (width, height) : (height, width)
        let context = try XCTUnwrap(CGContext(data: nil, width: size.0, height: size.1, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(CGColor(red: 0.88, green: 0.88, blue: 0.85, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: size.0, height: size.1))
        context.translateBy(x: CGFloat(size.0) / 2, y: CGFloat(size.1) / 2)
        context.rotate(by: CGFloat(quarterTurns) * .pi / 2)
        context.translateBy(x: -500, y: -315)
        for (text, y, points) in [("SAMPLE BANK", 520.0, 34.0), (number, 240.0, 72.0), ("VALID THRU 12/28", 150.0, 34.0)] {
            let font = CTFontCreateWithName("Menlo-Bold" as CFString, points, nil)
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.init(kCTFontAttributeName as String): font]))
            context.textPosition = CGPoint(x: 80, y: y)
            CTLineDraw(line, context)
        }
        return try XCTUnwrap(context.makeImage())
    }

    func testReadsCardsInEveryDirection() throws {
        for number in ["4242 4242 4242 4242", "5105 1051 0510 5100", "3782 822463 10005"] {
            XCTAssertEqual(try CardImageReader().read(card(number)), CardNumber(number))
        }
    }

    /// Changing the order of the groups keeps the check digit right, so only the full number shows that it was read from its start.
    func testReadsTurnedCardsFromTheirStart() throws {
        for number in ["5555 5555 5555 4444", "4000 0566 5566 5556"] {
            for turns in 1...3 { XCTAssertEqual(try CardImageReader().read(card(number, quarterTurns: turns))?.formatted, number, "\(turns)") }
        }
    }

    func testRejectsAWrongNumber() throws {
        XCTAssertNil(try CardImageReader().read(card("4242 4242 4242 4243")))
    }

    func testScannerReadsAPrintedCard() throws {
        let analyzer = FrameAnalyzer()
        let image = try XCTUnwrap(GrayImage(card("4000 0566 5566 5556")))
        XCTAssertEqual((0..<8).lazy.compactMap { _ in try? analyzer.analyze(image).number }.first, CardNumber("4000 0566 5566 5556"))
    }

    func testCardFrameMatchesThePreview() {
        // The image is wider than the view, so its sides are cut off.
        let area = CardFrame.area(in: CGSize(width: 1080, height: 1920), view: CGSize(width: 400, height: 800))
        XCTAssertEqual(area.width, 864, accuracy: 0.01)
        XCTAssertEqual(area.midX, 540, accuracy: 0.01)
        XCTAssertEqual(area.midY, 960, accuracy: 0.01)
    }

    func testZoomsUntilTheCameraCanFocus() {
        let (image, view) = (CGSize(width: 1080, height: 1920), CGSize(width: 393, height: 852))
        let near = CardFrame.zoom(minFocus: 120, fieldOfView: 70, image: image, view: view)
        let far = CardFrame.zoom(minFocus: 240, fieldOfView: 70, image: image, view: view)
        XCTAssertGreaterThanOrEqual(near, 1)
        XCTAssertGreaterThan(far, near)
        XCTAssertLessThanOrEqual(far, 3)
    }
}
