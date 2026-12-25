import CardScannerCore
import CoreGraphics
import Foundation

/// Facts about one analysed camera frame, to find out why a card is not read. It never contains digits.
public struct ScanFrame: Sendable, CustomStringConvertible {
    /// Width of the card frame in pixels. Small digits need about 700.
    public let cardWidth: Int
    /// How many pieces of text looked like a card number.
    public let candidates: Int
    /// Whether there is a line of raised digits without paint.
    public let hasRaisedDigits: Bool
    public let milliseconds: Int

    public var description: String { "\(cardWidth) px, candidates \(candidates), raised \(hasRaisedDigits), \(milliseconds) ms" }
}

/// Reads the card frame of one camera image after the other until a number is certain.
final class FrameAnalyzer {
    private let imageReader = CardImageReader()
    private let raisedReader = RaisedDigitReader()
    private var session = CardScanSession()
    private var raisedSession = RaisedDigitSession()
    private var attempt = 0

    func analyze(_ image: GrayImage) throws -> (number: CardNumber?, frame: ScanFrame) {
        let start = Date()
        // One enhancement per frame keeps the camera quick. Stay with one that works, otherwise try the next.
        let readings = try imageReader.readings(image, Enhancement.allCases[attempt])
        if readings.allSatisfy({ $0.number == nil }) { attempt = (attempt + 1) % Enhancement.allCases.count }
        // Digits without paint are invisible to text recognition. The reader for them only knows embossed cards,
        // so it does not run when there is a number that can be read as text.
        let raised = readings.isEmpty ? raisedReader.read(image) : nil
        let number = session.add(readings) ?? raised.flatMap { raisedSession.add($0) }
        let time = Int(Date().timeIntervalSince(start) * 1000)
        return (number, ScanFrame(cardWidth: image.width, candidates: readings.count, hasRaisedDigits: raised != nil, milliseconds: time))
    }
}

enum CardFrame {
    /// Size of the card frame, as a part of the preview.
    static let share: CGFloat = 0.9
    /// Width divided by height of a payment card (ISO/IEC 7810 ID-1).
    static let ratio: CGFloat = 85.6 / 53.98

    /// The largest card frame that fits in a view of this size.
    static func size(in view: CGSize) -> CGSize {
        let width = min(view.width, view.height * ratio) * share
        return CGSize(width: width, height: width / ratio)
    }

    /// The card frame in an image that fills the view and is cut off at the edges.
    static func area(in image: CGSize, view: CGSize) -> CGRect {
        let scale = max(view.width / image.width, view.height / image.height)
        let frame = size(in: view)
        let size = CGSize(width: frame.width / scale, height: frame.height / scale)
        return CGRect(x: (image.width - size.width) / 2, y: (image.height - size.height) / 2, width: size.width, height: size.height)
    }

    /// Without zoom, a card fills the frame so close that many cameras cannot focus. Zooming in lets the user hold the
    /// phone further away. `fieldOfView` is the angle in degrees across the long side of the image.
    static func zoom(minFocus: CGFloat?, fieldOfView: CGFloat, image: CGSize, view: CGSize) -> CGFloat {
        let longSide = 2 * tan(fieldOfView * .pi / 360)
        let visible = longSide * area(in: image, view: view).width / max(image.width, image.height)
        guard visible > 0 else { return 1 }
        let distance = 85.6 / visible
        return min(max(max(180, (minFocus ?? 0) * 1.25) / distance, 1), 3)
    }
}
