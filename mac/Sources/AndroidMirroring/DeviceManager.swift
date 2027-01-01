import Cocoa
import MirrorCore

extension Notification.Name {
    static let deviceManagerDidUpdate = Notification.Name("DeviceManagerDidUpdate")
    static let deviceManagerDidUpdateNotifications = Notification.Name("DeviceManagerDidUpdateNotifications")
    static let deviceManagerDidUpdatePairingStatus = Notification.Name("DeviceManagerDidUpdatePairingStatus")
    static let deviceManagerDidDisconnectManually = Notification.Name("DeviceManagerDidDisconnectManually")
}

/// Knows which phones are around and which one is in use. Use from the main thread.
final class DeviceManager: NearbyDiscoveryDelegate {
    static let shared = DeviceManager()

    let discovery = NearbyDiscovery()
    let notifications = NotificationMonitor()

    private(set) var knownDevices: [AndroidDevice] = []
    private(set) var activeDevice: AndroidDevice?
    private(set) var nearbyPhones: [NearbyPhone] = []
    private(set) var battery: BatteryState?
    private(set) var installedMessagingApps: [MessagingPlatform] = []
    private(set) var unauthorizedCount = 0
    private(set) var lastPairingStatus: (message: String, succeeded: Bool)?
    private(set) var isManuallyDisconnected = false

    private var pollTimer: Timer?
    private var batteryTimer: Timer?
    private var isPolling = false
    private var lastSavedAttempt = Date.distantPast
    private var isPairing = false
    private var batteryWatch = BatteryWatch()
    /// While pairing another phone, the ones that were already here are left alone.
    private var ignoredWhilePairing = Set<String>()
    /// Looked up once per transport, on the polling queue only.
    private var hardwareIDs: [String: String] = [:]

