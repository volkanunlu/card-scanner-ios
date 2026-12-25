/// Combines the readings of several camera frames and decides when a number is certain enough.
///
/// A number is accepted when enough frames agree on it. If no single frame is read without a mistake,
/// the frames vote on every digit and the result has to pass the check digit.
public struct CardScanSession {
    private var matches: [CardNumber: Int] = [:]
    private var recent: [[Character]] = []
    private let requiredMatches: Int

    public init(requiredMatches: Int = 3) {
        precondition(requiredMatches > 0)
        self.requiredMatches = requiredMatches
    }

    /// Adds what one frame showed. Returns the number once it is certain, or nil to keep scanning.
    public mutating func add(_ readings: [CardReading]) -> CardNumber? {
        let valid = Set(readings.compactMap(\.number))
        // Two numbers in one frame: there is no way to tell which one the user wants.
        if valid.count > 1 { return nil }
        if let number = valid.first { matches[number, default: 0] += 1 }
        if let digits = valid.first?.digits ?? (readings.count == 1 ? readings[0].digits : nil) {
            recent.append(Array(digits))
            if recent.count > 20 { recent.removeFirst() }
        }
        return mostSeen() ?? vote()
    }

    private func mostSeen() -> CardNumber? {
        let ranked = matches.sorted { $0.value > $1.value }
        guard let best = ranked.first, best.value >= requiredMatches else { return nil }
        return best.value > (ranked.dropFirst().first?.value ?? 0) * 2 ? best.key : nil
    }

    private func vote() -> CardNumber? {
        guard let same = Dictionary(grouping: recent, by: \.count).values.max(by: { $0.count < $1.count }),
              same.count >= 6, same.count * 4 >= recent.count * 3 else { return nil }
        var digits: [Character] = []
        for place in same[0].indices {
            let votes = Dictionary(grouping: same, by: { $0[place] }).mapValues(\.count)
            guard let best = votes.max(by: { $0.value < $1.value }), best.value * 3 >= same.count * 2 else { return nil }
            digits.append(best.key)
        }
        return CardNumber(String(digits))
    }
}
