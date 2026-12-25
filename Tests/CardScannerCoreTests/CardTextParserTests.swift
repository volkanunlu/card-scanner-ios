import XCTest
@testable import CardScannerCore

final class CardTextParserTests: XCTestCase {
    private func line(_ text: String, top: Int = 100, tilt: Int = 0, x: Int = 0) -> [TextBox] {
        var left = x
        return text.split(separator: " ").enumerated().map { index, word in
            defer { left += word.count * 20 + 20 }
            return TextBox(text: String(word), left: left, top: top + index * tilt, right: left + word.count * 20, bottom: top + index * tilt + 40)
        }
    }

    private func read(_ boxes: [TextBox]) -> [String] { CardTextParser.parse(boxes).compactMap { $0.number?.digits } }

    func testReadsAFullCard() {
        let card = line("MY BANK 444 0 555", top: 0) + line("4242 4242 4242 4242") + line("VALID THRU 12/28", top: 180)
        XCTAssertEqual(read(card.shuffled()), ["4242424242424242"])
        XCTAssertEqual(read(line("4242 4242 4242 4242", tilt: 8)), ["4242424242424242"])
        XCTAssertEqual(read(line("3782 822463 10005")), ["378282246310005"])
    }

    func testReadsShortRowsWithOtherTextBesideThem() {
        let rows = ["5555", "5555", "5555", "4444"].enumerated().flatMap { line($1, top: $0 * 60) }
        XCTAssertEqual(read(rows + line("12/28", top: 60, x: 110) + line("0850 222 0 724", top: 300)), ["5555555555554444"])
        XCTAssertEqual(read(line("5105 1051", top: 0) + line("0510 5100", top: 60)), ["5105105105105100"])
        XCTAssertEqual(read(line("5105 1051", top: 0) + line("0510 5100", top: 300)), [])
    }

    func testNeverReadsASidewaysNumberAsShortRows() {
        let groups = ["4444", "5555", "5555", "5555"].enumerated().map { TextBox(text: $1, left: 470, top: 63 + $0 * 70, right: 494, bottom: 119 + $0 * 70) }
        XCTAssertEqual(read(groups), [])
        XCTAssertEqual(read(groups.map { TextDirection.up.straighten($0, width: 778, height: 491) }), ["5555555555554444"])
    }

    func testCorrectsLettersThatLookLikeDigits() {
        XCTAssertEqual(read(line("S555 5SS5 5555 4444")), ["5555555555554444"])
    }

    func testIgnoresWhatIsNotACardNumber() {
        XCTAssertTrue(CardTextParser.parse(line("0850 222 0 724")).isEmpty)
        XCTAssertTrue(CardTextParser.parse(line("**** **** **** 4242")).isEmpty)
        XCTAssertTrue(CardTextParser.parse([]).isEmpty)
    }

    func testSessionNeedsSeveralFramesAndNoSecondCard() {
        let (visa, mastercard) = (CardReading("4242424242424242"), CardReading("5555555555554444"))
        var session = CardScanSession()
        XCTAssertNil(session.add([visa]))
        XCTAssertNil(session.add([visa, mastercard]))
        XCTAssertNil(session.add([visa]))
        XCTAssertEqual(session.add([visa]), visa.number)
    }

    func testSessionVotesWhenNoFrameIsFullyRight() {
        var session = CardScanSession()
        let results = (0..<6).map { index -> CardNumber? in
            var digits = Array("4242424242424242")
            digits[index * 2] = "8"
            return session.add([CardReading(String(digits))])
        }
        XCTAssertEqual(results, Array(repeating: nil, count: 5) + [CardNumber("4242424242424242")])
        var wrong = CardScanSession()
        for _ in 0..<20 { XCTAssertNil(wrong.add([CardReading("4242424248424242")])) }
    }
}
