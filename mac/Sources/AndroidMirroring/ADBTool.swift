import Cocoa
import MirrorCore

struct MessagingPlatform: Equatable {
    let id: String
    let name: String
    let packageName: String?
}

struct PhoneApp: Equatable {
    let packageName: String
    let name: String
}

/// Runs the adb that ships inside the app. Every method blocks unless it takes a completion handler.
final class ADBTool {
    static let shared = ADBTool()
    let adbPath: String
    let serverPath: String
    let connectorAPK: String

    static let messagingCatalog: [MessagingPlatform] = [
        ("gmessages", "Messages", "com.google.android.apps.messaging"),
        ("smessages", "Messages", "com.samsung.android.messaging"),
        ("whatsapp", "WhatsApp", "com.whatsapp"),
        ("discord", "Discord", "com.discord"),
        ("instagram", "Instagram", "com.instagram.android"),
        ("snapchat", "Snapchat", "com.snapchat.android"),
        ("telegram", "Telegram", "org.telegram.messenger"),
        ("signal", "Signal", "org.thoughtcrime.securesms"),
        ("messenger", "Messenger", "com.facebook.orca"),
        ("slack", "Slack", "com.Slack"),
        ("wechat", "WeChat", "com.tencent.mm"),
        ("kakaotalk", "KakaoTalk", "com.kakao.talk"),
        ("x", "X", "com.twitter.android"),
        ("gmail", "Gmail", "com.google.android.gm"),
        ("phone", "Phone", "com.google.android.dialer")
    ].map { MessagingPlatform(id: $0.0, name: $0.1, packageName: $0.2) }

    private init() {
        let bundle = Bundle.main
        let bundled = bundle.bundleURL.appendingPathComponent("Contents/Helpers/adb").path
        let candidates = [
            bundled, "/opt/homebrew/bin/adb", "/usr/local/bin/adb",
            NSHomeDirectory() + "/Library/Android/sdk/platform-tools/adb"
        ]
        adbPath = candidates.first { FileManager.default.isExecutableFile(atPath: $0) } ?? ""
        serverPath = bundle.path(forResource: "scrcpy-server", ofType: nil) ?? ""
        connectorAPK = bundle.path(forResource: "Connector", ofType: "apk") ?? ""
    }

    @discardableResult
    func run(_ args: [String], timeout: TimeInterval? = 12) -> CommandResult {
        ProcessRunner.run(adbPath, args, timeout: timeout)
    }

    @discardableResult
    func shell(_ serial: String, _ command: String, timeout: TimeInterval? = 8) -> CommandResult {
        run(["-s", serial, "shell", command], timeout: timeout)
    }

