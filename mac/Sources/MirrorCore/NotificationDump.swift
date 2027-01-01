import Foundation

/// A notification read from `dumpsys notification`, used when the Connector app isn't installed.
public struct DumpedNotification: Equatable {
    public var key = ""
    public var package = ""
    public var title = ""
    public var body = ""
    public var category = ""
    /// nil when the dump carries no timestamp.
    public var postTime: Date?
    public init() {}
}

public enum NotificationDump {
    private static let ignoredPackages: Set<String> = [
        "android", "com.android.systemui", "com.android.networkstack", "com.android.shell",
        "com.android.nfc", "com.android.bluetooth"
    ]

    private struct Record {
        var package = "", key = "", title = "", text = "", bigText = "", subText = "", ticker = ""
        var lastLine = "", conversation = "", messageText = "", messageSender = "", category = ""
        var updated: Double = 0, created: Double = 0
        var foregroundService = false, groupSummary = false
    }

    public static func parse(_ dump: String) -> [DumpedNotification] {
        guard !dump.isEmpty else { return [] }
        let lines = dump.components(separatedBy: .newlines)
        var result: [DumpedNotification] = []
        var seen = Set<String>()
        var record: Record?

        func flush() {
            guard let r = record else { return }
            record = nil
            guard !r.package.isEmpty, !ignoredPackages.contains(r.package) else { return }
            if r.groupSummary && r.lastLine.isEmpty { return }
            if r.foregroundService && !["call", "msg", "navigation"].contains(r.category) { return }

            var n = DumpedNotification()
            n.package = r.package
            n.category = r.category
            if !r.conversation.isEmpty && !r.messageSender.isEmpty && r.conversation != r.messageSender {
                n.title = "\(r.conversation) • \(r.messageSender)"
            } else {
                n.title = [r.title, r.messageSender].first { !$0.isEmpty } ?? ""
            }
            n.body = [r.messageText, r.bigText, r.text, r.lastLine, r.subText, r.ticker].first { !$0.isEmpty } ?? ""
            guard !n.title.isEmpty || !n.body.isEmpty else { return }
            n.key = r.key.isEmpty ? "\(r.package)|\(n.title)|\(n.body)" : r.key
            guard seen.insert(n.key).inserted else { return }
            let ms = r.updated > 0 ? r.updated : r.created
            if ms > 1_000_000_000_000 { n.postTime = Date(timeIntervalSince1970: ms / 1000) }
            result.append(n)
        }

        var i = 0
        while i < lines.count {
            let line = lines[i].trimmingCharacters(in: .whitespaces)
            i += 1
            if line.hasPrefix("NotificationRecord(") {
                flush()
                var r = Record()
                r.package = token(in: line, after: "pkg=") ?? ""
                r.key = key(in: line)
                record = r
                continue
            }
            guard record != nil else { continue }
            if line.hasPrefix("mArchive") || line.hasPrefix("Notification History")
                || line.hasPrefix("Zen Mode") || line.hasPrefix("Snoozed notifications") {
                break
            }

            func value(_ prefix: String) -> String? {
                guard line.hasPrefix(prefix) else { return nil }
                var raw = String(line.dropFirst(prefix.count))
                // A text with line breaks spans several lines of the dump and ends at the closing parenthesis.
                if raw.contains("("), !raw.hasSuffix(")"), isTyped(raw) {
                    var consumed = 0
                    while i < lines.count, consumed < 60, !raw.hasSuffix(")") {
                        raw += "\n" + lines[i].trimmingCharacters(in: .whitespaces)
                        i += 1
                        consumed += 1
                    }
                }
                return unwrap(raw)
            }

            if line.hasPrefix("flags=0x") {
                let hex = line.dropFirst("flags=0x".count).prefix { $0.isHexDigit }
                if let flags = UInt32(hex, radix: 16) {
                    record!.foregroundService = flags & 0x40 != 0
                    record!.groupSummary = flags & 0x200 != 0
                }
            } else if line.hasPrefix("category=") {
                let c = line.dropFirst("category=".count).prefix { !$0.isWhitespace }
                record!.category = c == "null" ? "" : String(c)
            } else if let ms = millis(line, "mUpdateTimeMs=") {
                record!.updated = ms
            } else if let ms = millis(line, "mCreationTimeMs=") ?? millis(line, "postTime=") {
                record!.created = ms
            } else if let v = value("tickerText=") { record!.ticker = v
            } else if let v = value("android.title=") { record!.title = v
            } else if let v = value("android.text=") { record!.text = v
            } else if let v = value("android.bigText=") { record!.bigText = v
            } else if let v = value("android.subText=") { record!.subText = v
            } else if let v = value("android.conversationTitle=") { record!.conversation = v
            } else if let v = value("android.textLines=") {
                let list = v.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
                record!.lastLine = list.components(separatedBy: ", ").last?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            } else if line.hasPrefix("android.messages=") {
                record!.messageText = lastField("text=", in: line)
                let sender = lastField("sender=", in: line)
                record!.messageSender = sender.isEmpty ? lastField("name=", in: line) : sender
            }
        }
        flush()
        return result.sorted { ($0.postTime ?? .distantPast) > ($1.postTime ?? .distantPast) }
    }

    private static func millis(_ line: String, _ prefix: String) -> Double? {
        guard line.hasPrefix(prefix) else { return nil }
        return Double(line.dropFirst(prefix.count).prefix { $0.isNumber })
    }

    private static func lastField(_ name: String, in line: String) -> String {
        guard let r = line.range(of: name, options: .backwards) else { return "" }
        let v = line[r.upperBound...].prefix { !",}]".contains($0) }.trimmingCharacters(in: .whitespacesAndNewlines)
        return v.contains("<redacted>") ? "" : v
    }

    private static func token(in line: String, after prefix: String) -> String? {
        guard let r = line.range(of: prefix) else { return nil }
        return String(line[r.upperBound...].prefix { $0 != " " && $0 != ")" })
    }

    /// Keys look like `0|com.app|12|a tag with spaces|10234`, and are followed by `: Notification(`.
    private static func key(in line: String) -> String {
        guard let r = line.range(of: "key=") else { return "" }
        let rest = line[r.upperBound...]
        if let end = rest.range(of: ": Notification(") { return String(rest[..<end.lowerBound]) }
        return (token(in: line, after: "key=") ?? "").trimmingCharacters(in: CharacterSet(charactersIn: ":"))
    }

    private static func isTyped(_ raw: String) -> Bool {
        raw.hasPrefix("String") || raw.hasPrefix("Spann") || raw.hasPrefix("CharSequence")
    }

    /// `String (Hello)`, `String [length=5] (Hello)` and `CharSequence[] ([a, b])` to their contents.
    private static func unwrap(_ raw: String) -> String {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty || s == "null" || s.contains("<redacted>") { return "" }
        guard isTyped(s) else { return s }
        guard let open = s.firstIndex(of: "("), s.hasSuffix(")") else { return "" }
        return String(s[s.index(after: open)..<s.index(before: s.endIndex)]).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
