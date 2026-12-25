/// An image with one brightness value from 0 to 255 per pixel.
public struct GrayImage: Sendable {
    public let width, height: Int
    public let pixels: [Int32]

    public init(width: Int, height: Int, pixels: [Int32]) {
        precondition(width > 0 && height > 0 && pixels.count == width * height, "Size does not match the pixels")
        (self.width, self.height, self.pixels) = (width, height, pixels)
    }
}

/// Ways to prepare an image for text recognition. Which one works best depends on the card and the light.
public enum Enhancement: CaseIterable, Sendable {
    /// The image as it is. Best for printed digits and screens.
    case none
    /// Evens out the light and strengthens weak contrast.
    case localContrast
    /// Turns the bright and dark edges of raised digits into dark strokes on white.
    case relief

    public func apply(to image: GrayImage) -> GrayImage {
        let (width, height) = (image.width, image.height)
        func blur(_ values: [Int32], _ radius: Int) -> [Int32] { boxBlur(values, width, height, radius) }
        switch self {
        case .none:
            return image
        case .localContrast:
            let radius = max(height / 12, 4)
            let mean = blur(image.pixels, radius)
            let deviation = blur(zip(image.pixels, mean).map { abs($0 - $1) }, radius)
            return GrayImage(width: width, height: height, pixels: mean.indices.map {
                // The minimum keeps noise in flat areas from being blown up.
                min(max(128 + (image.pixels[$0] - mean[$0]) * 50 / max(deviation[$0], 6), 0), 255)
            })
        case .relief:
            let smooth = blur(image.pixels, 1)
            let edges = blur(zip(smooth, blur(smooth, max(height / 25, 3))).map { abs($0 - $1) }, max(height / 200, 1))
            let strongest = max(edges.sorted()[edges.count * 98 / 100], 8)
            return GrayImage(width: width, height: height, pixels: edges.map { 255 - min($0 * 255 / strongest, 255) })
        }
    }
}

/// The average of the square around every pixel, in time that does not depend on `radius`.
func boxBlur(_ source: [Int32], _ width: Int, _ height: Int, _ radius: Int) -> [Int32] {
    func pass(_ from: [Int32], lines: Int, lineStep: Int, step: Int, length: Int) -> [Int32] {
        [Int32](unsafeUninitializedCapacity: from.count) { to, count in
            from.withUnsafeBufferPointer { from in
                for line in 0..<lines {
                    let start = line * lineStep
                    var sum: Int32 = 0
                    var size: Int32 = 0
                    for index in 0..<min(radius, length) {
                        sum += from[start + index * step]
                        size += 1
                    }
                    for index in 0..<length {
                        if index + radius < length {
                            sum += from[start + (index + radius) * step]
                            size += 1
                        }
                        if index - radius - 1 >= 0 {
                            sum -= from[start + (index - radius - 1) * step]
                            size -= 1
                        }
                        to[start + index * step] = sum / size
                    }
                }
            }
            count = from.count
        }
    }
    let rows = pass(source, lines: height, lineStep: width, step: 1, length: width)
    return pass(rows, lines: width, lineStep: 1, step: width, length: height)
}
