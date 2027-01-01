import Cocoa
import LocalAuthentication

/// Optionally asks for Touch ID or the Mac's password before showing the phone or its messages.
final class AppLock {
    static let shared = AppLock()
    private(set) var isUnlocked = false
    private var waiting: [(Bool) -> Void] = []
    private var context: LAContext? // the prompt disappears if this goes away

    private init() {
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            _ = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.isUnlocked = false }
        }
    }

    func unlock(_ completion: @escaping (Bool) -> Void) {
        guard Prefs.requireUnlock, !isUnlocked else { completion(true); return }
        waiting.append(completion)
        guard waiting.count == 1 else { return } // the prompt is already up
        let context = LAContext()
        self.context = context
        context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "show your phone") { [weak self] ok, _ in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.context = nil
                self.isUnlocked = ok
                let all = self.waiting
                self.waiting.removeAll()
                all.forEach { $0(ok) }
            }
        }
    }
}
