import Foundation

public struct AndroidDevice: Equatable {
    public let serial: String
    public let model: String
    public let isWireless: Bool
    /// The phone's own serial number. The same phone on USB and Wi-Fi has two transports but one hardware ID.
    public var hardwareID: String?

    public init(serial: String, model: String, isWireless: Bool, hardwareID: String? = nil) {
        self.serial = serial
        self.model = model
        self.isWireless = isWireless
        self.hardwareID = hardwareID
    }

    public func isSamePhone(as other: AndroidDevice) -> Bool {
        if serial == other.serial { return true }
        guard let a = hardwareID, let b = other.hardwareID, !a.isEmpty else { return false }
        return a == b
    }
}

public struct DeviceScanResult: Equatable {
    public let ready: [AndroidDevice]
    public let unauthorizedCount: Int
    public init(ready: [AndroidDevice], unauthorizedCount: Int) {
        self.ready = ready
        self.unauthorizedCount = unauthorizedCount
    }
}

public struct MDNSServiceEntry: Equatable {
    public let instanceName: String
    public let serviceType: String
    public let address: String
    public init(instanceName: String, serviceType: String, address: String) {
        self.instanceName = instanceName
        self.serviceType = serviceType
        self.address = address
    }
    public var ip: String { address.components(separatedBy: ":").first ?? address }
}

public struct BatteryState: Equatable {
    public let percent: Int
    public let charging: Bool
    public init(percent: Int, charging: Bool) {
        self.percent = percent
        self.charging = charging
    }
}

public enum DeviceParsing {
    public static func devices(_ output: String) -> DeviceScanResult {
        var devices: [AndroidDevice] = []
        var unauthorized = 0
        for line in output.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("List of devices") || trimmed.hasPrefix("*") { continue }
            let parts = trimmed.components(separatedBy: .whitespaces).filter { !$0.isEmpty }
            guard parts.count >= 2 else { continue }
            if parts[1] == "unauthorized" { unauthorized += 1; continue }
            guard parts[1] == "device" else { continue }
            let serial = parts[0]
            let model = parts.first { $0.hasPrefix("model:") }
                .map { $0.dropFirst("model:".count).replacingOccurrences(of: "_", with: " ") } ?? serial
            let wireless = serial.contains(":") || serial.contains("_adb-tls-connect")
            devices.append(AndroidDevice(serial: serial, model: model, isWireless: wireless))
        }
        return DeviceScanResult(ready: devices, unauthorizedCount: unauthorized)
    }

    public static func mdnsServices(_ output: String) -> [MDNSServiceEntry] {
        output.components(separatedBy: .newlines).compactMap { line in
            if line.hasPrefix("List of") { return nil }
            let parts = line.components(separatedBy: .whitespaces).filter { !$0.isEmpty }
            guard parts.count >= 3, parts[2].contains(":") else { return nil }
            return MDNSServiceEntry(instanceName: parts[0], serviceType: parts[1], address: parts[2])
        }
    }

    public static func battery(_ output: String) -> BatteryState? {
        var level: Int?
        var status = 0
        for line in output.components(separatedBy: .newlines) {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("level:") { level = Int(t.dropFirst(6).trimmingCharacters(in: .whitespaces)) }
            if t.hasPrefix("status:") { status = Int(t.dropFirst(7).trimmingCharacters(in: .whitespaces)) ?? 0 }
        }
        return level.map { BatteryState(percent: $0, charging: status == 2 || status == 5) }
    }

    /// The phone's LAN address from `ip route`, preferring the Wi-Fi interface over VPN or mobile data.
    public static func lanAddress(_ output: String) -> String? {
        var fallback: String?
        for line in output.components(separatedBy: .newlines) {
            let tokens = line.components(separatedBy: .whitespaces).filter { !$0.isEmpty }
            guard let i = tokens.firstIndex(of: "src"), i + 1 < tokens.count else { continue }
            let ip = tokens[i + 1]
            guard ip.contains("."), !ip.hasPrefix("127.") else { continue }
            if tokens.contains(where: { $0.hasPrefix("wlan") }) { return ip }
            if fallback == nil { fallback = ip }
        }
        return fallback
    }

    /// `pm list packages` output to package names.
    public static func packages(_ output: String) -> [String] {
        output.components(separatedBy: .newlines).compactMap {
            let t = $0.trimmingCharacters(in: .whitespacesAndNewlines)
            return t.hasPrefix("package:") ? String(t.dropFirst("package:".count)) : nil
        }
    }

    /// Whether a `service call` reply parcel reports success.
    ///
    /// The reply is a hex dump such as `Result: Parcel(00000000    '....')`. Its first word is the binder
    /// exception code, and 0 means none. Looking for "00000000" anywhere is wrong: a failure dump
    /// contains it too, as the `0x00000000:` offset label.
    public static func parcelSucceeded(_ output: String) -> Bool {
        guard let r = output.range(of: "Parcel(") else { return false }
        var words = output[r.upperBound...].split(whereSeparator: { $0.isWhitespace || $0 == ")" }).map(String.init)
        if let first = words.first, first.hasPrefix("0x"), first.hasSuffix(":") { words.removeFirst() }
        return words.first == "00000000"
    }
}
