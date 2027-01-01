import Cocoa
import MirrorCore

/// The menu bar item: battery, what's playing, what's happening now, and recent notifications.
final class MenuBarController: NSObject, NSMenuDelegate {
    private var item: NSStatusItem?
    var onShowPhone: (() -> Void)?
    var onShowMessages: (() -> Void)?
    var onSettings: (() -> Void)?

    override init() {
        super.init()
        for name in [Notification.Name.deviceManagerDidUpdate, .deviceManagerDidUpdateNotifications, .connectorDidChange] {
            NotificationCenter.default.addObserver(self, selector: #selector(refresh), name: name, object: nil)
        }
        applyPreference()
    }

    func applyPreference() {
        if Prefs.showMenuBarItem, item == nil {
            let i = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            let menu = NSMenu()
            menu.delegate = self
            i.menu = menu
            item = i
        } else if !Prefs.showMenuBarItem, let i = item {
            NSStatusBar.system.removeStatusItem(i)
            item = nil
        }
        refresh()
    }

    private var live: AndroidNotificationItem? { DeviceManager.shared.notifications.items.first { $0.isLive } }

    @objc private func refresh() {
        guard let button = item?.button else { return }
        let connected = DeviceManager.shared.activeDevice != nil
        button.image = NSImage(systemSymbolName: "candybarphone", accessibilityDescription: "\(Branding.appName): \(DeviceManager.shared.statusSummary)")
        button.appearsDisabled = !connected
        // Something in progress, such as a delivery or directions, takes the place next to the icon.
        if let l = live {
            let text = l.progress.map { "\(Int($0 * 100))%" } ?? l.title
            button.title = " " + (text.count > 22 ? text.prefix(21) + "…" : text)
        } else { button.title = "" }
        button.imagePosition = .imageLeading
    }

    /// Built each time it opens, so it's always current.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let dm = DeviceManager.shared
        let connector = ConnectorManager.shared
        add(menu, dm.statusSummary, enabled: false)
        if let m = connector.nowPlaying {
            menu.addItem(.separator())
            add(menu, clip(m.artist.isEmpty ? m.title : "\(m.title) — \(m.artist)"), enabled: false)
            add(menu, m.playing ? "Pause" : "Play", #selector(playPause))
            add(menu, "Next Track", #selector(nextTrack))
            add(menu, "Previous Track", #selector(previousTrack))
        }
        let all = dm.notifications.items
        if let recent = all.first(where: { $0.code != nil && Date().timeIntervalSince($0.date ?? .distantPast) < 600 }), let code = recent.code {
            menu.addItem(.separator())
            add(menu, "Copy Code \(code)", #selector(copyCode(_:))).representedObject = code
        }
        section(menu, "Happening Now", all.filter { $0.isLive })
        section(menu, "Notifications", Array(all.filter { !$0.isLive && !$0.isSilent }.prefix(6)))
        menu.addItem(.separator())
        add(menu, "Show Phone", #selector(showPhone))
        add(menu, "Messages and Notifications", #selector(showMessages))
        if dm.activeDevice != nil { add(menu, "Phone Files", #selector(showFiles)) }
        add(menu, Date() < Prefs.bannersPausedUntil ? "Resume Banners" : "Pause Banners for an Hour", #selector(pauseBanners))
        if connector.isConnected { add(menu, connector.isRinging ? "Stop Ringing" : "Ring My Phone", #selector(ring)) }
        else if dm.activeDevice != nil { add(menu, "Set Up the Connector…", #selector(setUp)) }
        if dm.isManuallyDisconnected { add(menu, "Reconnect", #selector(reconnect)) }
        else if dm.activeDevice != nil { add(menu, "Disconnect", #selector(disconnect)) }
        menu.addItem(.separator())
        add(menu, "Settings…", #selector(settings))
        add(menu, "Quit \(Branding.appName)", #selector(quit))
    }

    private func clip(_ s: String) -> String { s.count > 58 ? s.prefix(57) + "…" : s }

    @discardableResult
    private func add(_ menu: NSMenu, _ title: String, _ action: Selector? = nil, enabled: Bool = true) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: "")
        i.target = self
        i.isEnabled = enabled
        menu.addItem(i)
        return i
    }

    private func section(_ menu: NSMenu, _ title: String, _ items: [AndroidNotificationItem]) {
        guard !items.isEmpty else { return }
        menu.addItem(.separator())
        add(menu, title, enabled: false)
        for n in items {
            var text = n.body.isEmpty || n.body == n.title ? n.title : "\(n.title): \(n.body)"
            if let p = n.progress { text += " (\(Int(p * 100))%)" }
            let i = add(menu, clip(text.replacingOccurrences(of: "\n", with: " ")), #selector(openNotification(_:)))
            i.image = AppIconRenderer.shared.iconImage(for: n.packageName, size: 18)
            i.representedObject = n.key
        }
    }

    @objc private func openNotification(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? String,
              let n = DeviceManager.shared.notifications.items.first(where: { $0.key == key }) else { return }
        DeviceManager.shared.notifications.onOpen?(n)
    }
    @objc private func copyCode(_ sender: NSMenuItem) {
        if let code = sender.representedObject as? String { NotificationMonitor.copyCode(code) }
    }
    @objc private func showFiles() { FileBrowserController.present() }
    @objc private func pauseBanners() {
        Prefs.bannersPausedUntil = Date() < Prefs.bannersPausedUntil ? .distantPast : Date().addingTimeInterval(3600)
    }
    @objc private func playPause() { ConnectorManager.shared.request("media.control", ["action": "toggle"]) }
    @objc private func nextTrack() { ConnectorManager.shared.request("media.control", ["action": "next"]) }
    @objc private func previousTrack() { ConnectorManager.shared.request("media.control", ["action": "previous"]) }
    @objc private func showPhone() { onShowPhone?() }
    @objc private func showMessages() { onShowMessages?() }
    @objc private func ring() { ConnectorManager.shared.toggleRinging() }
    @objc private func setUp() { ConnectorSetup.present(over: nil) }
    @objc private func reconnect() { DeviceManager.shared.reconnect() }
    @objc private func disconnect() { DeviceManager.shared.disconnectCurrentDevice() }
    @objc private func settings() { onSettings?() }
    @objc private func quit() { NSApp.terminate(nil) }
}
