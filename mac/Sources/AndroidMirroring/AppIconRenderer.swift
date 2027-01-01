import Cocoa
import MirrorCore

struct AndroidAppVisual {
    let displayName: String
    let symbol: String
    let bgTop: NSColor
    let bgBottom: NSColor
    let fgColor: NSColor
    let isMessaging: Bool
}

final class AppIconRenderer {
    static let shared = AppIconRenderer()
    private var imageCache: [String: NSImage] = [:]
    private var realIcons: [String: NSImage] = [:]
    private let iconCacheDir: URL
    private let realIconDir: URL

    private init() {
        let tmp = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("AndroidMirroringAppIcons", isDirectory: true)
        try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        self.iconCacheDir = tmp
        realIconDir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("AndroidMirroring/Icons", isDirectory: true)
        try? FileManager.default.createDirectory(at: realIconDir, withIntermediateDirectories: true)
    }

    /// The app's own icon, sent by the Connector. Until it arrives, a drawn one stands in.
    func setRealIcon(_ png: Data, for package: String) {
        guard let image = NSImage(data: png) else { return }
        realIcons[package] = image
        if let url = realIconURL(package) { try? png.write(to: url) }
        imageCache = imageCache.filter { !$0.key.hasPrefix(package + "_") }
        NotificationCenter.default.post(name: .phoneIconsDidChange, object: nil)
    }

    private func realIconURL(_ package: String) -> URL? {
        // The name comes from the phone and becomes a file name.
        guard package.range(of: "^[A-Za-z0-9_.]{1,200}$", options: .regularExpression) != nil, !package.hasPrefix(".") else { return nil }
        return realIconDir.appendingPathComponent(package + ".png")
    }

    private func realIcon(for package: String) -> NSImage? {
        if let icon = realIcons[package] { return icon }
        ConnectorManager.shared.loadIcon(for: package) // refreshes a saved icon once per connection
        guard let url = realIconURL(package), let icon = NSImage(contentsOf: url) else { return nil }
        realIcons[package] = icon
        return icon
    }

