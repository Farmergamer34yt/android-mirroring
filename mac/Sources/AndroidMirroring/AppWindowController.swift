import Cocoa
import CoreMedia
import MirrorCore

/// One phone app in a Mac window of its own. The app runs on a separate display, so it adapts when the window is
/// resized and the phone's own screen stays as it was.
final class AppWindowController: NSWindowController, NSWindowDelegate, ScrcpySessionDelegate, MirrorScreenDelegate {
    private static var open: [AppWindowController] = []
    private let app: PhoneApp
    private let screenView = MirrorScreenView()
    private let clipboard = ClipboardSync()
    private let status = NSTextField(wrappingLabelWithString: "")
    private var session: ScrcpySession?
    private var resizeWork: DispatchWorkItem?
    private var connected = false

    static func show(_ app: PhoneApp, device: AndroidDevice) {
        if let existing = open.first(where: { $0.app.packageName == app.packageName }) {
            existing.window?.makeKeyAndOrderFront(nil)
            return
        }
        let c = AppWindowController(app: app, device: device)
        open.append(c)
        c.showWindow(nil)
    }

    static func closeAll() { open.forEach { $0.close() } }

    private init(app: PhoneApp, device: AndroidDevice) {
        self.app = app
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 412, height: 780),
                         styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        w.title = app.name
        w.minSize = NSSize(width: 300, height: 380)
        w.isReleasedWhenClosed = false
        w.backgroundColor = .black
        w.center()
        super.init(window: w)
        w.delegate = self
        w.setFrameAutosaveName("App-\(app.packageName)")

        screenView.cornerRadius = 0
        screenView.interactionDelegate = self
        screenView.frame = w.contentView!.bounds
        screenView.autoresizingMask = [.width, .height]
        w.contentView!.addSubview(screenView)
        status.stringValue = "Opening \(app.name)…"
        status.alignment = .center
        status.textColor = .white
        status.translatesAutoresizingMaskIntoConstraints = false
        w.contentView!.addSubview(status)
        NSLayoutConstraint.activate([
            status.centerXAnchor.constraint(equalTo: w.contentView!.centerXAnchor),
            status.centerYAnchor.constraint(equalTo: w.contentView!.centerYAnchor),
            status.widthAnchor.constraint(lessThanOrEqualTo: w.contentView!.widthAnchor, constant: -48)
        ])

        let d = displaySize()
        var options = ScrcpySession.Options()
        options.audio = false // the phone window carries the sound
        options.highQuality = Prefs.highQuality
        options.maxFPS = Prefs.maxFPS
        options.app = (app.packageName, Scrcpy.NewDisplay(width: d.width, height: d.height, dpi: 320))
        let s = ScrcpySession(device: device, options: options)
        s.delegate = self
        session = s
        screenView.session = s
        s.start()
    }
    required init?(coder: NSCoder) { fatalError() }

    /// Two phone pixels to a point, at a density that makes the app's text about the size of the Mac's.
    private func displaySize() -> (width: Int, height: Int) {
        let b = screenView.bounds.size
        return (max(400, Int(b.width) * 2) / 8 * 8, max(400, Int(b.height) * 2) / 8 * 8)
    }

    func windowDidResize(_ notification: Notification) {
        resizeWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self = self, self.connected else { return }
            let d = self.displaySize()
            self.session?.resizeDisplay(width: d.width, height: d.height)
        }
        resizeWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: work)
    }

    func windowDidBecomeKey(_ notification: Notification) { if connected, let s = session { clipboard.start(s) } }
    func windowDidResignKey(_ notification: Notification) { clipboard.stop() }

    func windowWillClose(_ notification: Notification) {
        clipboard.stop()
        session?.stop()
        session = nil
        Self.open.removeAll { $0 === self }
    }

    func session(_ session: ScrcpySession, didUpdateVideoSize width: Int, height: Int) {}
    func session(_ session: ScrcpySession, didProduceSampleBuffer sampleBuffer: CMSampleBuffer) { screenView.enqueue(sampleBuffer) }
    func sessionDidConnect(_ session: ScrcpySession) {
        connected = true
        status.isHidden = true
        window?.makeFirstResponder(screenView)
        if window?.isKeyWindow == true { clipboard.start(session) }
    }
    func session(_ session: ScrcpySession, didDisconnect reason: String) {
        connected = false
        clipboard.stop()
        screenView.clearScreen()
        status.isHidden = false
        status.stringValue = "\(app.name) closed.\n\(reason)"
    }
    func session(_ session: ScrcpySession, didReceiveClipboard text: String) { clipboard.receive(text) }

    func mirrorScreenDidPaste() { clipboard.paste() }
    func mirrorScreenDidDropFiles(_ urls: [URL]) {
        guard let dev = DeviceManager.shared.activeDevice else { return }
        for url in urls {
            ADBTool.shared.send(serial: dev.serial, url: url) { _, message in
                FloatingBannerManager.shared.showMessage(title: Branding.appName, body: message)
            }
        }
    }
}