    private init() {
        discovery.delegate = self
        ConnectorManager.shared.onEvent = { [weak self] name, data in self?.connectorEvent(name, data) }
        NotificationCenter.default.addObserver(self, selector: #selector(connectorChanged), name: .connectorDidChange, object: nil)
    }

    func start() {
        isManuallyDisconnected = false
        discovery.start()
        pollForDevices()
        pollTimer?.invalidate()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in self?.pollForDevices() }
        batteryTimer?.invalidate()
        batteryTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in self?.refreshBattery() }
    }

    func stop() {
        pollTimer?.invalidate()
        batteryTimer?.invalidate()
        discovery.stop()
        notifications.stop()
        AndroidMessageStore.shared.stop()
        ConnectorManager.shared.stop()
    }

    // MARK: Choosing a phone

    func pollForDevices() {
        guard !isManuallyDisconnected, !isPolling else { return }
        isPolling = true
        // Tried again now and then, so the phone connects by itself when it's back on this network.
        var saved: String?
        if activeDevice == nil, !isPairing, Date().timeIntervalSince(lastSavedAttempt) > 30 {
            saved = Prefs.savedWiFiAddress
            lastSavedAttempt = Date()
        }
        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard let self = self else { return }
            if let address = saved { _ = ADBTool.shared.connect(address, timeout: 4) }
            guard let scan = ADBTool.shared.scanDevices() else {
                DispatchQueue.main.async { self.isPolling = false }
                return
            }
            for d in scan.ready where self.hardwareIDs[d.serial] == nil {
                self.hardwareIDs[d.serial] = ADBTool.shared.hardwareID(serial: d.serial)
            }
            let ids = self.hardwareIDs
            let ready = scan.ready.map { d -> AndroidDevice in
                var d = d
                d.hardwareID = ids[d.serial]
                return d
            }
            DispatchQueue.main.async {
                self.isPolling = false
                guard !self.isManuallyDisconnected else { return }
                self.apply(ready, unauthorized: scan.unauthorizedCount)
            }
        }
    }

    private func apply(_ ready: [AndroidDevice], unauthorized: Int) {
        let changed = ready != knownDevices || unauthorized != unauthorizedCount
        knownDevices = ready
        unauthorizedCount = unauthorized
        let candidates = ready.filter { !ignoredWhilePairing.contains($0.serial) }
        if let current = activeDevice {
            if ready.contains(where: { $0.serial == current.serial }) {
                if changed { postUpdate() }
            } else {
                // The cable was pulled or Wi-Fi dropped: carry on over the same phone's other connection if it has one.
                setActiveDevice(candidates.first { $0.isSamePhone(as: current) } ?? candidates.first)
            }
        } else if let first = candidates.first {
            setActiveDevice(first)
        } else if changed {
            postUpdate()
        }
    }

    func setActiveDevice(_ device: AndroidDevice?) {
        let previous = activeDevice
        activeDevice = device
        if let dev = device {
            isManuallyDisconnected = false
            isPairing = false
            ignoredWhilePairing.removeAll()
            if previous?.serial != dev.serial {
                battery = nil
                batteryWatch = BatteryWatch()
                notifications.start(serial: dev.serial)
                AndroidMessageStore.shared.start(serial: dev.serial)
                ConnectorManager.shared.start(serial: dev.serial)
                refreshBattery()
                ADBTool.shared.detectMessagingApps(serial: dev.serial) { [weak self] apps in
                    guard let self = self, self.activeDevice?.serial == dev.serial else { return }
                    self.installedMessagingApps = apps
                    self.postUpdate()
                }
            }
        } else {
            battery = nil
            installedMessagingApps = []
            notifications.stop()
            AndroidMessageStore.shared.stop()
            ConnectorManager.shared.stop()
        }
        postUpdate()
    }

    func disconnectCurrentDevice() {
        let old = activeDevice
        isManuallyDisconnected = true
        setActiveDevice(nil)
        if let dev = old, dev.isWireless { ADBTool.shared.disconnectWireless(serial: dev.serial) }
        NotificationCenter.default.post(name: .deviceManagerDidDisconnectManually, object: nil)
    }

    func reconnect() {
        isManuallyDisconnected = false
        lastSavedAttempt = .distantPast
        postUpdate()
        pollForDevices()
    }

    func allowAutoConnectForPairing() { isManuallyDisconnected = false }

    func beginPairing() {
        isManuallyDisconnected = false
        isPairing = true
        ignoredWhilePairing = Set(knownDevices.map { $0.serial })
        if activeDevice != nil { setActiveDevice(nil) }
    }

    func cancelPairing() {
        isPairing = false
        ignoredWhilePairing.removeAll()
        pollForDevices()
    }

    /// Connects to an address typed by hand, for networks that block discovery.
    func connectManually(_ address: String, completion: @escaping (Bool, String) -> Void) {
        let full = address.contains(":") ? address : "\(address):5555"
        isManuallyDisconnected = false
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let r = ADBTool.shared.connect(full)
            DispatchQueue.main.async {
                if r.ok { Prefs.savedWiFiAddress = full; self?.pollForDevices() }
                completion(r.ok, r.ok ? "Connected" : "Couldn't connect. Check the address, and pair this Mac with the phone first.")
            }
        }
    }

    func switchUSBToWiFi(completion: @escaping (Bool, String) -> Void) {
        guard let dev = activeDevice, !dev.isWireless else {
            completion(false, "Connect the phone with a USB cable first")
            return
        }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let adb = ADBTool.shared
            guard let ip = adb.deviceIP(serial: dev.serial) else {
                DispatchQueue.main.async { completion(false, "Your phone isn't on Wi-Fi") }
                return
            }
            let address = "\(ip):5555"
            adb.run(["-s", dev.serial, "tcpip", "5555"], timeout: 8)
            var ok = false
            for _ in 0..<5 where !ok { // the phone's adb restarts, which takes a moment
                Thread.sleep(forTimeInterval: 1)
                ok = adb.connect(address, timeout: 4).ok
            }
            DispatchQueue.main.async {
                guard let self = self else { return }
                if ok {
                    Prefs.savedWiFiAddress = address
                    self.setActiveDevice(AndroidDevice(serial: address, model: dev.model, isWireless: true, hardwareID: dev.hardwareID))
                }
                completion(ok, ok ? "Connected over Wi-Fi. You can unplug the cable." : "Couldn't switch to Wi-Fi. Check that both devices are on the same network.")
            }
        }
    }

    // MARK: Status

    func refreshBattery() {
        guard let dev = activeDevice, !ConnectorManager.shared.isConnected else { return } // the Connector reports changes
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let state = ADBTool.shared.battery(serial: dev.serial)
            DispatchQueue.main.async {
                guard let self = self, self.activeDevice?.serial == dev.serial else { return }
                self.setBattery(state)
            }
        }
    }

    private func setBattery(_ state: BatteryState?) {
        guard state != battery else { return }
        battery = state
        if let s = state, let percent = batteryWatch.warning(for: s), Prefs.batteryAlerts {
            FloatingBannerManager.shared.showMessage(title: "Phone battery at \(percent)%", body: "Connect \(activeDevice?.model ?? "your phone") to its charger.")
        }
        postUpdate()
    }

    private func postUpdate() { NotificationCenter.default.post(name: .deviceManagerDidUpdate, object: nil) }

    var batteryText: String? { battery.map { "\($0.percent)%\($0.charging ? " ⚡︎" : "")" } }

    var statusSummary: String {
        if let dev = activeDevice {
            return [dev.model, batteryText ?? (dev.isWireless ? "Wi-Fi" : "USB")].joined(separator: " • ")
        }
        if isManuallyDisconnected { return "Disconnected" }
        return unauthorizedCount > 0 ? "Tap Allow on your phone" : "Not connected"
    }

    // MARK: Connector

    private func connectorEvent(_ name: String, _ data: ConnectorClient.Payload) {
        switch name {
        case "battery": setBattery(BatteryState(percent: data.int("percent"), charging: data.bool("charging")))
        case "notification": notifications.received(data)
        case "notification_removed": notifications.removed(key: data.string("key"))
        case "sms_changed": AndroidMessageStore.shared.syncNow()
        case "sms_status": AndroidMessageStore.shared.sendStatus(token: data.string("token"), state: data.string("state"), error: data.string("error"))
        default: break
        }
    }

    @objc private func connectorChanged() {
        notifications.sourceChanged()
        AndroidMessageStore.shared.sourceChanged()
        postUpdate()
    }

    // MARK: NearbyDiscoveryDelegate

    func discovery(_ discovery: NearbyDiscovery, didUpdateNearby phones: [NearbyPhone]) {
        // Discovery reports every two seconds. Passing on repeats would rebuild the pairing form under someone's typing.
        guard phones != nearbyPhones else { return }
        nearbyPhones = phones
        postUpdate()
    }

    func discovery(_ discovery: NearbyDiscovery, didUpdatePairingStatus message: String, succeeded: Bool) {
        lastPairingStatus = (message, succeeded)
        NotificationCenter.default.post(name: .deviceManagerDidUpdatePairingStatus, object: nil)
    }

    func discoveryShouldAutoConnect(_ discovery: NearbyDiscovery) -> Bool {
        !isManuallyDisconnected && activeDevice == nil
    }

    func discovery(_ discovery: NearbyDiscovery, didConnect device: AndroidDevice) {
        // A USB connection that's already in use stays in use.
        guard !isManuallyDisconnected, activeDevice == nil else { return }
        setActiveDevice(device)
    }
}
