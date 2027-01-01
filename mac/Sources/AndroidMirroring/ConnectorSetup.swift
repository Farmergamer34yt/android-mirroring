import Cocoa
import MirrorCore

/// Explains the Connector and installs it, but only after someone agrees.
enum ConnectorSetup {
    /// Offers it once for each phone, the first time that phone connects without it.
    static func offerIfNeeded(over window: NSWindow?) {
        guard ConnectorManager.shared.state == .notInstalled, let dev = DeviceManager.shared.activeDevice,
              let window = window, window.isVisible, window.attachedSheet == nil else { return }
        let id = dev.hardwareID ?? dev.serial
        guard !Prefs.offeredConnector.contains(id) else { return }
        Prefs.offeredConnector.insert(id)
        present(over: window)
    }

    static func present(over window: NSWindow?) {
        switch ConnectorManager.shared.state {
        case .noPhone: tell("Connect your phone first", "Then set up the Connector.", over: window)
        case .checking, .installing: tell("One moment", "The Connector is starting on your phone.", over: window)
        case .connected: tell("The Connector is working", "Version \(ConnectorManager.shared.connectorVersion) is connected.", over: window)
        case .needsAccess:
            ask("Turn on notification access", "The Connector is on your phone, but it needs notification access to run. Turn it on now?",
                button: "Turn On", over: window, action: { install(over: window) })
        case .notInstalled, .failed:
            ask("Install the Connector on your phone?", """
                It's a small app that adds:
                • Replying to and clearing notifications from your Mac
                • Sending and receiving text messages
                • Answering and declining calls
                • “Send to Mac” in your phone's share menu

                Installing it also gives it access to notifications, text messages, contacts and calls on your phone. It has no internet access, so what it reads goes only to your Mac. You can change this in your phone's settings, and mirroring works without it.
                """, button: "Install", over: window, action: { install(over: window) })
        }
    }

    private static func install(over window: NSWindow?) {
        ConnectorManager.shared.install { ok, message in
            if ok { FloatingBannerManager.shared.showMessage(title: "Connector installed", body: "It will connect in a moment.") }
            else { tell("The Connector wasn't installed", message, over: window) }
        }
    }

    private static func ask(_ title: String, _ text: String, button: String, over window: NSWindow?, action: @escaping () -> Void) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.addButton(withTitle: button)
        alert.addButton(withTitle: "Not Now")
        run(alert, over: window) { if $0 == .alertFirstButtonReturn { action() } }
    }

    private static func tell(_ title: String, _ text: String, over window: NSWindow?) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        run(alert, over: window) { _ in }
    }

    private static func run(_ alert: NSAlert, over window: NSWindow?, completion: @escaping (NSApplication.ModalResponse) -> Void) {
        if let w = window, w.isVisible { alert.beginSheetModal(for: w, completionHandler: completion) } else { completion(alert.runModal()) }
    }
}
