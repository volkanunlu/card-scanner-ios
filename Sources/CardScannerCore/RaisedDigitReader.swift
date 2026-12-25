import Foundation

/// How likely every digit is at each of the 16 places, as logarithms. It never leaves the device.
public struct RaisedDigits: Sendable, CustomStringConvertible, CustomReflectable {
    let scores: [[Float]]
    let lineScore: Float
    public var description: String { "RaisedDigits(line: \(lineScore))" }
    public var customMirror: Mirror { Mirror(self, children: ["line": lineScore]) }
}

/// Reads raised card numbers without paint, which general text recognition does not see.
///
/// Embossed numbers all have the same shapes and an even spacing. First the line is found by comparing the image with
/// outlines of the ten digits at 16 evenly spaced places. Then `DigitNet` judges the picture of every place.
public final class RaisedDigitReader: Sendable {
    private let net = DigitNet()

    public init() {}

    /// `image` has to be the whole card, upright. Returns nil if there is no line of raised digits.
    public func read(_ image: GrayImage) -> RaisedDigits? {
        let card = image.width == Self.width ? image : Self.resize(image)
        let lines = Plane(values: Self.darkLines(card), width: card.width, height: card.height)
        guard let coarse = Self.findLine(lines) else { return nil }
        let line = Self.improve(coarse, steps: [2, 2, 0.4, 0.012], rounds: 4) { Self.outlineScore(lines, $0) }
        let lineScore = Self.outlineScore(lines, line)
        guard lineScore >= Self.minLineScore else { return nil }
        let brightness = Plane(values: card.pixels.map { Float($0) }, width: card.width, height: card.height)
        let best = Self.improve(line, steps: [2, 2, 0.3, 0.01], rounds: 2) { line in
            Float(judge(brightness, lines, line, Self.noShift).reduce(0.0) { $0 + Double($1.max()!) })
        }
        return RaisedDigits(scores: judge(brightness, lines, best, Self.shifts), lineScore: lineScore)
    }

    /// `x` and `y` are the middle of the first digit, `pitch` the distance to the next one.
    private struct Line {
        var x, y, pitch, slope: Float
    }

    private struct Plane {
        let values: [Float]
        let width, height: Int

        @inline(__always)
        static func at(_ values: UnsafeBufferPointer<Float>, _ width: Int, _ height: Int, _ x: Float, _ y: Float) -> Float {
            let left = Int(x)
            let top = Int(y)
            if x < 0 || y < 0 || left >= width - 1 || top >= height - 1 { return 0 }
            let u = x - Float(left)
            let v = y - Float(top)
            let index = top * width + left
            let upper = values[index] * (1 - u) + values[index + 1] * u
            let lower = values[index + width] * (1 - u) + values[index + width + 1] * u
            return upper * (1 - v) + lower * v
        }
    }

    /// Calls `work` for 0..<count on several cores and keeps the order of the results.
    private static func parallel<T>(_ count: Int, _ work: (Int) -> T) -> [T] {
        var results = [T?](repeating: nil, count: count)
        results.withUnsafeMutableBufferPointer { buffer in
            // Every call writes only to its own place.
            nonisolated(unsafe) let buffer = buffer
            withoutActuallyEscaping(work) { work in
                nonisolated(unsafe) let work = work
                DispatchQueue.concurrentPerform(iterations: count) { buffer[$0] = work($0) }
            }
        }
        return results.map { $0! }
    }

    /// Tries small changes of the line and keeps what makes `score` better.
    private static func improve(_ start: Line, steps: [Float], rounds: Int, score: (Line) -> Float) -> Line {
        var (best, bestScore, steps) = (start, score(start), steps)
        for _ in 0..<rounds {
            for kind in 0..<4 {
                for sign: Float in [-1, 1] {
                    let step = sign * steps[kind]
                    var next = best
                    switch kind {
                    case 0: next.x += step
                    case 1: next.y += step
                    // Turning and stretching keep the middle of the number in place.
                    case 2: (next.x, next.pitch) = (best.x - step * 9, best.pitch + step)
                    default: (next.y, next.slope) = (best.y - step * 9 * best.pitch, best.slope + step)
                    }
                    let nextScore = score(next)
                    if nextScore > bestScore { (best, bestScore) = (next, nextScore) }
                }
            }
            for kind in steps.indices { steps[kind] /= 1.8 }
        }
        return best
    }

