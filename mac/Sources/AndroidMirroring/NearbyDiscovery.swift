import Cocoa
import CoreImage
import Foundation
import Darwin
import MirrorCore

struct NearbyPhone: Equatable {
    let id: String        // mDNS instance name or USB serial
    let displayName: String
    let address: String   // ip:port or USB serial
    let isWireless: Bool
    let isPairingMode: Bool
    let isPairedKnown: Bool
}

struct QRPairingSession {
    let serviceName: String
    let password: String
    let payload: String
    let image: NSImage
}

protocol NearbyDiscoveryDelegate: AnyObject {
    func discovery(_ discovery: NearbyDiscovery, didUpdateNearby phones: [NearbyPhone])
    func discovery(_ discovery: NearbyDiscovery, didUpdatePairingStatus message: String, succeeded: Bool)
    func discoveryShouldAutoConnect(_ discovery: NearbyDiscovery) -> Bool
    func discovery(_ discovery: NearbyDiscovery, didConnect device: AndroidDevice)
}

final class NearbyDiscovery: NSObject, NetServiceBrowserDelegate, NetServiceDelegate {
    weak var delegate: NearbyDiscoveryDelegate?

    private let connectBrowser = NetServiceBrowser()
    private let pairingBrowser = NetServiceBrowser()
    private var resolvingServices: [NetService] = []

    private var bonjourConnect: [String: MDNSServiceEntry] = [:]
    private var bonjourPairing: [String: MDNSServiceEntry] = [:]
    private var adbMDNSConnect: [String: MDNSServiceEntry] = [:]
    private var adbMDNSPairing: [String: MDNSServiceEntry] = [:]

    private var mdnsPollTimer: Timer?
    private var activeQR: QRPairingSession?
    private var isPairingInProgress = false
    private var isPollingMDNS = false
    private var lastAutoConnectAttempt: [String: Date] = [:]
    private var recentlyPairedIP: String?
    private var failedPairings = 0

    private let knownNamesKey = "KnownPairedAndroidNames"
    private let knownModelsKey = "KnownPairedAndroidModels"