    static let knownApps: [String: AndroidAppVisual] = [
        "com.google.android.apps.messaging": AndroidAppVisual(
            displayName: "Messages", symbol: "message.fill",
            bgTop: NSColor(srgbRed: 0.25, green: 0.89, blue: 0.39, alpha: 1),
            bgBottom: NSColor(srgbRed: 0.10, green: 0.72, blue: 0.26, alpha: 1),
            fgColor: .white, isMessaging: true
        ),
        "com.samsung.android.messaging": AndroidAppVisual(
            displayName: "Messages", symbol: "message.fill",
            bgTop: NSColor(srgbRed: 0.25, green: 0.89, blue: 0.39, alpha: 1),
            bgBottom: NSColor(srgbRed: 0.10, green: 0.72, blue: 0.26, alpha: 1),
            fgColor: .white, isMessaging: true
        ),
        "com.discord": AndroidAppVisual(
            displayName: "Discord", symbol: "bubble.left.and.bubble.right.fill",
            bgTop: NSColor(srgbRed: 0.42, green: 0.47, blue: 0.99, alpha: 1),
            bgBottom: NSColor(srgbRed: 0.31, green: 0.36, blue: 0.88, alpha: 1),
            fgColor: .white, isMessaging: true
        ),
        "com.instagram.android": AndroidAppVisual(
            displayName: "Instagram", symbol: "camera.fill",
            bgTop: NSColor(srgbRed: 0.95, green: 0.26, blue: 0.56, alpha: 1),
            bgBottom: NSColor(srgbRed: 0.98, green: 0.55, blue: 0.20, alpha: 1),
            fgColor: .white, isMessaging: true
        ),
        "com.snapchat.android": AndroidAppVisual(
            displayName: "Snapchat", symbol: "sparkles",
            bgTop: NSColor(srgbRed: 1.0, green: 0.96, blue: 0.12, alpha: 1),
            bgBottom: NSColor(srgbRed: 0.98, green: 0.88, blue: 0.04, alpha: 1),
            fgColor: NSColor(srgbRed: 0.10, green: 0.10, blue: 0.12, alpha: 1), isMessaging: true
        ),
        "com.whatsapp": AndroidAppVisual(
            displayName: "WhatsApp", symbol: "phone.bubble.fill",
            bgTop: NSColor(srgbRed: 0.22, green: 0.88, blue: 0.45, alpha: 1),
            bgBottom: NSColor(srgbRed: 0.10, green: 0.68, blue: 0.32, alpha: 1),
            fgColor: .white, isMessaging: true
        ),
        "org.telegram.messenger": AndroidAppVisual(
            displayName: "Telegram", symbol: "paperplane.fill",
            bgTop: NSColor(srgbRed: 0.22, green: 0.74, blue: 0.98, alpha: 1),
            bgBottom: NSColor(srgbRed: 0.11, green: 0.56, blue: 0.88, alpha: 1),
            fgColor: .white, isMessaging: true
        ),
        "org.thoughtcrime.securesms": AndroidAppVisual(
            displayName: "Signal", symbol: "lock.shield.fill",
            bgTop: NSColor(srgbRed: 0.28, green: 0.54, blue: 0.98, alpha: 1),
            bgBottom: NSColor(srgbRed: 0.16, green: 0.38, blue: 0.86, alpha: 1),
            fgColor: .white, isMessaging: true
        ),
        "com.facebook.orca": AndroidAppVisual(
            displayName: "Messenger", symbol: "bolt.horizontal.circle.fill",
            bgTop: NSColor(srgbRed: 0.62, green: 0.34, blue: 1.0, alpha: 1),
            bgBottom: NSColor(srgbRed: 0.12, green: 0.56, blue: 1.0, alpha: 1),
            fgColor: .white, isMessaging: true
        ),
        "com.Slack": AndroidAppVisual(
            displayName: "Slack", symbol: "number",
            bgTop: NSColor(srgbRed: 0.42, green: 0.15, blue: 0.44, alpha: 1),
            bgBottom: NSColor(srgbRed: 0.28, green: 0.08, blue: 0.30, alpha: 1),
            fgColor: .white, isMessaging: true
        ),
        "com.tencent.mm": AndroidAppVisual(
            displayName: "WeChat", symbol: "ellipsis.message.fill",
            bgTop: NSColor(srgbRed: 0.16, green: 0.82, blue: 0.36, alpha: 1),
            bgBottom: NSColor(srgbRed: 0.08, green: 0.64, blue: 0.24, alpha: 1),
            fgColor: .white, isMessaging: true
        ),
        "com.kakao.talk": AndroidAppVisual(
            displayName: "KakaoTalk", symbol: "quote.bubble.fill",
            bgTop: NSColor(srgbRed: 0.99, green: 0.89, blue: 0.12, alpha: 1),
            bgBottom: NSColor(srgbRed: 0.95, green: 0.80, blue: 0.05, alpha: 1),
            fgColor: NSColor(srgbRed: 0.22, green: 0.14, blue: 0.08, alpha: 1), isMessaging: true
        ),
        "com.twitter.android": AndroidAppVisual(
            displayName: "X", symbol: "xmark",
            bgTop: NSColor(srgbRed: 0.16, green: 0.16, blue: 0.18, alpha: 1),
            bgBottom: NSColor(srgbRed: 0.04, green: 0.04, blue: 0.05, alpha: 1),
            fgColor: .white, isMessaging: true
        ),
        "com.google.android.gm": AndroidAppVisual(
            displayName: "Gmail", symbol: "envelope.fill",
            bgTop: NSColor(srgbRed: 0.96, green: 0.31, blue: 0.26, alpha: 1),
            bgBottom: NSColor(srgbRed: 0.82, green: 0.18, blue: 0.16, alpha: 1),
            fgColor: .white, isMessaging: false
        ),
        "com.google.android.dialer": AndroidAppVisual(
            displayName: "Phone", symbol: "phone.fill",
            bgTop: NSColor(srgbRed: 0.22, green: 0.86, blue: 0.44, alpha: 1),
            bgBottom: NSColor(srgbRed: 0.10, green: 0.68, blue: 0.30, alpha: 1),
            fgColor: .white, isMessaging: false
        ),
        "com.google.android.calendar": AndroidAppVisual(
            displayName: "Calendar", symbol: "calendar",
            bgTop: NSColor(srgbRed: 0.24, green: 0.56, blue: 0.98, alpha: 1),
            bgBottom: NSColor(srgbRed: 0.12, green: 0.38, blue: 0.86, alpha: 1),
            fgColor: .white, isMessaging: false
        ),
        "com.google.android.youtube": AndroidAppVisual(
            displayName: "YouTube", symbol: "play.fill",
            bgTop: NSColor(srgbRed: 0.99, green: 0.16, blue: 0.16, alpha: 1),
            bgBottom: NSColor(srgbRed: 0.82, green: 0.06, blue: 0.08, alpha: 1),
            fgColor: .white, isMessaging: false
        ),
        "com.spotify.music": AndroidAppVisual(
            displayName: "Spotify", symbol: "music.note",
            bgTop: NSColor(srgbRed: 0.16, green: 0.86, blue: 0.42, alpha: 1),
            bgBottom: NSColor(srgbRed: 0.09, green: 0.66, blue: 0.28, alpha: 1),
            fgColor: .white, isMessaging: false
        ),
        "com.dd.doordash": AndroidAppVisual(
            displayName: "DoorDash", symbol: "bag.fill",
            bgTop: NSColor(srgbRed: 0.99, green: 0.24, blue: 0.14, alpha: 1),
            bgBottom: NSColor(srgbRed: 0.84, green: 0.12, blue: 0.06, alpha: 1),
            fgColor: .white, isMessaging: false
        ),
        "com.amazon.mShop.android.shopping": AndroidAppVisual(
            displayName: "Amazon", symbol: "shippingbox.fill",
            bgTop: NSColor(srgbRed: 0.99, green: 0.65, blue: 0.14, alpha: 1),
            bgBottom: NSColor(srgbRed: 0.88, green: 0.48, blue: 0.05, alpha: 1),
            fgColor: .white, isMessaging: false
        ),
        "com.ubercab": AndroidAppVisual(
            displayName: "Uber", symbol: "car.fill",
            bgTop: NSColor(srgbRed: 0.18, green: 0.19, blue: 0.22, alpha: 1),
            bgBottom: NSColor(srgbRed: 0.06, green: 0.06, blue: 0.08, alpha: 1),
            fgColor: .white, isMessaging: false
        ),
        "com.reddit.frontpage": AndroidAppVisual(
            displayName: "Reddit", symbol: "bubble.middle.bottom.fill",
            bgTop: NSColor(srgbRed: 1.0, green: 0.34, blue: 0.10, alpha: 1),
            bgBottom: NSColor(srgbRed: 0.86, green: 0.20, blue: 0.04, alpha: 1),
            fgColor: .white, isMessaging: false
        ),
        "com.zhiliaoapp.musically": AndroidAppVisual(
            displayName: "TikTok", symbol: "music.note.tv.fill",
            bgTop: NSColor(srgbRed: 0.14, green: 0.14, blue: 0.18, alpha: 1),
            bgBottom: NSColor(srgbRed: 0.04, green: 0.04, blue: 0.06, alpha: 1),
            fgColor: NSColor(srgbRed: 0.99, green: 0.22, blue: 0.45, alpha: 1), isMessaging: false
        ),
        "com.roblox.client": AndroidAppVisual(
            displayName: "Roblox", symbol: "gamecontroller.fill",
            bgTop: NSColor(srgbRed: 0.24, green: 0.56, blue: 0.98, alpha: 1),
            bgBottom: NSColor(srgbRed: 0.14, green: 0.36, blue: 0.82, alpha: 1),
            fgColor: .white, isMessaging: false
        ),
        "com.google.android.deskclock": AndroidAppVisual(
            displayName: "Clock", symbol: "alarm.fill",
            bgTop: NSColor(srgbRed: 0.26, green: 0.58, blue: 0.98, alpha: 1),
            bgBottom: NSColor(srgbRed: 0.14, green: 0.38, blue: 0.84, alpha: 1),
            fgColor: .white, isMessaging: false
        ),
        "com.google.android.apps.maps": AndroidAppVisual(
            displayName: "Maps", symbol: "map.fill",
            bgTop: NSColor(srgbRed: 0.24, green: 0.78, blue: 0.46, alpha: 1),
            bgBottom: NSColor(srgbRed: 0.14, green: 0.58, blue: 0.34, alpha: 1),
            fgColor: .white, isMessaging: false
        ),
        "com.google.android.apps.photos": AndroidAppVisual(
            displayName: "Photos", symbol: "photo.fill",
            bgTop: NSColor(srgbRed: 0.96, green: 0.44, blue: 0.32, alpha: 1),
            bgBottom: NSColor(srgbRed: 0.24, green: 0.54, blue: 0.96, alpha: 1),
            fgColor: .white, isMessaging: false
        )
    ]

