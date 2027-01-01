import Cocoa
import MirrorCore

extension Notification.Name {
    static let connectorDidChange = Notification.Name("ConnectorDidChange")
    static let phoneIconsDidChange = Notification.Name("PhoneIconsDidChange")
    static let phoneMediaDidChange = Notification.Name("PhoneMediaDidChange")
}

struct NowPlaying: Equatable {
    let packageName: String
    let title: String
    let artist: String
    let playing: Bool
}

/// Installs, finds and talks to the Connector app on the phone. Use from the main thread.
final class ConnectorManager {
    static let shared = ConnectorManager()

    enum State: Equatable {
        case noPhone
        case checking
        case notInstalled
        case installing
        /// Installed, but notification access is off, so its service isn't running.
        case needsAccess
        case connected
        case failed(String)
    }

    private(set) var state: State = .noPhone {
        didSet { if state != oldValue { NotificationCenter.default.post(name: .connectorDidChange, object: nil) } }
    }
    private(set) var permissions: [String: Bool] = [:]
    private(set) var connectorVersion = ""
    private(set) var nowPlaying: NowPlaying?
    private(set) var isRinging = false
    private var ringCount = 0
    var isConnected: Bool { state == .connected }

    var onEvent: ((String, ConnectorClient.Payload) -> Void)?

    private var serial: String?
    private var client: ConnectorClient?
    private var retry: DispatchWorkItem?
    private var attempt = 0
    /// Increased on every start and stop, so that late results from an earlier phone are ignored.
    private var generation = 0
    private var requestedIcons = Set<String>()
    private var transferring = Set<String>()

    func start(serial: String) {
        guard self.serial != serial else { return }
        stop()
        self.serial = serial
        attempt = 0
        state = .checking
        connect()
    }

    func stop() {
        generation += 1
        retry?.cancel()
        client?.onClose = nil
        client?.onEvent = nil
        client?.close()
        client = nil
        serial = nil
        permissions = [:]
        nowPlaying = nil
        isRinging = false
        requestedIcons.removeAll()
        transferring.removeAll()
        state = .noPhone
    }

    // MARK: Connecting

