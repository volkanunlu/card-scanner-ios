public enum CardNetwork: String, Sendable {
    case visa = "Visa", mastercard = "Mastercard", americanExpress = "American Express", troy = "Troy"
    case discover = "Discover", dinersClub = "Diners Club", jcb = "JCB", unionPay = "UnionPay", maestro = "Maestro", mir = "Mir"
}

/// A card number that has the right length for its network and a correct check digit.
///
/// Its description shows only the last four digits, so that the number does not end up in a log by accident.
public struct CardNumber: Hashable, Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// All digits, without spaces.
    public let digits: String
    public let network: CardNetwork

    /// Fails if `text` is not a valid card number. Spaces and dashes are ignored.
    public init?(_ text: String) {
        let digits = text.filter { $0 != " " && $0 != "-" }
        let values = digits.utf8.map { Int($0) - 48 }
        guard values.allSatisfy({ 0...9 ~= $0 }), let network = Self.network(of: values), Self.hasValidCheckDigit(values)
        else { return nil }
        self.digits = digits
        self.network = network
    }

    public var lastFour: String { String(digits.suffix(4)) }

    /// The number grouped as it is printed on the card, such as `4242 4242 4242 4242`.
    public var formatted: String {
        var groups = [4, 6, 5]
        if !(14...15 ~= digits.count) { groups = Array(repeating: 4, count: (digits.count + 3) / 4) }
        var rest = Substring(digits)
        return groups.map { size in
            defer { rest = rest.dropFirst(size) }
            return String(rest.prefix(size))
        }.joined(separator: " ")
    }

    public var description: String { "CardNumber(\(network.rawValue), ending in \(lastFour))" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: ["lastFour": lastFour]) }

    private static func network(of digits: [Int]) -> CardNetwork? {
        guard 12...19 ~= digits.count else { return nil }
        func prefix(_ length: Int) -> Int { digits.prefix(length).reduce(0) { $0 * 10 + $1 } }
        let (two, three, four) = (prefix(2), prefix(3), prefix(4))
        let network: CardNetwork
        let lengths: ClosedRange<Int>
        switch true {
        case four == 9792: (network, lengths) = (.troy, 16...16)
        case 2200...2204 ~= four: (network, lengths) = (.mir, 16...19)
        case digits[0] == 4: (network, lengths) = (.visa, 13...19)
        case 51...55 ~= two, 2221...2720 ~= four: (network, lengths) = (.mastercard, 16...16)
        case two == 34, two == 37: (network, lengths) = (.americanExpress, 15...15)
        case four == 6011, 644...649 ~= three, two == 65: (network, lengths) = (.discover, 16...19)
        case 3528...3589 ~= four: (network, lengths) = (.jcb, 16...19)
        case 300...305 ~= three, [36, 38, 39].contains(two): (network, lengths) = (.dinersClub, 14...19)
        case two == 62: (network, lengths) = (.unionPay, 16...19)
        case two == 50, 56...58 ~= two, two == 63, two == 67: (network, lengths) = (.maestro, 12...19)
        default: return nil
        }
        if network == .visa && ![13, 16, 19].contains(digits.count) { return nil }
        return lengths ~= digits.count ? network : nil
    }

    /// The Luhn check. It catches every single wrong digit, but about one random number in ten passes.
    private static func hasValidCheckDigit(_ digits: [Int]) -> Bool {
        let sum = digits.reversed().enumerated().reduce(0) { sum, item in
            let doubled = item.element * (1 + item.offset % 2)
            return sum + (doubled > 9 ? doubled - 9 : doubled)
        }
        return sum % 10 == 0
    }
}