    func visual(for packageName: String) -> AndroidAppVisual {
        if let exact = Self.knownApps[packageName] {
            return exact
        }
        let lower = packageName.lowercased()
        let name = Self.prettifyPackage(packageName)

        // Smart category inference for ANY Android app
        if lower.contains("mail") || lower.contains("outlook") || lower.contains("inbox") {
            return AndroidAppVisual(displayName: name, symbol: "envelope.fill",
                                    bgTop: NSColor(srgbRed: 0.24, green: 0.58, blue: 0.98, alpha: 1),
                                    bgBottom: NSColor(srgbRed: 0.12, green: 0.40, blue: 0.86, alpha: 1),
                                    fgColor: .white, isMessaging: false)
        }
        if lower.contains("chat") || lower.contains("msg") || lower.contains("messag") || lower.contains("sms") {
            return AndroidAppVisual(displayName: name, symbol: "message.fill",
                                    bgTop: NSColor(srgbRed: 0.24, green: 0.84, blue: 0.44, alpha: 1),
                                    bgBottom: NSColor(srgbRed: 0.12, green: 0.66, blue: 0.30, alpha: 1),
                                    fgColor: .white, isMessaging: true)
        }
        if lower.contains("bank") || lower.contains("pay") || lower.contains("venmo") || lower.contains("cash") || lower.contains("chase") || lower.contains("wallet") {
            return AndroidAppVisual(displayName: name, symbol: "creditcard.fill",
                                    bgTop: NSColor(srgbRed: 0.16, green: 0.72, blue: 0.52, alpha: 1),
                                    bgBottom: NSColor(srgbRed: 0.08, green: 0.52, blue: 0.38, alpha: 1),
                                    fgColor: .white, isMessaging: false)
        }
        if lower.contains("weather") {
            return AndroidAppVisual(displayName: name, symbol: "cloud.sun.fill",
                                    bgTop: NSColor(srgbRed: 0.32, green: 0.72, blue: 0.99, alpha: 1),
                                    bgBottom: NSColor(srgbRed: 0.16, green: 0.50, blue: 0.90, alpha: 1),
                                    fgColor: .white, isMessaging: false)
        }
        if lower.contains("food") || lower.contains("eat") || lower.contains("pizza") || lower.contains("chipotle") || lower.contains("panda") || lower.contains("subway") || lower.contains("mcdonald") || lower.contains("deliver") {
            return AndroidAppVisual(displayName: name, symbol: "fork.knife",
                                    bgTop: NSColor(srgbRed: 0.98, green: 0.48, blue: 0.20, alpha: 1),
                                    bgBottom: NSColor(srgbRed: 0.86, green: 0.30, blue: 0.10, alpha: 1),
                                    fgColor: .white, isMessaging: false)
        }
        if lower.contains("music") || lower.contains("audio") || lower.contains("podcast") {
            return AndroidAppVisual(displayName: name, symbol: "music.note",
                                    bgTop: NSColor(srgbRed: 0.96, green: 0.28, blue: 0.48, alpha: 1),
                                    bgBottom: NSColor(srgbRed: 0.78, green: 0.14, blue: 0.36, alpha: 1),
                                    fgColor: .white, isMessaging: false)
        }
        if lower.contains("game") || lower.contains("play") || lower.contains("chess") {
            return AndroidAppVisual(displayName: name, symbol: "gamecontroller.fill",
                                    bgTop: NSColor(srgbRed: 0.56, green: 0.38, blue: 0.98, alpha: 1),
                                    bgBottom: NSColor(srgbRed: 0.38, green: 0.22, blue: 0.82, alpha: 1),
                                    fgColor: .white, isMessaging: false)
        }
        if lower.contains("shop") || lower.contains("store") || lower.contains("target") || lower.contains("walmart") {
            return AndroidAppVisual(displayName: name, symbol: "cart.fill",
                                    bgTop: NSColor(srgbRed: 0.96, green: 0.56, blue: 0.16, alpha: 1),
                                    bgBottom: NSColor(srgbRed: 0.82, green: 0.38, blue: 0.08, alpha: 1),
                                    fgColor: .white, isMessaging: false)
        }
        if lower.contains("call") || lower.contains("dialer") || lower.contains("phone") {
            return AndroidAppVisual(displayName: name, symbol: "phone.fill",
                                    bgTop: NSColor(srgbRed: 0.22, green: 0.84, blue: 0.42, alpha: 1),
                                    bgBottom: NSColor(srgbRed: 0.10, green: 0.66, blue: 0.28, alpha: 1),
                                    fgColor: .white, isMessaging: false)
        }

        // Deterministic pleasant palette for any other app
        let palettes: [(NSColor, NSColor)] = [
            (NSColor(srgbRed: 0.26, green: 0.62, blue: 0.98, alpha: 1), NSColor(srgbRed: 0.14, green: 0.42, blue: 0.86, alpha: 1)),
            (NSColor(srgbRed: 0.64, green: 0.40, blue: 0.96, alpha: 1), NSColor(srgbRed: 0.46, green: 0.24, blue: 0.82, alpha: 1)),
            (NSColor(srgbRed: 0.18, green: 0.78, blue: 0.72, alpha: 1), NSColor(srgbRed: 0.10, green: 0.58, blue: 0.56, alpha: 1)),
            (NSColor(srgbRed: 0.96, green: 0.46, blue: 0.34, alpha: 1), NSColor(srgbRed: 0.82, green: 0.28, blue: 0.22, alpha: 1)),
            (NSColor(srgbRed: 0.94, green: 0.66, blue: 0.22, alpha: 1), NSColor(srgbRed: 0.80, green: 0.46, blue: 0.10, alpha: 1))
        ]
        let pair = palettes[Int(stableHash(packageName) % UInt64(palettes.count))]
        return AndroidAppVisual(displayName: name, symbol: "bell.fill", bgTop: pair.0, bgBottom: pair.1, fgColor: .white, isMessaging: false)
    }

