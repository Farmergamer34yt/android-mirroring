import Foundation

/// Every saved setting. Names from earlier versions are kept so that upgrades keep people's choices.
enum Prefs {
    private static let d = UserDefaults.standard

    static func register() {
        d.register(defaults: [
            "MacOSBannersEnabled": true, "ShowMessagingDock": false, "AutoSleepPhoneScreen": true,
            "AudioForwardingEnabled": true, "PhoneHeight": 720.0, "OpenAtLaunch": "phone",
            "BannerStyle": "app", "ShowMenuBarItem": true, "KeepRunning": false, "RequireUnlock": false,
            "SyncClipboard": true, "HighQuality": true, "WindowAppearanceMode": "system",
            "SaveMessagesOnMac": true, "MutedPackages": [String](),
            "MaxFrameRate": 60, "BatteryAlerts": true, "AutoCopyCodes": false
        ])
    }

    static var bannersEnabled: Bool { get { d.bool(forKey: "MacOSBannersEnabled") } set { d.set(newValue, forKey: "MacOSBannersEnabled") } }
    /// "app" for our own banners, "system" for Notification Center.
    static var bannerStyle: String { get { d.string(forKey: "BannerStyle") ?? "app" } set { d.set(newValue, forKey: "BannerStyle") } }
    static var showMessagingDock: Bool { get { d.bool(forKey: "ShowMessagingDock") } set { d.set(newValue, forKey: "ShowMessagingDock") } }
    static var phoneScreenOff: Bool { get { d.bool(forKey: "AutoSleepPhoneScreen") } set { d.set(newValue, forKey: "AutoSleepPhoneScreen") } }
    static var audio: Bool { get { d.bool(forKey: "AudioForwardingEnabled") } set { d.set(newValue, forKey: "AudioForwardingEnabled") } }
    static var phoneHeight: Double { get { d.double(forKey: "PhoneHeight") } set { d.set(newValue, forKey: "PhoneHeight") } }
    /// "phone", "messages" or "both".
    static var openAtLaunch: String { get { d.string(forKey: "OpenAtLaunch") ?? "phone" } set { d.set(newValue, forKey: "OpenAtLaunch") } }
    static var showMenuBarItem: Bool { get { d.bool(forKey: "ShowMenuBarItem") } set { d.set(newValue, forKey: "ShowMenuBarItem") } }
    static var keepRunning: Bool { get { d.bool(forKey: "KeepRunning") } set { d.set(newValue, forKey: "KeepRunning") } }
    static var requireUnlock: Bool { get { d.bool(forKey: "RequireUnlock") } set { d.set(newValue, forKey: "RequireUnlock") } }
    static var syncClipboard: Bool { get { d.bool(forKey: "SyncClipboard") } set { d.set(newValue, forKey: "SyncClipboard") } }
    static var highQuality: Bool { get { d.bool(forKey: "HighQuality") } set { d.set(newValue, forKey: "HighQuality") } }
    static var appearance: String { get { d.string(forKey: "WindowAppearanceMode") ?? "system" } set { d.set(newValue, forKey: "WindowAppearanceMode") } }
    static var saveMessages: Bool { get { d.bool(forKey: "SaveMessagesOnMac") } set { d.set(newValue, forKey: "SaveMessagesOnMac") } }
    static var mutedPackages: Set<String> {
        get { Set(d.stringArray(forKey: "MutedPackages") ?? []) }
        set { d.set(newValue.sorted(), forKey: "MutedPackages") }
    }
    /// 30, 60 or 120.
    static var maxFPS: Int { get { d.integer(forKey: "MaxFrameRate") } set { d.set(newValue, forKey: "MaxFrameRate") } }
    static var batteryAlerts: Bool { get { d.bool(forKey: "BatteryAlerts") } set { d.set(newValue, forKey: "BatteryAlerts") } }
    static var autoCopyCodes: Bool { get { d.bool(forKey: "AutoCopyCodes") } set { d.set(newValue, forKey: "AutoCopyCodes") } }
    /// Not saved, so a pause never outlives the app.
    static var bannersPausedUntil = Date.distantPast
    static var savedWiFiAddress: String? { get { d.string(forKey: "SavedWirelessADBAddress") } set { d.set(newValue, forKey: "SavedWirelessADBAddress") } }
    /// Phones for which setting up the Connector has already been offered.
    static var offeredConnector: Set<String> {
        get { Set(d.stringArray(forKey: "OfferedConnector") ?? []) }
        set { d.set(newValue.sorted(), forKey: "OfferedConnector") }
    }
}

enum Branding {
    /// The app's name comes from Info.plist, so renaming the app is a one-line change in config.sh.
    static let appName = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Android Mirroring"
    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "3.1"
}