    private func background<T>(_ work: @escaping () -> T, _ completion: @escaping (T) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let result = work()
            DispatchQueue.main.async { completion(result) }
        }
    }

    // MARK: Devices

    /// nil when adb itself didn't answer, which doesn't mean that the phone has gone.
    func scanDevices() -> DeviceScanResult? {
        let r = run(["devices", "-l"], timeout: 6)
        return r.ok ? DeviceParsing.devices(r.out) : nil
    }

    func hardwareID(serial: String) -> String? {
        let r = shell(serial, "getprop ro.serialno", timeout: 4)
        let id = r.out.trimmingCharacters(in: .whitespacesAndNewlines)
        return r.ok && !id.isEmpty ? id : nil
    }

    func listMDNSServices() -> [MDNSServiceEntry] {
        let r = run(["mdns", "services"], timeout: 4)
        return r.ok ? DeviceParsing.mdnsServices(r.out) : []
    }

    /// adb exits with 0 even when connecting fails, so the text decides.
    func connect(_ address: String, timeout: TimeInterval = 8) -> (ok: Bool, message: String) {
        let r = run(["connect", address], timeout: timeout)
        let text = r.combined
        return (r.ok && text.contains("connected to"), text)
    }

    func disconnectWireless(serial: String) {
        DispatchQueue.global(qos: .utility).async { self.run(["disconnect", serial], timeout: 4) }
    }

    func battery(serial: String) -> BatteryState? {
        let r = shell(serial, "dumpsys battery", timeout: 4)
        return r.ok ? DeviceParsing.battery(r.out) : nil
    }

    func deviceIP(serial: String) -> String? {
        let r = shell(serial, "ip route", timeout: 4)
        return r.ok ? DeviceParsing.lanAddress(r.out) : nil
    }

    /// Forwards a free local port to a socket on the phone and returns the port.
    func forward(serial: String, to remote: String) -> UInt16? {
        let r = run(["-s", serial, "forward", "tcp:0", remote], timeout: 5)
        return r.ok ? UInt16(r.out.trimmingCharacters(in: .whitespacesAndNewlines)) : nil
    }

    func removeForward(serial: String, port: UInt16) {
        DispatchQueue.global(qos: .utility).async {
            self.run(["-s", serial, "forward", "--remove", "tcp:\(port)"], timeout: 4)
        }
    }

    // MARK: Apps

    func detectMessagingApps(serial: String, completion: @escaping ([MessagingPlatform]) -> Void) {
        background({
            let installed = Set(DeviceParsing.packages(self.shell(serial, "pm list packages").out))
            var found = Self.messagingCatalog.filter { installed.contains($0.packageName ?? "") }
            if found.contains(where: { $0.id == "gmessages" }) { found.removeAll { $0.id == "smessages" } }
            return found
        }, completion)
    }

    /// Apps with a launcher icon, for when the Connector isn't there to supply their real names.
    func launchableApps(serial: String, completion: @escaping ([PhoneApp]) -> Void) {
        background({
            let r = self.shell(serial, "cmd package query-activities --brief -a android.intent.action.MAIN -c android.intent.category.LAUNCHER", timeout: 12)
            var seen = Set<String>()
            return r.out.components(separatedBy: .newlines).compactMap { line -> PhoneApp? in
                let t = line.trimmingCharacters(in: .whitespaces)
                guard t.contains("/"), !t.contains(" "), let package = t.components(separatedBy: "/").first,
                      seen.insert(package).inserted else { return nil }
                return PhoneApp(packageName: package, name: AppIconRenderer.shared.visual(for: package).displayName)
            }
        }, completion)
    }

    func launch(serial: String, packageName: String, completion: ((Bool) -> Void)? = nil) {
        background({
            let resolved = self.shell(serial, "cmd package resolve-activity --brief -a android.intent.action.MAIN -c android.intent.category.LAUNCHER \(shellQuote(packageName))", timeout: 5)
            guard let component = resolved.out.components(separatedBy: .newlines).reversed()
                .map({ $0.trimmingCharacters(in: .whitespacesAndNewlines) })
                .first(where: { $0.contains("/") && !$0.contains(" ") }) else { return false }
            let r = self.shell(serial, "am start -a android.intent.action.MAIN -c android.intent.category.LAUNCHER -f 0x10200000 -n \(shellQuote(component))", timeout: 6)
            return r.ok && !r.combined.contains("Error")
        }, { completion?($0) })
    }

    // MARK: Notifications, when there is no Connector

    func dumpNotifications(serial: String) -> String {
        let r = shell(serial, "dumpsys notification --noredact", timeout: 8)
        return r.ok ? r.out : ""
    }

    /// Without the Connector the shell can only snooze a notification, not clear it.
    func snoozeNotification(serial: String, key: String) {
        DispatchQueue.global(qos: .utility).async {
            self.shell(serial, "cmd notification snooze --for 86400000 \(shellQuote(key))", timeout: 5)
        }
    }

    // MARK: Files

    private func screenPNG(_ serial: String) -> Data? {
        let r = run(["-s", serial, "exec-out", "screencap", "-p"], timeout: 15)
        return r.ok && r.stdout.starts(with: [0x89, 0x50, 0x4E, 0x47]) ? r.stdout : nil
    }

    func captureScreen(serial: String, completion: @escaping (Data?) -> Void) { background({ self.screenPNG(serial) }, completion) }

    func takeScreenshot(serial: String, completion: @escaping (URL?) -> Void) {
        background({
            guard let png = self.screenPNG(serial),
                  let desktop = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first else { return nil }
            let df = DateFormatter()
            df.locale = Locale(identifier: "en_US_POSIX")
            df.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
            let url = SharedFile.uniqueURL(in: desktop, name: "Phone Screenshot \(df.string(from: Date())).png")
            return (try? png.write(to: url)) != nil ? url : nil
        }, completion)
    }

    /// Installs an APK, or copies any other file or folder to a folder on the phone. Large files take as long as they need.
    /// An existing file with the same name is never replaced: the new one gets a number.
    func send(serial: String, url: URL, to folder: String = "/sdcard/Download", completion: @escaping (Bool, String) -> Void) {
        background({ () -> (Bool, String) in
            let name = url.lastPathComponent
            if folder == "/sdcard/Download", url.pathExtension.lowercased() == "apk" {
                let r = self.run(["-s", serial, "install", "-r", url.path], timeout: nil)
                return r.ok && r.combined.contains("Success") ? (true, "Installed \(name)") : (false, "Couldn't install \(name)")
            }
            let free = self.shell(serial, PhoneFiles.freePathCommand(folder: folder, name: name))
            guard free.ok, let remote = PhoneFiles.checked(free.out) else { return (false, "Couldn't send \(name)") }
            guard self.run(["-s", serial, "push", url.path, remote], timeout: nil).ok else {
                return (false, "Couldn't send \(name)")
            }
            // Without a scan, new photos and videos don't appear in the phone's gallery.
            self.shell(serial, "am broadcast -a android.intent.action.MEDIA_SCANNER_SCAN_FILE -d \(shellQuote(URL(fileURLWithPath: remote).absoluteString))", timeout: 5)
            return (true, folder == "/sdcard/Download" ? "Sent \(name) to Downloads on your phone" : "Sent \(name)")
        }, { completion($0.0, $0.1) })
    }

    func listFiles(serial: String, folder: String, completion: @escaping ([PhoneFile]?) -> Void) {
        background({
            let r = self.shell(serial, PhoneFiles.listCommand(folder), timeout: 20)
            // find prints what it can and then fails if one item can't be read, so only an empty failure counts.
            let files = PhoneFiles.parse(r.out)
            return r.ok || !files.isEmpty ? files : nil
        }, completion)
    }

    func copyFromPhone(serial: String, path: String, to destination: URL, completion: @escaping (Bool) -> Void) {
        background({ self.run(["-s", serial, "pull", "-a", path, destination.path], timeout: nil).ok }, completion)
    }

    func runFileCommand(serial: String, _ command: String, completion: @escaping (Bool) -> Void) {
        background({ self.shell(serial, command, timeout: 60).ok }, completion)
    }

    func phoneDetails(serial: String, completion: @escaping (PhoneDetails?) -> Void) {
        background({
            let r = self.shell(serial, PhoneDetails.command, timeout: 10)
            return r.out.isEmpty ? nil : PhoneDetails(r.out)
        }, completion)
    }

    // MARK: Messages, when there is no Connector

    func queryContent(serial: String, uri: String, columns: [String], whereClause: String? = nil, sort: String? = nil, timeout: TimeInterval = 20) -> CommandResult {
        var cmd = "content query --uri \(shellQuote(uri)) --projection \(columns.joined(separator: ":"))"
        if let w = whereClause { cmd += " --where \(shellQuote(w))" }
        if let s = sort { cmd += " --sort \(shellQuote(s))" }
        return shell(serial, cmd, timeout: timeout)
    }

    func readContent(serial: String, uri: String) -> Data? {
        let r = run(["-s", serial, "exec-out", "content", "read", "--uri", uri], timeout: 20)
        return r.ok && !r.stdout.isEmpty ? r.stdout : nil
    }

    private func smsSubscription(serial: String) -> Int {
        let r = shell(serial, "settings get global multi_sim_sms", timeout: 4)
        if let id = Int(r.out.trimmingCharacters(in: .whitespacesAndNewlines)), id > 0 { return id }
        let dump = shell(serial, "dumpsys isub", timeout: 5).out
        if let range = dump.range(of: "defaultSmsSubId="),
           let id = Int(dump[range.upperBound...].prefix(while: { $0.isNumber })), id > 0 { return id }
        return 1
    }

    /// Sends through the phone's internal SMS service.
    ///
    /// This is tried once and never repeated with other arguments: a second try after an unclear answer could send
    /// the message twice.
    func sendSMSDirect(serial: String, to address: String, body: String, completion: @escaping (Bool) -> Void) {
        background({
            let sdk = Int(self.shell(serial, "getprop ro.build.version.sdk", timeout: 4).out.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
            guard sdk >= 30 else { return false } // the method number and arguments differ on older versions
            let sub = self.smsSubscription(serial: serial)
            let r = self.shell(serial, "service call isms 5 i32 \(sub) s16 'com.android.shell' i32 -1 s16 \(shellQuote(address)) i32 -1 s16 \(shellQuote(body)) i32 0 i32 0 i32 1 i64 0", timeout: 10)
            return r.ok && DeviceParsing.parcelSucceeded(r.out)
        }, completion)
    }

    func openComposer(serial: String, to address: String, body: String?) {
        var cmd = "am start -a android.intent.action.SENDTO -d \(shellQuote("smsto:\(address)"))"
        if let b = body, !b.isEmpty { cmd += " --es sms_body \(shellQuote(b))" }
        DispatchQueue.global(qos: .userInitiated).async { self.shell(serial, cmd, timeout: 6) }
    }

    func openDialer(serial: String, number: String) {
        DispatchQueue.global(qos: .userInitiated).async {
            self.shell(serial, "am start -a android.intent.action.DIAL -d \(shellQuote("tel:\(number)"))", timeout: 6)
        }
    }
}