    private func connect() {
        guard let serial = serial else { return }
        retry?.cancel()
        let generation = self.generation
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let adb = ADBTool.shared
            var opened: ConnectorClient?
            var hello: ConnectorClient.Payload?
            if let port = adb.forward(serial: serial, to: ConnectorClient.socketName) {
                if let c = ConnectorClient(port: port) {
                    c.onEvent = { name, data in
                        DispatchQueue.main.async { self?.received(name, data, generation) }
                    }
                    c.onClose = { DispatchQueue.main.async { self?.closed(generation) } }
                    c.start()
                    if case .success(let info) = c.call("hello", timeout: 5) { opened = c; hello = info } else { c.close() }
                }
                adb.removeForward(serial: serial, port: port) // an open connection survives this
            }
            let installed = hello != nil || adb.shell(serial, "pm path \(ConnectorClient.package)", timeout: 5).out.contains("package:")
            DispatchQueue.main.async {
                guard let self = self, self.generation == generation else { opened?.close(); return }
                if let c = opened, let info = hello {
                    self.connected(c, info)
                } else {
                    if self.state != .installing { self.state = installed ? .needsAccess : .notInstalled }
                    self.scheduleRetry()
                }
            }
        }
    }

    private func connected(_ c: ConnectorClient, _ info: ConnectorClient.Payload) {
        client = c
        attempt = 0
        connectorVersion = info.string("version")
        permissions = info["permissions"] as? [String: Bool] ?? [:]
        if let b = info["battery"] as? ConnectorClient.Payload { onEvent?("battery", b) }
        state = .connected
        request("media") { [weak self] r in if case .success(let m) = r { self?.updateMedia(m) } }
        request("outbox") { [weak self] r in
            if case .success(let d) = r { d.list("items").forEach { self?.receiveShared($0) } }
        }
    }

    private func closed(_ generation: Int) {
        guard generation == self.generation, client != nil else { return }
        client = nil
        nowPlaying = nil
        state = .checking
        scheduleRetry()
    }

    private func scheduleRetry() {
        attempt += 1
        let work = DispatchWorkItem { [weak self] in self?.connect() }
        retry = work
        DispatchQueue.main.asyncAfter(deadline: .now() + min(30, 2 * Double(attempt)), execute: work)
    }

    /// For when someone has just changed something on the phone.
    func checkNow() {
        guard serial != nil, client == nil else { return }
        attempt = 0
        connect()
    }

    // MARK: Installing

    /// Installs the Connector and turns on its permissions. Call this only after the person has agreed to it.
    func install(completion: @escaping (Bool, String) -> Void) {
        guard let serial = serial else { completion(false, "Connect your phone first"); return }
        let adb = ADBTool.shared
        guard !adb.connectorAPK.isEmpty else { completion(false, "This copy of the app doesn't include the Connector"); return }
        state = .installing
        let generation = self.generation
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let package = ConnectorClient.package
            let result = adb.run(["-s", serial, "install", "-r", adb.connectorAPK], timeout: 120)
            var message = ""
            let ok = result.ok && result.combined.contains("Success")
            if ok {
                for p in ["READ_SMS", "SEND_SMS", "READ_CONTACTS", "ANSWER_PHONE_CALLS"] {
                    adb.shell(serial, "pm grant \(package) android.permission.\(p)", timeout: 5)
                }
                adb.shell(serial, "cmd notification allow_listener \(package)/\(package).ConnectorService", timeout: 5)
                message = "The Connector is installed"
            } else if result.combined.contains("UPDATE_INCOMPATIBLE") {
                message = "The Connector on your phone was built by someone else. Uninstall it from the phone, then try again."
            } else if result.combined.contains("USER_RESTRICTED") {
                message = "Your phone blocked the installation. In Developer options, turn on “Install via USB”, then try again."
            } else {
                message = "Couldn't install the Connector. Unlock your phone and try again."
            }
            DispatchQueue.main.async {
                guard let self = self, self.generation == generation else { return }
                self.state = ok ? .checking : .failed(message)
                self.attempt = 0
                if ok { self.client?.close(); self.client = nil; self.connect() } else { self.scheduleRetry() }
                completion(ok, message)
            }
        }
    }

    func uninstall(completion: @escaping (Bool) -> Void) {
        guard let serial = serial else { completion(false); return }
        DispatchQueue.global(qos: .userInitiated).async {
            let r = ADBTool.shared.run(["-s", serial, "uninstall", ConnectorClient.package], timeout: 30)
            DispatchQueue.main.async { completion(r.ok); self.checkNow() }
        }
    }

    func openOnPhone() {
        guard let serial = serial else { return }
        ADBTool.shared.launch(serial: serial, packageName: ConnectorClient.package)
    }

    // MARK: Requests

    /// Completes on the main thread.
    func request(_ cmd: String, _ args: ConnectorClient.Payload = [:], timeout: TimeInterval = 15,
                 completion: @escaping (Result<ConnectorClient.Payload, ConnectorClient.Failure>) -> Void = { _ in }) {
        guard let c = client else { completion(.failure(.disconnected)); return }
        c.request(cmd, args, timeout: timeout) { r in DispatchQueue.main.async { completion(r) } }
    }

    func toggleRinging() {
        let next = !isRinging
        request(next ? "ring.start" : "ring.stop") { [weak self] r in
            guard let self = self, case .success = r else { return }
            self.isRinging = next
            self.ringCount += 1
            let ring = self.ringCount
            NotificationCenter.default.post(name: .connectorDidChange, object: nil)
            if next { // the phone stops by itself after 30 seconds
                DispatchQueue.main.asyncAfter(deadline: .now() + 30) { [weak self] in
                    guard self?.ringCount == ring else { return } // it has been stopped, and maybe started again, since
                    self?.isRinging = false
                    NotificationCenter.default.post(name: .connectorDidChange, object: nil)
                }
            }
        }
    }

    /// Asks for an app's real icon. `.phoneIconsDidChange` follows when it arrives.
    func loadIcon(for package: String) {
        guard isConnected, requestedIcons.insert(package).inserted else { return }
        request("icon", ["package": package]) { r in
            guard case .success(let d) = r, let png = Data(base64Encoded: d.string("png")) else { return }
            AppIconRenderer.shared.setRealIcon(png, for: package)
        }
    }

    // MARK: Events

    private func received(_ name: String, _ data: ConnectorClient.Payload, _ generation: Int) {
        guard generation == self.generation else { return }
        switch name {
        case "media": updateMedia(data)
        case "shared": receiveShared(data)
        default: onEvent?(name, data)
        }
    }

    private func updateMedia(_ m: ConnectorClient.Payload) {
        let next = m.bool("active") && !m.string("title").isEmpty
            ? NowPlaying(packageName: m.string("package"), title: m.string("title"), artist: m.string("artist"), playing: m.bool("playing"))
            : nil
        guard next != nowPlaying else { return }
        nowPlaying = next
        NotificationCenter.default.post(name: .phoneMediaDidChange, object: nil)
    }

    /// Something sent with "Send to Mac" on the phone.
    private func receiveShared(_ item: ConnectorClient.Payload) {
        let id = item.string("id")
        guard let serial = serial, !id.isEmpty, transferring.insert(id).inserted else { return }
        if item.string("kind") == "text" {
            let text = item.string("text")
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            let link = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { ["http", "https"].contains($0.scheme?.lowercased() ?? "") ? $0 : nil }
            FloatingBannerManager.shared.showMessage(
                title: link == nil ? "Text from your phone" : "Link from your phone",
                body: link == nil ? "Copied to the clipboard: \(text)" : text,
                onClick: { if let l = link { NSWorkspace.shared.open(l) } })
            request("outbox.done", ["item": id])
            return
        }
        let remote = item.string("path")
        guard SharedFile.isAllowed(remotePath: remote),
              let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first else { return }
        let destination = SharedFile.uniqueURL(in: downloads, name: item.string("name"))
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let ok = ADBTool.shared.run(["-s", serial, "pull", remote, destination.path], timeout: nil).ok
            DispatchQueue.main.async {
                guard let self = self else { return }
                if ok {
                    self.request("outbox.done", ["item": id])
                    FloatingBannerManager.shared.showMessage(title: "Received from your phone", body: destination.lastPathComponent) {
                        NSWorkspace.shared.activateFileViewerSelecting([destination])
                    }
                } else {
                    self.transferring.remove(id) // it stays on the phone, and is tried again at the next connection
                }
            }
        }
    }
}
