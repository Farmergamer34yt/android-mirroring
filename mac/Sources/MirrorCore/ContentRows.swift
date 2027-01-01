import Foundation

/// Parses the output of `adb shell content query`.
public enum ContentRows {
    /// - Parameter columns: the projection, in order. Put free text last: the last column takes the rest of the
    ///   row, so commas and line breaks in it are kept.
    public static func parse(_ output: String, columns: [String]) -> [[String: String]] {
        split(output).map { row in
            var fields: [String: String] = [:]
            var rest = Substring(row)
            for (i, column) in columns.enumerated() {
                guard let start = rest.range(of: "\(column)=") else { break }
                rest = rest[start.upperBound...]
                var value = rest
                if i + 1 < columns.count, let end = rest.range(of: ", \(columns[i + 1])=") {
                    value = rest[..<end.lowerBound]
                    rest = rest[end.lowerBound...]
                }
                if value != "NULL" { fields[column] = String(value) }
            }
            return fields
        }
    }

    private static func split(_ output: String) -> [String] {
        var rows: [String] = []
        for line in output.components(separatedBy: "\n") {
            if line.hasPrefix("Row: "), line.dropFirst(5).first?.isNumber == true {
                rows.append(line)
            } else if !rows.isEmpty {
                rows[rows.count - 1] += "\n" + line
            }
        }
        return rows.map { $0.trimmingCharacters(in: .newlines) }
    }
}

public enum PhoneNumbers {
    /// Numbers are matched on their last ten digits, so +1 (415) 555-0100 and 4155550100 are one conversation.
    public static func key(_ raw: String) -> String {
        if raw.contains("@") || raw.contains(where: { $0.isLetter }) {
            return raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        }
        let digits = raw.filter { $0.isASCII && $0.isNumber }
        if digits.isEmpty { return raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        return String(digits.suffix(10))
    }

    public static func isDialable(_ raw: String) -> Bool {
        let digits = raw.filter { $0.isASCII && $0.isNumber }
        return digits.count >= 3 && !raw.contains(where: { $0.isLetter }) && !raw.contains("@")
    }

    public static func format(_ raw: String) -> String {
        let digits = raw.filter { $0.isASCII && $0.isNumber }
        let national: Substring
        let prefix: String
        if digits.count == 10, !raw.hasPrefix("+") { national = digits[...]; prefix = "" }
        else if digits.count == 11, digits.hasPrefix("1") { national = digits.dropFirst(); prefix = "+1 " }
        else { return raw }
        return "\(prefix)(\(national.prefix(3))) \(national.dropFirst(3).prefix(3))-\(national.suffix(4))"
    }
}

/// A hash that is the same on every launch, unlike `hashValue`.
public func stableHash(_ s: String) -> UInt64 {
    s.utf8.reduce(0xcbf29ce484222325) { ($0 ^ UInt64($1)) &* 0x100000001b3 }
}
