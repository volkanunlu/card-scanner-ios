import Foundation

/// A small neural network that recognises one raised digit. It was trained only on drawn digits.
///
/// Two 3x3 convolutions with pooling, then two full layers. The input has two layers of 16 x 27 values:
/// the brightness and the thin dark lines.
final class DigitNet: Sendable {
    static let width = 16, height = 27, size = width * height
    private static let inputs = 2, a = 12, b = 24, hidden = 64
    private static let width1 = width / 2, height1 = height / 2, width2 = width1 / 2, height2 = height1 / 2
    private static let layers = [
        a * (inputs * 9 + 1), b * (a * 9 + 1), hidden * (b * height2 * width2 + 1), 10 * (hidden + 1),
    ]

    private let weights: [Float]

    init() {
        guard let url = Bundle.module.url(forResource: "raised-digits", withExtension: "bin"), let data = try? Data(contentsOf: url),
              data.count == Self.layers.reduce(0, { $0 + 4 + $1 * 2 }) else { fatalError("The digit model is missing") }
        let bytes = [UInt8](data)
        var position = 0
        var weights: [Float] = []
        for size in Self.layers {
            // Every layer has a scale, followed by 16 bit numbers. All of them are big endian.
            let scale = Float(bitPattern: bytes[position..<position + 4].reduce(0) { $0 << 8 | UInt32($1) })
            position += 4
            for _ in 0..<size {
                weights.append(Float(Int16(bitPattern: UInt16(bytes[position]) << 8 | UInt16(bytes[position + 1]))) * scale)
                position += 2
            }
        }
        self.weights = weights
    }

    /// The logarithm of the probability of every digit.
    func run(_ input: [Float]) -> [Float] {
        let n = Self.layers
        let first = pool(convolve(input, Self.inputs, Self.height, Self.width, Self.a, 0), Self.a, Self.height, Self.width)
        let second = pool(convolve(first, Self.a, Self.height1, Self.width1, Self.b, n[0]), Self.b, Self.height1, Self.width1)
        let output = full(full(second, Self.hidden, n[0] + n[1]).map { max($0, 0) }, 10, n[0] + n[1] + n[2])
        let best = output.max()!
        let total = output.reduce(0.0) { $0 + exp(Double($1 - best)) }
        return output.map { $0 - best - Float(log(total)) }
    }

    private func full(_ from: [Float], _ count: Int, _ offset: Int) -> [Float] {
        weights.withUnsafeBufferPointer { weights in
            from.withUnsafeBufferPointer { from in
                (0..<count).map { index in
                    let start = offset + index * (from.count + 1)
                    var sum = weights[start + from.count]
                    for i in 0..<from.count { sum += weights[start + i] * from[i] }
                    return sum
                }
            }
        }
    }

    private func convolve(_ from: [Float], _ inputs: Int, _ h: Int, _ w: Int, _ outputs: Int, _ offset: Int) -> [Float] {
        var to = [Float](repeating: 0, count: outputs * h * w)
        to.withUnsafeMutableBufferPointer { to in
            from.withUnsafeBufferPointer { from in
                weights.withUnsafeBufferPointer { weights in
                    for output in 0..<outputs {
                        let kernel = offset + output * (inputs * 9 + 1)
                        let base = output * h * w
                        for index in base..<base + h * w { to[index] = weights[kernel + inputs * 9] }
                        for input in 0..<inputs {
                            for dy in -1...1 {
                                for dx in -1...1 {
                                    let weight = weights[kernel + input * 9 + (dy + 1) * 3 + dx + 1]
                                    let columns = max(0, -dx)..<min(w, w - dx)
                                    for y in max(0, -dy)..<min(h, h - dy) {
                                        let source = input * h * w + (y + dy) * w + dx
                                        let target = base + y * w
                                        for x in columns { to[target + x] += weight * from[source + x] }
                                    }
                                }
                            }
                        }
                        for index in base..<base + h * w where to[index] < 0 { to[index] = 0 }
                    }
                }
            }
        }
        return to
    }

    private func pool(_ from: [Float], _ count: Int, _ h: Int, _ w: Int) -> [Float] {
        var to: [Float] = []
        to.reserveCapacity(count * (h / 2) * (w / 2))
        for layer in 0..<count {
            for y in 0..<h / 2 {
                for x in 0..<w / 2 {
                    let index = layer * h * w + 2 * y * w + 2 * x
                    to.append(max(max(from[index], from[index + 1]), max(from[index + w], from[index + w + 1])))
                }
            }
        }
        return to
    }

    /// Makes the brightness and contrast of a layer the same for every picture.
    static func normalise(_ values: inout [Float], from start: Int, minVariance: Float) {
        let range = start..<start + size
        var sum: Float = 0
        var squares: Float = 0
        for index in range {
            sum += values[index]
            squares += values[index] * values[index]
        }
        let mean = sum / Float(size)
        let deviation = max(squares / Float(size) - mean * mean, minVariance).squareRoot()
        for index in range { values[index] = min(max((values[index] - mean) / deviation, -4), 4) }
    }
}
