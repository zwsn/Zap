import Foundation

public nonisolated struct MathEvaluation: Equatable, Sendable {
    public let expression: String
    public let value: Decimal
    public let formattedResult: String
    public let copyText: String
}

/// Safe, zero-crash Decimal recursive-descent arithmetic evaluator.
public nonisolated enum MathEvaluator {
    private enum Token: Equatable {
        case number(Decimal)
        case plus
        case minus
        case multiply
        case divide
        case percent
        case leftParen
        case rightParen
    }

    public static func evaluate(_ rawInput: String) -> MathEvaluation? {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 200 else { return nil }

        // Normalize common full-width / unicode math symbols
        let normalized = trimmed
            .replacingOccurrences(of: "×", with: "*")
            .replacingOccurrences(of: "÷", with: "/")
            .replacingOccurrences(of: "（", with: "(")
            .replacingOccurrences(of: "）", with: ")")
            .replacingOccurrences(of: "＋", with: "+")
            .replacingOccurrences(of: "－", with: "-")

        guard let (tokens, hasOperator) = tokenize(normalized), hasOperator else {
            return nil
        }

        var parser = Parser(tokens: tokens)
        guard let result = parser.parseExpression(), parser.isAtEnd else {
            return nil
        }
        guard !result.isNaN else { return nil }

        let formatted = formatDecimal(result)
        let displayExpr = normalized
            .replacingOccurrences(of: "*", with: "×")
            .replacingOccurrences(of: "/", with: "÷")
        let copyText = "\(displayExpr) = \(formatted)"

        return MathEvaluation(
            expression: displayExpr,
            value: result,
            formattedResult: formatted,
            copyText: copyText
        )
    }

    private static func tokenize(_ input: String) -> ([Token], Bool)? {
        var tokens: [Token] = []
        var hasOperator = false
        let chars = Array(input)
        var i = 0

        while i < chars.count {
            let ch = chars[i]
            if ch.isWhitespace {
                i += 1
                continue
            }

            if ch.isNumber || ch == "." {
                var numStr = ""
                var hasDot = false
                while i < chars.count {
                    let c = chars[i]
                    if c.isNumber {
                        numStr.append(c)
                        i += 1
                    } else if c == "." && !hasDot {
                        hasDot = true
                        numStr.append(c)
                        i += 1
                    } else if c == "," && !hasDot && !numStr.isEmpty {
                        // Allow thousands separators like 1,000
                        i += 1
                    } else {
                        break
                    }
                }
                guard numStr != ".", let decimal = Decimal(string: numStr, locale: Locale(identifier: "en_US_POSIX")) else {
                    return nil
                }
                tokens.append(.number(decimal))
                continue
            }

            switch ch {
            case "+":
                tokens.append(.plus)
                hasOperator = true
            case "-":
                tokens.append(.minus)
                hasOperator = true
            case "*":
                tokens.append(.multiply)
                hasOperator = true
            case "/":
                tokens.append(.divide)
                hasOperator = true
            case "%":
                tokens.append(.percent)
                hasOperator = true
            case "(":
                tokens.append(.leftParen)
            case ")":
                tokens.append(.rightParen)
            default:
                return nil
            }
            i += 1
        }

        return tokens.isEmpty ? nil : (tokens, hasOperator)
    }

    private struct Parser {
        let tokens: [Token]
        var index: Int = 0

        var isAtEnd: Bool { index >= tokens.count }

        private var current: Token? {
            index < tokens.count ? tokens[index] : nil
        }

        mutating func parseExpression() -> Decimal? {
            guard var left = parseTerm() else { return nil }
            while let token = current {
                switch token {
                case .plus:
                    index += 1
                    guard let right = parseTerm() else { return nil }
                    left += right
                case .minus:
                    index += 1
                    guard let right = parseTerm() else { return nil }
                    left -= right
                default:
                    return left
                }
            }
            return left
        }

        private mutating func parseTerm() -> Decimal? {
            guard var left = parseUnary() else { return nil }
            while let token = current {
                switch token {
                case .multiply:
                    index += 1
                    guard let right = parseUnary() else { return nil }
                    left *= right
                case .divide:
                    index += 1
                    guard let right = parseUnary(), right != 0 else { return nil }
                    left /= right
                default:
                    return left
                }
            }
            return left
        }

        private mutating func parseUnary() -> Decimal? {
            if let token = current {
                switch token {
                case .plus:
                    index += 1
                    return parseUnary()
                case .minus:
                    index += 1
                    guard let val = parseUnary() else { return nil }
                    return -val
                default:
                    break
                }
            }
            return parsePostfix()
        }

        private mutating func parsePostfix() -> Decimal? {
            guard var value = parsePrimary() else { return nil }
            while current == .percent {
                index += 1
                value /= 100
            }
            return value
        }

        private mutating func parsePrimary() -> Decimal? {
            guard let token = current else { return nil }
            switch token {
            case .number(let num):
                index += 1
                return num
            case .leftParen:
                index += 1
                guard let inner = parseExpression(), current == .rightParen else { return nil }
                index += 1
                return inner
            default:
                return nil
            }
        }
    }

    public static func formatDecimal(_ value: Decimal) -> String {
        var rounded = Decimal()
        var mutableValue = value
        NSDecimalRound(&rounded, &mutableValue, 8, .plain)

        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = false
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = 8
        return formatter.string(from: rounded as NSDecimalNumber) ?? "\(rounded)"
    }
}