    var knownPairedNames: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: knownNamesKey) ?? []) }
        set { UserDefaults.standard.set(Array(newValue), forKey: knownNamesKey) }
    }

    var knownModelsByInstance: [String: String] {
        get { UserDefaults.standard.dictionary(forKey: knownModelsKey) as? [String: String] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: knownModelsKey) }
    }

    func rememberPairedDevice(instanceName: String?, model: String?) {
        if let inst = instanceName, !inst.isEmpty {
            var set = knownPairedNames
            set.insert(inst)
            knownPairedNames = set
            if let m = model, !m.isEmpty {
                var map = knownModelsByInstance
                map[inst] = m
                knownModelsByInstance = map
            }
        }
    }

    func start() {
        connectBrowser.delegate = self
        pairingBrowser.delegate = self
        connectBrowser.searchForServices(ofType: "_adb-tls-connect._tcp.", inDomain: "local.")
        pairingBrowser.searchForServices(ofType: "_adb-tls-pairing._tcp.", inDomain: "local.")

        DispatchQueue.global(qos: .utility).async {
            ADBTool.shared.run(["start-server"], timeout: 8)
            DispatchQueue.main.async { self.pollADBMDNS() }
        }

        mdnsPollTimer?.invalidate()
        mdnsPollTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            self?.pollADBMDNS()
        }
    }

    func stop() {
        connectBrowser.stop()
        pairingBrowser.stop()
        mdnsPollTimer?.invalidate()
        mdnsPollTimer = nil
    }

    // MARK: QR Code Pairing (Zero IP / Zero Typing)

    func startQRPairingSession() -> QRPairingSession {
        let serviceName = "studio-\(Self.randomAlphanumeric(10))"
        let password = Self.randomAlphanumeric(10)
        let payload = "WIFI:T:ADB;S:\(serviceName);P:\(password);;"
        let img = Self.renderQRCode(payload: payload) ?? NSImage(size: NSSize(width: 200, height: 200))
        let session = QRPairingSession(serviceName: serviceName, password: password, payload: payload, image: img)
        self.activeQR = session
        self.isPairingInProgress = false
        self.failedPairings = 0
        pollADBMDNS()
        return session
    }

    func cancelQRPairingSession() {
        activeQR = nil
        isPairingInProgress = false
    }

    // Pair with a discovered pairing endpoint using 6-digit PIN (still Zero IP!)
    func pairWithPIN(phone: NearbyPhone, code: String) {
        guard !isPairingInProgress else { return }
        let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        isPairingInProgress = true
        notifyStatus("Pairing with \(phone.displayName)…", succeeded: false)

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let res = ADBTool.shared.run(["pair", phone.address, trimmed], timeout: 12)
            let combined = (res.out + " " + res.err).trimmingCharacters(in: .whitespacesAndNewlines)
            let ok = res.code == 0 && combined.lowercased().contains("successfully paired")
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.isPairingInProgress = false
                if ok {
                    self.recentlyPairedIP = phone.address.components(separatedBy: ":").first
                    self.notifyStatus("Paired. Connecting…", succeeded: true)
                    self.attemptPostPairConnect()
                } else {
                    self.notifyStatus("Couldn't pair. Check the 6-digit code and try again.", succeeded: false)
                }
            }
        }
    }

    // Connect directly to a nearby wireless phone (Zero IP!)
    func connectToNearby(_ phone: NearbyPhone, silent: Bool = false) {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = ADBTool.shared.connect(phone.address, timeout: 6)
            let device = result.ok ? ADBTool.shared.scanDevices()?.ready.first { $0.serial == phone.address } : nil
            DispatchQueue.main.async {
                guard let self = self else { return }
                if let dev = device {
                    self.rememberPairedDevice(instanceName: phone.id, model: dev.model)
                    self.delegate?.discovery(self, didConnect: dev)
                } else if !silent {
                    self.notifyStatus("This phone hasn't been paired with your Mac yet. Choose “Pair New Phone with QR Code”.", succeeded: false)
                }
            }
        }
    }

    // MARK: Background mDNS Polling & Auto-Pairing

    private func pollADBMDNS() {
        guard !isPollingMDNS else { return }
        isPollingMDNS = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let entries = ADBTool.shared.listMDNSServices()
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.isPollingMDNS = false
                self.adbMDNSConnect.removeAll()
                self.adbMDNSPairing.removeAll()
                for e in entries {
                    if e.serviceType.contains("_adb-tls-pairing") {
                        self.adbMDNSPairing[e.instanceName] = e
                    } else if e.serviceType.contains("_adb-tls-connect") {
                        self.adbMDNSConnect[e.instanceName] = e
                    }
                }
                self.reconcileDiscoveries()
            }
        }
    }

    private func reconcileDiscoveries() {
        let allPairing = bonjourPairing.merging(adbMDNSPairing) { b, _ in b }
        let allConnect = bonjourConnect.merging(adbMDNSConnect) { b, _ in b }

        // 1. Auto-complete QR pairing the instant the phone broadcasts matching serviceName
        if let qr = activeQR, !isPairingInProgress {
            if failedPairings < 4, let match = allPairing.values.first(where: { $0.instanceName.hasPrefix(qr.serviceName) }) {
                executeQRPair(entry: match, qr: qr)
            }
        }

        // 2. Build unified Bluetooth-like nearby list
        var phones: [NearbyPhone] = []
        let knownSet = knownPairedNames
        let knownModels = knownModelsByInstance

        for entry in allConnect.values.sorted(by: { $0.instanceName < $1.instanceName }) {
            let isKnown = knownSet.contains(entry.instanceName)
            let friendly = knownModels[entry.instanceName] ?? Self.prettifyInstanceName(entry.instanceName)
            phones.append(NearbyPhone(
                id: entry.instanceName,
                displayName: friendly,
                address: entry.address,
                isWireless: true,
                isPairingMode: false,
                isPairedKnown: isKnown
            ))
        }

        for entry in allPairing.values.sorted(by: { $0.instanceName < $1.instanceName }) {
            // Skip our own active QR broadcast (it pairs automatically)
            if let qr = activeQR, entry.instanceName.hasPrefix(qr.serviceName) { continue }
            phones.append(NearbyPhone(
                id: entry.instanceName,
                displayName: Self.prettifyInstanceName(entry.instanceName),
                address: entry.address,
                isWireless: true,
                isPairingMode: true,
                isPairedKnown: false
            ))
        }

        delegate?.discovery(self, didUpdateNearby: phones)

        // 3. Auto-connect if we just finished pairing, OR if a previously paired phone is nearby
        if let targetIP = recentlyPairedIP {
            if let match = phones.first(where: { !$0.isPairingMode && $0.address.hasPrefix(targetIP + ":") }) {
                recentlyPairedIP = nil
                connectToNearby(match, silent: true)
                return
            }
        }

        // Background auto-reconnect for known paired phones (throttled every 6s per endpoint)
        guard delegate?.discoveryShouldAutoConnect(self) == true else { return }
        let now = Date()
        for phone in phones where !phone.isPairingMode && phone.isPairedKnown {
            if let prev = lastAutoConnectAttempt[phone.address], now.timeIntervalSince(prev) < 6.0 {
                continue
            }
            lastAutoConnectAttempt[phone.address] = now
            connectToNearby(phone, silent: true)
        }
    }

    private func executeQRPair(entry: MDNSServiceEntry, qr: QRPairingSession) {
        isPairingInProgress = true
        notifyStatus("Pairing with your phone…", succeeded: false)

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let res = ADBTool.shared.run(["pair", entry.address, qr.password], timeout: 12)
            let combined = (res.out + " " + res.err).trimmingCharacters(in: .whitespacesAndNewlines)
            let ok = res.code == 0 && combined.lowercased().contains("successfully paired")
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.isPairingInProgress = false
                if ok {
                    self.activeQR = nil
                    self.recentlyPairedIP = entry.ip
                    self.notifyStatus("Paired. Connecting…", succeeded: true)
                    self.attemptPostPairConnect()
                } else {
                    self.failedPairings += 1
                    self.notifyStatus(self.failedPairings < 4
                        ? "That didn't work. Trying again…"
                        : "Couldn't pair. Close the QR scanner on your phone, then go back and try again.", succeeded: false)
                }
            }
        }
    }

    private func attemptPostPairConnect() {
        // Android may take 0.5–3 seconds to advertise _adb-tls-connect after pairing
        for delay in [0.5, 1.5, 3.0, 5.0] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                self?.pollADBMDNS()
            }
        }
    }

    private func notifyStatus(_ msg: String, succeeded: Bool) {
        delegate?.discovery(self, didUpdatePairingStatus: msg, succeeded: succeeded)
    }

    // MARK: NetServiceBrowserDelegate & NetServiceDelegate

    func netServiceBrowser(_ browser: NetServiceBrowser, didFind service: NetService, moreComing: Bool) {
        resolvingServices.append(service)
        service.delegate = self
        service.resolve(withTimeout: 5.0)
    }

    func netServiceBrowser(_ browser: NetServiceBrowser, didRemove service: NetService, moreComing: Bool) {
        if browser === connectBrowser {
            bonjourConnect.removeValue(forKey: service.name)
        } else {
            bonjourPairing.removeValue(forKey: service.name)
        }
        resolvingServices.removeAll { $0.name == service.name && $0.type == service.type }
        if !moreComing { reconcileDiscoveries() }
    }

    func netServiceDidResolveAddress(_ sender: NetService) {
        guard sender.port > 0, let addresses = sender.addresses,
              let ip = Self.extractIPv4(from: addresses) else { return }
        resolvingServices.removeAll { $0 === sender }
        let entry = MDNSServiceEntry(
            instanceName: sender.name,
            serviceType: sender.type,
            address: "\(ip):\(sender.port)"
        )
        if sender.type.contains("_adb-tls-pairing") {
            bonjourPairing[sender.name] = entry
        } else if sender.type.contains("_adb-tls-connect") {
            bonjourConnect[sender.name] = entry
        }
        reconcileDiscoveries()
    }

    func netService(_ sender: NetService, didNotResolve errorDict: [String: NSNumber]) {
        resolvingServices.removeAll { $0 === sender }
    }

    // MARK: Helpers

    private static func extractIPv4(from addresses: [Data]) -> String? {
        for data in addresses {
            var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            let family = data.withUnsafeBytes { raw -> sa_family_t in
                guard let ptr = raw.baseAddress?.assumingMemoryBound(to: sockaddr.self) else { return 0 }
                return ptr.pointee.sa_family
            }
            if family == sa_family_t(AF_INET) {
                let res = data.withUnsafeBytes { raw -> Int32 in
                    guard let ptr = raw.baseAddress?.assumingMemoryBound(to: sockaddr.self) else { return -1 }
                    return getnameinfo(ptr, socklen_t(data.count), &hostname, socklen_t(hostname.count), nil, 0, NI_NUMERICHOST)
                }
                if res == 0 {
                    let ip = String(cString: hostname)
                    if !ip.isEmpty && !ip.hasPrefix("127.") { return ip }
                }
            }
        }
        return nil
    }

    private static func prettifyInstanceName(_ raw: String) -> String {
        if raw.hasPrefix("adb-") {
            let parts = raw.components(separatedBy: "-")
            if parts.count >= 2 && !parts[1].isEmpty {
                return "Android (\(parts[1].prefix(6)))"
            }
        }
        return "Nearby Android"
    }

    private static func randomAlphanumeric(_ length: Int) -> String {
        let chars = Array("abcdefghjkmnpqrstuvwxyzABCDEFGHJKMNPQRSTUVWXYZ23456789")
        return String((0..<length).map { _ in chars.randomElement()! })
    }

    private static func renderQRCode(payload: String) -> NSImage? {
        guard let data = payload.data(using: .utf8),
              let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        filter.setValue(data, forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let ciImg = filter.outputImage else { return nil }

        let scaled = ciImg.transformed(by: CGAffineTransform(scaleX: 10, y: 10))
        let rep = NSCIImageRep(ciImage: scaled)
        let img = NSImage(size: rep.size)
        img.addRepresentation(rep)
        return img
    }
}