    func iconImage(for packageName: String, size: CGFloat = 80) -> NSImage {
        let cacheKey = "\(packageName)_\(Int(size))"
        if let cached = imageCache[cacheKey] { return cached }
        if let real = realIcon(for: packageName), let sized = real.copy() as? NSImage {
            sized.size = NSSize(width: size, height: size)
            imageCache[cacheKey] = sized
            return sized
        }

        let vis = visual(for: packageName)
        let px = Int(size * 2)
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        )!
        rep.size = NSSize(width: size, height: size)

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSGraphicsContext.current?.shouldAntialias = true

        let rect = NSRect(x: 1, y: 1, width: size - 2, height: size - 2)
        let radius = rect.width * 0.24
        let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
        let grad = NSGradient(starting: vis.bgTop, ending: vis.bgBottom)!
        grad.draw(in: path, angle: -90)

        // Subtle glass highlight
        NSGraphicsContext.current?.saveGraphicsState()
        path.addClip()
        let sheen = NSRect(x: rect.minX - rect.width * 0.15, y: rect.midY + rect.height * 0.1, width: rect.width * 1.3, height: rect.height * 0.65)
        let sGrad = NSGradient(starting: NSColor.white.withAlphaComponent(0.22), ending: NSColor.clear)!
        sGrad.draw(in: NSBezierPath(ovalIn: sheen), relativeCenterPosition: .zero)
        NSGraphicsContext.current?.restoreGraphicsState()

