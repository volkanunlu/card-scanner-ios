/// Combines `RaisedDigits` of several frames. A single frame is often wrong in a digit or two.
///
/// It returns a number only if it passes the check digit and is clearly more likely than every other valid number.
public struct RaisedDigitSession {
    private static let window = 10, minFrames = 6, minLead: Float = 1.2
    private var frames: [RaisedDigits] = []

    public init() {}

    public mutating func add(_ digits: RaisedDigits) -> CardNumber? {
        frames.append(digits)
        if frames.count > Self.window { frames.removeFirst() }
        guard frames.count >= Self.minFrames else { return nil }

        let mean = (0..<16).map { place in
            (0..<10).map { digit in frames.reduce(0) { $0 + $1.scores[place][digit] } / Float(frames.count) }
        }
        let likely = mean.map { scores in scores.indices.max { scores[$0] < scores[$1] }! }
        let options = Self.mostLikelyValid(mean)
        guard options.count == 2, options[0].score - options[1].score >= Self.minLead,
              zip(options[0].digits, likely).filter({ $0 != $1 }).count <= 1 else { return nil }
        return CardNumber(options[0].digits.map(String.init).joined())
    }

    /// The two best numbers that pass the check digit, without trying all of them.
    private static func mostLikelyValid(_ scores: [[Float]]) -> [(digits: [Int], score: Float)] {
        // The two best beginnings for every value that the check sum can have so far.
        var states = [[(digits: [Int], score: Float)]](repeating: [], count: 10)
        states[0] = [([], 0)]
        for place in scores.indices {
            var next = [[(digits: [Int], score: Float)]](repeating: [], count: 10)
            for (sum, options) in states.enumerated() {
                for option in options {
                    for digit in 0..<10 {
                        let value = place % 2 == 0 ? digit * 2 / 10 + digit * 2 % 10 : digit
                        next[(sum + value) % 10].append((option.digits + [digit], option.score + scores[place][digit]))
                    }
                }
            }
            states = next.map { Array($0.sorted { $0.score > $1.score }.prefix(2)) }
        }
        return states[0]
    }
}