    private func judge(_ brightness: Plane, _ lines: Plane, _ line: Line, _ shifts: [(Float, Float)]) -> [[Float]] {
        Self.parallel(Self.places.count) { index in
            var input = [Float](repeating: 0, count: 2 * DigitNet.size)
            var sum = [Float](repeating: 0, count: 10)
            for (dx, dy) in shifts {
                Self.sample(brightness, line, Self.places[index], dx, dy, &input, 0)
                Self.sample(lines, line, Self.places[index], dx, dy, &input, DigitNet.size)
                DigitNet.normalise(&input, from: 0, minVariance: 9)
                DigitNet.normalise(&input, from: DigitNet.size, minVariance: 1)
                let result = net.run(input)
                for digit in 0..<10 { sum[digit] += result[digit] / Float(shifts.count) }
            }
            return sum
        }
    }

    /// Cuts out one place, turned upright. Every value is the average of four points.
    private static func sample(_ from: Plane, _ line: Line, _ place: Int, _ dx: Float, _ dy: Float, _ to: inout [Float], _ start: Int) {
        let scale = line.pitch / Float(2 * DigitNet.width)
        let middleX = line.x + Float(place) * line.pitch + dx - 0.5
        let middleY = line.y + Float(place) * line.pitch * line.slope + dy - 0.5
        from.values.withUnsafeBufferPointer { values in
            to.withUnsafeMutableBufferPointer { to in
                for y in 0..<DigitNet.height {
                    for x in 0..<DigitNet.width {
                        var sum: Float = 0
                        for part in 0..<4 {
                            let px = (Float(2 * x + part % 2) + 0.5 - Float(DigitNet.width)) * scale
                            let py = (Float(2 * y + part / 2) + 0.5 - Float(DigitNet.height)) * scale
                            sum += Plane.at(values, from.width, from.height, middleX + px - py * line.slope, middleY + py + px * line.slope)
                        }
                        to[start + y * DigitNet.width + x] = sum / 4
                    }
                }
            }
        }
    }

    private static func outlineScore(_ lines: Plane, _ line: Line) -> Float {
        var cell = [Float](repeating: 0, count: DigitNet.size)
        var total: Float = 0
        for place in places {
            sample(lines, line, place, 0, 0, &cell, 0)
            let mean = Float(cell.reduce(0.0) { $0 + Double($1) } / Double(cell.count))
            var squares: Float = 0
            for index in cell.indices {
                cell[index] -= mean
                squares += cell[index] * cell[index]
            }
            let length = max(squares, Float(cell.count) * 2).squareRoot()
            total += outlines.map { dot(cell, $0) }.max()! / length
        }
        return total / Float(places.count)
    }

    private static func dot(_ a: [Float], _ b: [Float]) -> Float {
        a.withUnsafeBufferPointer { a in
            b.withUnsafeBufferPointer { b in
                var sum: Float = 0
                for index in 0..<a.count { sum += a[index] * b[index] }
                return sum
            }
        }
    }

    /// Looks for the line at a third of the size, only where a card can have its number.
    private static func findLine(_ lines: Plane) -> Line? {
        let width = lines.width / shrink
        let height = lines.height / shrink
        var small = [Float](repeating: 0, count: width * height)
        for y in 0..<height {
            for x in 0..<width {
                var sum: Float = 0
                for dy in 0..<shrink { for dx in 0..<shrink { sum += lines.values[(y * shrink + dy) * lines.width + x * shrink + dx] } }
                small[y * width + x] = sum / Float(shrink * shrink)
            }
        }
        let image = small
        let found = parallel(9) { findLine(image, width, height, pitch: (28 + Float($0) * 0.8) / Float(shrink)) }
        var best = found[0]
        for next in found where next.score > best.score { best = next }
        return best.line
    }

