import Cocoa

/// Keeps the Mac's clipboard and the phone's clipboard the same while the phone's screen is showing.
final class ClipboardSync {
    weak var session: ScrcpySession?
    private var timer: Timer?
    private var changeCount = 0
    private var lastText = ""

    /// Password managers mark what they copy with these types. That never goes to the phone by itself.
    private static let privateTypes: Set<String> = [
        "org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType", "com.agilebits.onepassword"
    ]

    func start(_ session: ScrcpySession) {
        self.session = session
        changeCount = NSPasteboard.general.changeCount // only what's copied from now on
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.8, repeats: true) { [weak self] _ in self?.check() }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        session = nil
    }

    private func check() {
        let pb = NSPasteboard.general
        guard pb.changeCount != changeCount else { return }
        changeCount = pb.changeCount
        guard Prefs.syncClipboard, let text = pb.string(forType: .string), !text.isEmpty, text != lastText,
              !(pb.types ?? []).contains(where: { Self.privateTypes.contains($0.rawValue) }) else { return }
        lastText = text
        session?.setClipboard(text, paste: false)
    }

    func paste() {
        guard let text = NSPasteboard.general.string(forType: .string), !text.isEmpty else { return }
        lastText = text
        session?.setClipboard(text, paste: true)
    }

    func receive(_ text: String) {
        guard Prefs.syncClipboard, !text.isEmpty, text != lastText else { return }
        lastText = text
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
        changeCount = pb.changeCount
    }
}