        NSColor.white.withAlphaComponent(0.18).setStroke()
        path.lineWidth = max(1, size * 0.018)
        path.stroke()

        // Crisp tinted SF Symbol centered inside the squircle
        let symCfg = NSImage.SymbolConfiguration(pointSize: size * 0.44, weight: .semibold)
            .applying(NSImage.SymbolConfiguration(paletteColors: [vis.fgColor]))
        if let symImg = NSImage(systemSymbolName: vis.symbol, accessibilityDescription: vis.displayName)?.withSymbolConfiguration(symCfg) {
            let sz = symImg.size
            let drawRect = NSRect(
                x: (size - sz.width) / 2,
                y: (size - sz.height) / 2,
                width: sz.width,
                height: sz.height
            )
            symImg.draw(in: drawRect, from: .zero, operation: .sourceOver, fraction: 1.0)
        }

        NSGraphicsContext.restoreGraphicsState()

        let img = NSImage(size: NSSize(width: size, height: size))
        img.addRepresentation(rep)
        imageCache[cacheKey] = img
        return img
    }

    func writeAttachmentPNG(for packageName: String) -> URL? {
        let img = iconImage(for: packageName, size: 64)
        guard let tiff = img.tiffRepresentation,
              let bmp = NSBitmapImageRep(data: tiff),
              let png = bmp.representation(using: .png, properties: [:]) else { return nil }
        let safePkg = packageName.replacingOccurrences(of: "[^a-zA-Z0-9._-]", with: "_", options: .regularExpression)
        let url = iconCacheDir.appendingPathComponent("\(safePkg)_\(UUID().uuidString.prefix(8)).png")
        do {
            try png.write(to: url)
            return url
        } catch {
            return nil
        }
    }

    static func prettifyPackage(_ pkg: String) -> String {
        let ignore: Set<String> = ["com", "org", "net", "io", "android", "google", "app", "apps", "client", "mobile", "free", "pro"]
        let parts = pkg.components(separatedBy: ".").filter { !$0.isEmpty }
        let best = parts.last(where: { !ignore.contains($0.lowercased()) }) ?? parts.last ?? pkg
        return best.prefix(1).uppercased() + best.dropFirst()
    }
}