    private static func findLine(_ small: [Float], _ width: Int, _ height: Int, pitch: Float) -> (line: Line?, score: Float) {
        let tw = round(pitch)
        let th = round(pitch * 1.7)
        let top = Int(Float(height) * 0.38)
        let rows = Int(Float(height) * 0.72) - th - top
        let columns = width - tw
        let offsets = places.map { round(Float($0) * pitch) }
        guard rows > 0, columns > offsets[15] else { return (nil, 0) }
        let match = matches(small, width, tw, th, pitch, top, rows, columns)
        var best: Line?
        var bestScore: Float = 0
        match.withUnsafeBufferPointer { match in
            for slopeStep in -4...4 {
                let slope = Float(slopeStep) * 0.015
                let drops = places.map { round(Float($0) * pitch * slope) }
                let steps = zip(offsets, drops).map { $0 + $1 * columns }
                let first = max(0, -drops[15])
                let last = min(rows, rows - drops[15])
                guard first < last else { continue }
                for y in first..<last {
                    for x in 0..<columns - offsets[15] {
                        var sum: Float = 0
                        for step in steps { sum += match[y * columns + x + step] }
                        if sum > bestScore {
                            bestScore = sum
                            best = Line(x: (Float(x) + Float(tw) / 2) * Float(shrink), y: (Float(y + top) + Float(th) / 2) * Float(shrink),
                                        pitch: pitch * Float(shrink), slope: slope)
                        }
                    }
                }
            }
        }
        return (best, bestScore)
    }

    /// How well the best digit outline fits at every position.
    private static func matches(_ image: [Float], _ width: Int, _ tw: Int, _ th: Int, _ pitch: Float, _ top: Int, _ rows: Int, _ columns: Int) -> [Float] {
        var result = [Float](repeating: 0, count: rows * columns)
        let size = tw * th
        // All ten outlines in one array.
        let templates = (0..<10).flatMap { outline($0, width: tw, height: th, pitch: pitch) }
        var patch = [Float](repeating: 0, count: size)
        result.withUnsafeMutableBufferPointer { result in
            patch.withUnsafeMutableBufferPointer { patch in
                image.withUnsafeBufferPointer { image in
                    templates.withUnsafeBufferPointer { templates in
                        for y in 0..<rows {
                            for x in 0..<columns {
                                var sum: Float = 0
                                var squares: Float = 0
                                for row in 0..<th {
                                    for column in 0..<tw {
                                        let value = image[(y + top + row) * width + x + column]
                                        patch[row * tw + column] = value
                                        sum += value
                                        squares += value * value
                                    }
                                }
                                let length = max(squares - sum * sum / Float(size), Float(size) * 2).squareRoot()
                                var best: Float = 0
                                for digit in 0..<10 {
                                    var score: Float = 0
                                    for index in 0..<size { score += patch[index] * templates[digit * size + index] }
                                    if score > best { best = score }
                                }
                                result[y * columns + x] = best / length
                            }
                        }
                    }
                }
            }
        }
        return result
    }

    private static func resize(_ image: GrayImage) -> GrayImage {
        let height = round(Float(image.height) * Float(width) / Float(image.width))
        let scale = Float(image.width) / Float(width)
        let values = image.pixels.map { Float($0) }
        return values.withUnsafeBufferPointer { values in
            GrayImage(width: width, height: height, pixels: (0..<width * height).map { index in
                let x = min(max((Float(index % width) + 0.5) * scale - 0.5, 0), Float(image.width) - 1.01)
                let y = min(max((Float(index / width) + 0.5) * scale - 0.5, 0), Float(image.height) - 1.01)
                return Int32(round(Plane.at(values, image.width, image.height, x, y)))
            })
        }
    }

    static let width = 778
    private static let shrink = 3
    private static let minLineScore: Float = 0.31

    /// Four groups of four digits with a space between them.
    private static let places = (0...18).filter { $0 % 5 != 4 }
    private static let noShift: [(Float, Float)] = [(0, 0)]
    private static let shifts: [(Float, Float)] = [-1.5, 0, 1.5].flatMap { y in [-1.5, 0, 1.5].map { ($0, y) } }
    private static let outlines = (0..<10).map { outline($0, width: DigitNet.width, height: DigitNet.height, pitch: Float(DigitNet.width)) }

    private static func round(_ value: Float) -> Int { Int((value + 0.5).rounded(.down)) }

