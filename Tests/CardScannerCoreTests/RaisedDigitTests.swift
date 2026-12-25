import XCTest
@testable import CardScannerCore

final class RaisedDigitTests: XCTestCase {
    private func fixture(_ name: String) throws -> Data {
        try Data(contentsOf: XCTUnwrap(Bundle.module.url(forResource: "Fixtures/\(name)", withExtension: nil)))
    }

    /// The Android library uses the same method and model, so both have to give the same scores for the same picture.
    func testMatchesTheAndroidLibrary() throws {
        let image = GrayImage(width: 778, height: 491, pixels: try fixture("drawn-card.gray").map { Int32($0) })
        let expected = String(decoding: try fixture("kotlin-scores.txt"), as: UTF8.self).split(separator: "\n")
            .map { $0.split(separator: " ").map { Float($0)! } }
        let result = try XCTUnwrap(RaisedDigitReader().read(image))
        XCTAssertEqual(result.lineScore, expected[0][0], accuracy: 0.0005)
        for place in 0..<16 { for digit in 0..<10 { XCTAssertEqual(result.scores[place][digit], expected[place + 1][digit], accuracy: 0.02) } }
    }

    /// A card with a striped pattern where only thin shadows show the digits.
    private func card(_ number: String, seed: Int) -> GrayImage {
        var state = UInt64(seed + 1)
        func random(_ range: Int) -> Int {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Int(state >> 33) % range
        }
        let (width, height) = (778, 491)
        var values = (0..<width * height).map { 130 + 25 * sin((Float($0 % width) + Float($0 / width) * 0.7) / 60) + Float(random(7) - 3) }
        let (left, top) = (85 + random(12), 265 + random(12))
        for (index, digit) in number.enumerated() where digit != " " {
            let shape = RaisedDigitReader.outline(digit.wholeNumberValue!, width: 32, height: 54, pitch: 31)
            for y in 0..<54 { for x in 0..<32 { values[(top + y) * width + left + index * 31 + x] -= max(shape[y * 32 + x], 0) / shape.max()! * 45 } }
        }
        return GrayImage(width: width, height: height, pixels: values.map { Int32(min(max($0, 0), 255)) })
    }

    func testReadsDigitsThatOnlyHaveShadows() {
        let reader = RaisedDigitReader()
        for number in ["5105 1051 0510 5100", "4000 0566 5566 5556", "5200 8282 8282 8210"] {
            var session = RaisedDigitSession()
            let result = (0..<8).lazy.compactMap { reader.read(self.card(number, seed: $0)).flatMap { session.add($0) } }.first
            XCTAssertEqual(result, CardNumber(number))
        }
    }

    func testFindsNothingOnACardWithoutANumber() {
        let reader = RaisedDigitReader()
        for seed in 0..<4 { XCTAssertNil(reader.read(card("", seed: seed))) }
    }

    private func result(_ count: Int, sure: Float = 3, unsure: [Int: Int] = [:], _ number: String = "4242424242424242") -> CardNumber? {
        let digits = RaisedDigits(scores: number.enumerated().map { place, right in
            (0..<10).map { $0 == right.wholeNumberValue ? 0 : unsure[place] == $0 ? -0.1 : -sure }
        }, lineScore: 0.4)
        var session = RaisedDigitSession()
        return (0..<count).map { _ in session.add(digits) }.last!
    }

    func testNeedsSeveralFramesAndClearDigits() {
        let visa = CardNumber("4242424242424242")
        XCTAssertNil(result(5))
        XCTAssertEqual(result(6), visa)
        XCTAssertNil(result(10, sure: 0.3))
        XCTAssertEqual(result(6, unsure: [3: 2], "4247424242424242"), visa)
        XCTAssertNil(result(10, unsure: [3: 2, 4: 4], "4247124242424242"))
    }

    func testSpeed() {
        let reader = RaisedDigitReader()
        let image = card("5105 1051 0510 5100", seed: 1)
        measure { _ = reader.read(image) }
    }
}
