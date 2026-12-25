/// A piece of text found in an image, with the position of its box in pixels. The top of the image is 0.
public struct TextBox: Equatable, Sendable {
    public var text: String
    public var left, top, right, bottom: Int

    public init(text: String, left: Int, top: Int, right: Int, bottom: Int) {
        (self.text, self.left, self.top, self.right, self.bottom) = (text, left, top, right, bottom)
    }

    var height: Int { bottom - top }
}

/// Digits that are laid out like a card number. A misread digit can make them fail the check digit.
public struct CardReading: Hashable, Sendable, CustomStringConvertible, CustomReflectable {
    public let digits: String
    public let number: CardNumber?

    init(_ digits: String) {
        self.digits = digits
        number = CardNumber(digits)
    }

    public var description: String { "CardReading(\(digits.count) digits, valid: \(number != nil))" }
    public var customMirror: Mirror { Mirror(self, children: ["count": digits.count]) }
}

/// Finds card numbers in recognised text.
///
/// Phone numbers, dates and customer numbers are also on a card, and one random number in ten passes the check digit.
/// For that reason digits count only when they are grouped like a card number, never as a slice of something longer.
public enum CardTextParser {
    public static func parse(_ boxes: [TextBox]) -> [CardReading] {
        let rows = rows(of: boxes)
        var seen = Set<String>()
        return (rows.flatMap(readRow) + readStacked(rows)).filter { seen.insert($0).inserted }.map(CardReading.init)
    }

    private struct Piece {
        let box: TextBox
        /// The digits in this box, or nil if it cannot be part of a card number.
        let digits: String?
        let realDigits: Int

        init(_ box: TextBox) {
            self.box = box
            let characters = box.text.filter { $0.isLetter || $0.isNumber || "/|!*".contains($0) }
            let digits = String(characters.map { CardTextParser.lookalikes[$0] ?? $0 })
            self.digits = !digits.isEmpty && digits.allSatisfy { "0"..."9" ~= $0 } ? digits : nil
            realDigits = box.text.filter { "0"..."9" ~= $0 }.count
        }

        var count: Int { digits?.count ?? 0 }
    }

    /// Joins boxes that are next to each other, so a tilted card still gives one row.
    private static func rows(of boxes: [TextBox]) -> [[Piece]] {
        var rows: [[Piece]] = []
        for box in boxes.filter({ $0.height > 0 }).sorted(by: { $0.left < $1.left }) {
            let index = rows.firstIndex { row in
                let last = row[row.count - 1].box
                let overlap = min(last.bottom, box.bottom) - max(last.top, box.top)
                let smaller = min(last.height, box.height)
                // A logo can be as tall as several lines. It must not join the number and split it.
                let isSameSize = max(last.height, box.height) * 5 <= smaller * 9
                return isSameSize && overlap * 2 >= smaller && box.left - last.right <= smaller * 3
            }
            if let index { rows[index].append(Piece(box)) } else { rows.append([Piece(box)]) }
        }
        return rows
    }

    private static func readRow(_ row: [Piece]) -> [String] {
        row.split { $0.digits == nil }.flatMap { readRun(Array($0)) }
    }

    private static func readRun(_ run: [Piece]) -> [String] {
        let whole = join(run).flatMap { 14...19 ~= $0.count ? $0 : nil }
        // Something else can sit right next to the number, so look for the usual groups inside the run.
        let groups = run.indices.flatMap { start in
            usualGroups.compactMap { group -> String? in
                let part = Array(run[start...].prefix(group.count))
                return part.map(\.count) == group ? join(part) : nil
            }
        }
        // A long number can contain a shorter one that passes the check digit by chance.
        let all = [whole].compactMap { $0 } + groups
        if let longest = all.filter({ CardNumber($0) != nil }).max(by: { $0.count < $1.count }) { return [longest] }
        return groups.isEmpty ? [whole].compactMap { $0 } : groups
    }

    /// Some cards print the number as four short rows, or as two rows of two. Other text may stand beside it.
    /// Changing the order of the groups keeps the check digit right, so a sideways number must never be read as short rows.
    private static func readStacked(_ rows: [[Piece]]) -> [String] {
        let columns = rows.flatMap { $0 }.filter { $0.count == 4 && $0.box.right - $0.box.left > $0.box.height }.map { [$0] }
        let pairs = rows.flatMap { row in zip(row, row.dropFirst()).filter { $0.count == 4 && $1.count == 4 }.map { [$0, $1] } }
        return (stacks(columns, count: 4) + stacks(pairs, count: 2)).compactMap { join($0.flatMap { $0 }) }
    }

    /// Finds `count` lines that lie under each other with the same left edge and text size.
    private static func stacks(_ lines: [[Piece]], count: Int) -> [[[Piece]]] {
        lines.compactMap { first in
            var stack = [first]
            while stack.count < count {
                let upper = stack[stack.count - 1]
                guard let next = lines.filter({ isUnder(upper, $0) }).min(by: { $0[0].box.top < $1[0].box.top }) else { return nil }
                stack.append(next)
            }
            return stack
        }
    }

    private static func isUnder(_ upper: [Piece], _ lower: [Piece]) -> Bool {
        zip(upper, lower).allSatisfy { a, b in
            let height = min(a.box.height, b.box.height)
            let gap = b.box.top - a.box.bottom
            return max(a.box.height, b.box.height) * 2 <= height * 3 && gap >= -height / 2 && gap <= height * 2
                && b.box.top > a.box.top + height / 2 && abs(a.box.left - b.box.left) <= height
        }
    }

    /// Letters may stand in for a few digits, but most of the text has to be real digits.
    private static func join(_ pieces: [Piece]) -> String? {
        let digits = pieces.compactMap(\.digits).joined()
        return !digits.isEmpty && pieces.reduce(0) { $0 + $1.realDigits } * 10 >= digits.count * 6 ? digits : nil
    }

    private static let usualGroups = [[4, 4, 4, 4], [4, 6, 5], [4, 6, 4], [4, 4, 4, 4, 3]]
    private static let lookalikes: [Character: Character] = [
        "O": "0", "o": "0", "D": "0", "Q": "0", "U": "0", "I": "1", "l": "1", "i": "1", "|": "1", "!": "1",
        "Z": "2", "z": "2", "A": "4", "S": "5", "s": "5", "G": "6", "b": "6", "T": "7", "B": "8", "g": "9", "q": "9",
    ]
}
