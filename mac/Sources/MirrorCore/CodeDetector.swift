import Foundation

/// Finds a one-time sign-in code in a message, such as "123456 is your verification code".
public enum CodeDetector {
    private static let words = try! NSRegularExpression(
        pattern: #"\b(code|passcode|otp|one[- ]time|verification|verify|2fa|pin|security number|código|codigo|kod|codice)\b|コード|验证码|驗證碼|인증번호"#,
        options: [.caseInsensitive])
    /// "G-123456", "123 456", "123-456" or four to eight digits, never part of a longer number, an amount or a link.
    private static let codes = try! NSRegularExpression(
        pattern: #"(?<![\d$€£¥₹.,/+=#-])(?<!\d[ -])(?:G-(\d{6})|(\d{3})[ -](\d{3})|(\d{4,8}))(?![\d/=%]|[ -]\d|[.,:-]\d| ?(?:USD|EUR|GBP|minutes|mins?\b|hours))"#)

    public static func find(in text: String) -> String? {
        let all = NSRange(text.startIndex..., in: text)
        let hints = words.matches(in: text, range: all).map { $0.range }
        guard !hints.isEmpty else { return nil }
        // Several numbers can appear, for example the last digits of a card. The one nearest to the word wins.
        func distance(_ r: NSRange) -> Int {
            hints.map { h in h.location >= NSMaxRange(r) ? h.location - NSMaxRange(r) : max(0, r.location - NSMaxRange(h)) }.min() ?? .max
        }
        let best = codes.matches(in: text, range: all).filter { distance($0.range) <= 60 }.min { distance($0.range) < distance($1.range) }
        guard let m = best else { return nil }
        return (1..<m.numberOfRanges).compactMap { Range(m.range(at: $0), in: text).map { String(text[$0]) } }.joined()
    }
}
