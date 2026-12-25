import XCTest
@testable import CardScannerCore

/// All numbers here are the public test numbers of payment providers.
final class CardNumberTests: XCTestCase {
    func testRecognisesTheNetwork() {
        let numbers: [String: CardNetwork] = [
            "4242424242424242": .visa, "5555555555554444": .mastercard, "2223003122003222": .mastercard,
            "378282246310005": .americanExpress, "6011111111111117": .discover, "3056930009020004": .dinersClub,
            "36227206271667": .dinersClub, "3566002020360505": .jcb, "6200000000000005": .unionPay,
        ]
        for (digits, network) in numbers { XCTAssertEqual(CardNumber(digits)?.network, network, digits) }
    }

    func testRejectsEverySingleWrongDigit() {
        let digits = Array("4242424242424242")
        for index in digits.indices {
            for digit in "0123456789" where digit != digits[index] {
                var wrong = digits
                wrong[index] = digit
                XCTAssertNil(CardNumber(String(wrong)))
            }
        }
    }

    func testRejectsWrongLengthsAndOtherText() {
        for text in ["", "4242", "42424242424242424", "0000000000000000", "4242 4242 4242 424x", "٤٢٤٢424242424242"] {
            XCTAssertNil(CardNumber(text), text)
        }
    }

    func testGroupsLikeTheCard() {
        XCTAssertEqual(CardNumber("4242-4242-4242-4242")?.formatted, "4242 4242 4242 4242")
        XCTAssertEqual(CardNumber("378282246310005")?.formatted, "3782 822463 10005")
    }

    func testTextFormHidesTheNumber() throws {
        let number = try XCTUnwrap(CardNumber("5555555555554444"))
        XCTAssertEqual("\(number)", "CardNumber(Mastercard, ending in 4444)")
        var dumped = ""
        dump(number, to: &dumped)
        dump(CardReading(number.digits), to: &dumped)
        XCTAssertFalse((dumped + "\(CardReading(number.digits))").contains("5555"))
    }
}
