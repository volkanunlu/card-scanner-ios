import CardScannerCore
import CoreGraphics
import Vision

@_exported import enum CardScannerCore.CardNetwork
@_exported import struct CardScannerCore.CardNumber

/// Reads card numbers from still images, such as a photo from the library.
///
/// Images are processed on the device. They are not stored or sent anywhere. Do not call it on the main thread.
/// Raised digits without paint need several camera frames, so only `CardScanner` reads them.
public struct CardImageReader: Sendable {
    public init() {}

    /// Returns the card number, or nil if there is none or more than one.
    /// A single image cannot be double-checked, so let the user confirm the result.
    public func read(_ image: CGImage) throws -> CardNumber? {
        guard let gray = GrayImage(image) else { return nil }
        let found = try Set(Enhancement.allCases.flatMap { try readings(gray, $0) }.compactMap(\.number))
        return found.count == 1 ? found.first : nil
    }

    func readings(_ image: GrayImage, _ enhancement: Enhancement) throws -> [CardReading] {
        try textBoxes(enhancement.apply(to: image)).flatMap(CardTextParser.parse)
    }

    /// One list for every direction that text runs in, turned so that the text runs to the right.
    private func textBoxes(_ image: GrayImage) throws -> [[TextBox]] {
        guard let picture = image.cgImage else { return [] }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        // Language correction would change digits into words.
        request.usesLanguageCorrection = false
        request.recognitionLanguages = ["en-US"]
        try VNImageRequestHandler(cgImage: picture).perform([request])

        let (width, height) = (CGFloat(image.width), CGFloat(image.height))
        var boxes: [TextDirection: [TextBox]] = [:]
        for observation in request.results ?? [] {
            guard let text = observation.topCandidates(1).first else { continue }
            let words = text.string.split(separator: " ").compactMap { word -> TextBox? in
                guard let box = try? text.boundingBox(for: word.startIndex..<word.endIndex)?.boundingBox else { return nil }
                // Vision counts from the bottom.
                return TextBox(text: String(word), left: Int(box.minX * width), top: Int((1 - box.maxY) * height),
                               right: Int(box.maxX * width), bottom: Int((1 - box.minY) * height))
            }
            guard let first = words.first, let last = words.last else { continue }
            // The words are in reading order. That tells the direction, except when there is only one.
            let direction = words.count > 1
                ? TextDirection(dx: Double(last.left + last.right - first.left - first.right), dy: Double(last.top + last.bottom - first.top - first.bottom))
                : TextDirection(dx: (observation.topRight.x - observation.topLeft.x) * width, dy: (observation.topLeft.y - observation.topRight.y) * height)
            boxes[direction, default: []] += words.map { direction.straighten($0, width: image.width, height: image.height) }
        }
        return Array(boxes.values)
    }
}

extension GrayImage {
    init?(_ image: CGImage) {
        let scale = min(1, 1600 / CGFloat(max(image.width, image.height)))
        let (width, height) = (Int(CGFloat(image.width) * scale), Int(CGFloat(image.height) * scale))
        var bytes = [UInt8](repeating: 0, count: width * height)
        let isDrawn = bytes.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                                          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard isDrawn else { return nil }
        self.init(width: width, height: height, pixels: bytes.map { Int32($0) })
    }

    var cgImage: CGImage? {
        guard let data = CGDataProvider(data: Data(pixels.map { UInt8(clamping: $0) }) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width,
                       space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                       provider: data, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }
}
