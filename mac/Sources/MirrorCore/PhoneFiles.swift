import Foundation

public struct PhoneFile: Equatable {
    public let name: String
    public let isFolder: Bool
    public let size: Int64
    public let modified: Date
    public init(name: String, isFolder: Bool, size: Int64, modified: Date) {
        self.name = name; self.isFolder = isFolder; self.size = size; self.modified = modified
    }
}

/// Shell commands and parsing for the phone's shared storage. Every path is kept inside `root`.
public enum PhoneFiles {
    public static let root = "/sdcard"

    /// nil unless the path is inside the phone's shared storage.
    public static func checked(_ path: String) -> String? {
        let parts = path.components(separatedBy: "/").filter { !$0.isEmpty && $0 != "." }
        guard path.hasPrefix("/"), parts.first == "sdcard", !parts.contains(".."),
              !path.unicodeScalars.contains(where: { $0.value == 0 || $0.value == 10 || $0.value == 13 }) else { return nil }
        return "/" + parts.joined(separator: "/")
    }

    public static func join(_ folder: String, _ name: String) -> String? {
        guard !name.isEmpty, name != ".", name != "..", !name.contains("/") else { return nil }
        return checked(folder + "/" + name)
    }

    public static func parent(_ path: String) -> String {
        guard let p = checked(path), p != root, let slash = p.lastIndex(of: "/") else { return root }
        return String(p[..<slash])
    }

    /// The trailing slash follows /sdcard, which is a link on the phone.
    public static func listCommand(_ path: String) -> String {
        "find \(shellQuote(path + "/")) -mindepth 1 -maxdepth 1 -exec stat -c '%f|%s|%Y|%n' {} +"
    }

    /// Folders first, then by name as the Finder sorts it. Hidden files are left out.
    public static func parse(_ output: String) -> [PhoneFile] {
        let list = output.components(separatedBy: "\n").compactMap { line -> PhoneFile? in
            let f = line.split(separator: "|", maxSplits: 3, omittingEmptySubsequences: false)
            guard f.count == 4, let mode = UInt32(f[0], radix: 16), let size = Int64(f[1]), let time = TimeInterval(f[2]) else { return nil }
            let full = f[3].hasSuffix("\r") ? f[3].dropLast() : f[3]
            let name = full.split(separator: "/").last.map(String.init) ?? ""
            guard !name.isEmpty, !name.hasPrefix(".") else { return nil }
            return PhoneFile(name: name, isFolder: mode & 0xF000 == 0x4000, size: size, modified: Date(timeIntervalSince1970: time))
        }
        return list.sorted {
            if $0.isFolder != $1.isFolder { return $0.isFolder }
            return $0.name.compare($1.name, options: [.caseInsensitive, .numeric]) == .orderedAscending
        }
    }

    /// Prints a path that isn't taken yet: "a.jpg", then "a 2.jpg".
    public static func freePathCommand(folder: String, name: String) -> String {
        let dot = name.lastIndex(of: ".").flatMap { $0 == name.startIndex ? nil : $0 }
        let base = dot.map { String(name[..<$0]) } ?? name
        let ext = dot.map { String(name[$0...]) } ?? ""
        return "d=\(shellQuote(folder + "/")); b=\(shellQuote(base)); e=\(shellQuote(ext)); p=\"$d$b$e\"; n=2; "
            + "while [ -e \"$p\" ]; do p=\"$d$b $n$e\"; n=$((n+1)); done; printf %s \"$p\""
    }

    /// nil for the storage itself and its top-level folders, such as DCIM, which are never deleted whole.
    public static func deleteCommand(_ path: String) -> String? {
        guard let p = checked(path), p.components(separatedBy: "/").count >= 4 else { return nil }
        return "rm -rf -- \(shellQuote(p))"
    }
}

/// A few facts about the phone, read with one command.
public struct PhoneDetails: Equatable {
    public var android = "", model = "", patch = ""
    public var storageUsed: Int64 = 0, storageTotal: Int64 = 0
    public var memoryFree: Int64 = 0, memoryTotal: Int64 = 0
    public var batteryCelsius: Double?

    public static let command = "echo \"android=$(getprop ro.build.version.release)\"; "
        + "echo \"maker=$(getprop ro.product.manufacturer)\"; echo \"model=$(getprop ro.product.model)\"; "
        + "echo \"patch=$(getprop ro.build.version.security_patch)\"; grep -E 'MemTotal|MemAvailable' /proc/meminfo; "
        + "dumpsys battery | grep temperature; df -k /data | tail -n 1 | sed 's/^/df=/'"

    public init(_ output: String) {
        var maker = ""
        for line in output.components(separatedBy: .newlines).map({ $0.trimmingCharacters(in: .whitespaces) }) {
            func value(_ prefix: String) -> String? {
                line.hasPrefix(prefix) ? line.dropFirst(prefix.count).trimmingCharacters(in: .whitespaces) : nil
            }
            func kilobytes(_ s: String) -> Int64 { (Int64(s.prefix(while: { $0.isNumber })) ?? 0) * 1024 }
            if let v = value("android=") { android = v }
            if let v = value("maker=") { maker = v }
            if let v = value("model=") { model = v }
            if let v = value("patch=") { patch = v }
            if let v = value("MemTotal:") { memoryTotal = kilobytes(v) }
            if let v = value("MemAvailable:") { memoryFree = kilobytes(v) }
            if let v = value("temperature:"), let tenths = Double(v) { batteryCelsius = tenths / 10 }
            if let v = value("df=") {
                let f = v.split(separator: " ").compactMap { Int64($0) }
                if f.count >= 3 { storageTotal = f[0] * 1024; storageUsed = f[1] * 1024 }
            }
        }
        if !maker.isEmpty, !model.lowercased().hasPrefix(maker.lowercased()) { model = maker.prefix(1).uppercased() + maker.dropFirst() + " " + model }
    }
}

/// Decides when a falling battery is worth a warning: once at 20% and once at 10%, until it's charged again.
public struct BatteryWatch {
    private var warned = 101
    public init() {}
    public mutating func warning(for state: BatteryState) -> Int? {
        if state.charging || state.percent > 25 { warned = 101; return nil }
        guard let level = [10, 20].first(where: { state.percent <= $0 }), level < warned else { return nil }
        warned = level
        return state.percent
    }
}