    /// Thin lines that are darker than both sides, such as the shadow at the edge of a raised digit.
    static func darkLines(_ image: GrayImage) -> [Float] {
        let smooth = boxBlur(image.pixels, image.width, image.height, 1)
        let closed = spread(spread(smooth, image.width, image.height, isMax: true), image.width, image.height, isMax: false)
        return zip(closed, smooth).map { Float(min($0 - $1, 25)) }
    }

    private static func spread(_ source: [Int32], _ width: Int, _ height: Int, isMax: Bool) -> [Int32] {
        func pass(_ from: [Int32], step: Int, length: Int, lines: Int, lineStep: Int) -> [Int32] {
            [Int32](unsafeUninitializedCapacity: from.count) { to, count in
                from.withUnsafeBufferPointer { from in
                    for line in 0..<lines {
                        let start = line * lineStep
                        for index in 0..<length {
                            var value = from[start + index * step]
                            for near in max(0, index - 5)...min(length - 1, index + 5) {
                                let other = from[start + near * step]
                                value = isMax ? max(value, other) : min(value, other)
                            }
                            to[start + index * step] = value
                        }
                    }
                }
                count = from.count
            }
        }
        let rows = pass(source, step: 1, length: width, lines: height, lineStep: width)
        return pass(rows, step: width, length: height, lines: width, lineStep: 1)
    }

    /// The strokes of the digits as lines in a box of 1 x 1.
    private static let strokes: [[[SIMD2<Double>]]] = [
        ".15,0 .85,0 1,.1 1,.9 .85,1 .15,1 0,.9 0,.1 .15,0",
        ".2,.06 .5,0 .5,1;.1,1 .9,1",
        "0,0 .85,0 1,.1 1,.4 .85,.5 .15,.5 0,.6 0,1 1,1",
        "0,0 .85,0 .95,.1 .95,.38 .8,.47;.3,.47 .85,.47 1,.57 1,.9 .85,1 0,1",
        ".2,0 0,.62 1,.62;.68,.35 .68,1",
        ".95,0 .08,0 .08,.42 .85,.42 1,.52 1,.9 .85,1 0,1",
        ".3,0 .08,0 0,.1 0,.9 .15,1 .85,1 1,.9 1,.55 .85,.45 0,.45",
        "0,.15 0,0 1,0 1,.3 .6,.6 .6,1",
        ".2,0 .8,0 .9,.1 .9,.38 .8,.46 .2,.46 .1,.38 .1,.1 .2,0;.2,.46 .8,.46 1,.56 1,.9 .85,1 .15,1 0,.9 0,.56 .2,.46",
        "1,.55 .15,.55 0,.45 0,.1 .15,0 .85,0 1,.1 1,.9 .9,1 .65,1",
    ].map { digit in
        digit.split(separator: ";").map { stroke in
            stroke.split(separator: " ").map { point in
                let numbers = point.split(separator: ",").map { Double($0.hasPrefix(".") ? "0\($0)" : String($0))! }
                return SIMD2(numbers[0], numbers[1])
            }
        }
    }

    /// The outline of a digit with an average of 0 and a length of 1, ready to be compared with an image.
    static func outline(_ digit: Int, width: Int, height: Int, pitch: Float) -> [Float] {
        let box = SIMD2(Double(pitch) * 0.55, Double(pitch) * 1.2)
        let edge = Double(pitch) * 0.09
        let soft = Double(pitch) * 0.05 + 0.3
        let segments = strokes[digit].flatMap { stroke in zip(stroke, stroke.dropFirst()).map { ($0 * box, $1 * box) } }
        var result = (0..<width * height).map { index -> Float in
            let point = SIMD2(Double(index % width) + 0.5 - (Double(width) - box.x) / 2,
                              Double(index / width) + 0.5 - (Double(height) - box.y) / 2)
            let distance = segments.map { start, end -> Double in
                let line = end - start
                let along = min(max(((point - start) * line).sum() / (line * line).sum(), 0), 1)
                let rest = point - start - along * line
                return (rest * rest).sum().squareRoot()
            }.min()!
            return Float(exp(-(distance - edge) * (distance - edge) / (2 * soft * soft)))
        }
        let mean = Float(result.reduce(0.0) { $0 + Double($1) } / Double(result.count))
        for index in result.indices { result[index] -= mean }
        let length = Float(result.reduce(0.0) { $0 + Double($1 * $1) }.squareRoot())
        return result.map { $0 / length }
    }
}
