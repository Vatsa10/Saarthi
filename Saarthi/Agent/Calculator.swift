import Foundation

/// Exact decimal arithmetic on + - * / and brackets, so that the model never adds up long lists in its head.
struct Calculator {
    struct Failure: Error { var message: String }
    private var rest: Substring
    private var numbers = 0, depth = 0

    static func run(_ s: String) throws -> (value: Decimal, numbers: Int) {
        var c = Calculator(rest: s.filter { !$0.isWhitespace && $0 != "," }[...])
        let v = try c.sum()
        guard c.rest.isEmpty else { throw Failure(message: "cannot read \"\(c.rest.prefix(20))\"; use only numbers, + - * / and brackets") }
        return (v, c.numbers)
    }

    private init(rest: Substring) { self.rest = rest }

    private mutating func take(_ set: String) -> Character? {
        guard let c = rest.first, set.contains(c) else { return nil }
        return rest.removeFirst()
    }

    private mutating func sum() throws -> Decimal {
        var v = try product()
        while let o = take("+-") { let n = try product(); v = o == "+" ? v + n : v - n }
        return v
    }

    private mutating func product() throws -> Decimal {
        var v = try factor()
        while let o = take("*/") {
            let n = try factor()
            guard o == "*" || n != 0 else { throw Failure(message: "division by zero") }
            v = o == "*" ? v * n : v / n
        }
        guard !v.isNaN else { throw Failure(message: "the result is too large") }
        return v
    }

    private mutating func factor() throws -> Decimal {
        if take("-") != nil { return -(try factor()) }
        if take("(") != nil {
            depth += 1
            guard depth < 50 else { throw Failure(message: "too many brackets") }
            let v = try sum()
            guard take(")") != nil else { throw Failure(message: "a bracket is not closed") }
            depth -= 1
            return v
        }
        let digits = rest.prefix { $0.isASCII && ($0.isNumber || $0 == ".") }
        guard !digits.isEmpty, digits.filter({ $0 == "." }).count < 2, digits != ".", let v = Decimal(string: String(digits), locale: Locale(identifier: "en_US_POSIX"))
        else { throw Failure(message: rest.isEmpty ? "the expression ends too early" : "cannot read \"\(rest.prefix(20))\"; use only numbers, + - * / and brackets") }
        rest = rest.dropFirst(digits.count)
        numbers += 1
        return v
    }
}
