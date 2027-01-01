import Cocoa
import MirrorCore
import WebKit

final class AppleStyledMessagesSyncView: NSViewController, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate {
    private var webView: WKWebView!
    private let spinner = NSProgressIndicator()
    private var hasLoaded = false
    private var savedFile: URL?
    private let failure = NSTextField(wrappingLabelWithString: "Couldn't open Google Messages. Check your internet connection, then choose File → Sync Now.")
    private var isDarkMode: Bool = false

    private static let safariUA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.3 Safari/605.1.15"

    override func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 820, height: 680))
        root.wantsLayer = true
        self.view = root

        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.preferences.javaScriptCanOpenWindowsAutomatically = true

        webView = WKWebView(frame: root.bounds, configuration: config)
        webView.autoresizingMask = [.width, .height]
        webView.customUserAgent = Self.safariUA
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.setValue(false, forKey: "drawsBackground")
        root.addSubview(webView)

        spinner.style = .spinning
        spinner.controlSize = .regular
        spinner.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(spinner)

        failure.isHidden = true
        failure.alignment = .center
        failure.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(failure)

        NSLayoutConstraint.activate([
            failure.centerXAnchor.constraint(equalTo: root.centerXAnchor),
            failure.centerYAnchor.constraint(equalTo: root.centerYAnchor),
            failure.widthAnchor.constraint(lessThanOrEqualToConstant: 340),
            spinner.centerXAnchor.constraint(equalTo: root.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: root.centerYAnchor)
        ])
    }

    func ensureLoaded(darkMode: Bool) {
        self.isDarkMode = darkMode
        updateContainerBackground()
        if !hasLoaded {
            hasLoaded = true
            spinner.isHidden = false
            spinner.startAnimation(nil)
            if let url = URL(string: "https://messages.google.com/web/conversations") {
                webView.load(URLRequest(url: url))
            }
        } else {
            injectAppleThemeCSS(darkMode: darkMode)
        }
    }

    func reload() {
        if hasLoaded {
            failure.isHidden = true
            // After a failed load there's no page to reload.
            if webView.url == nil { hasLoaded = false; ensureLoaded(darkMode: isDarkMode) } else { webView.reload() }
        } else {
            ensureLoaded(darkMode: isDarkMode)
        }
    }

    func setDarkMode(_ dark: Bool) {
        isDarkMode = dark
        updateContainerBackground()
        if hasLoaded {
            injectAppleThemeCSS(darkMode: dark)
        }
    }

    private func updateContainerBackground() {
        view.layer?.backgroundColor = isDarkMode
            ? NSColor(srgbRed: 0.075, green: 0.075, blue: 0.085, alpha: 1).cgColor
            : NSColor.white.cgColor
    }

    func triggerNewChat() {
        let js = """
        (function() {
            const btn = document.querySelector('a[href*="/conversations/new"], button[data-e2e-start-button], .start-chat-button');
            if (btn) btn.click();
        })();
        """
        webView.evaluateJavaScript(js, completionHandler: nil)
    }

    private func injectAppleThemeCSS(darkMode: Bool) {
        let bg = darkMode ? "#121214" : "#FFFFFF"
        let sidebarBg = darkMode ? "#1A1A1E" : "#F5F5F7"
        let surface = darkMode ? "#242428" : "#EFEFF1"
        let incomingBg = darkMode ? "#26262A" : "#E9E9EB"
        let incomingFg = darkMode ? "#F5F5F7" : "#111114"
        let outgoingBg = darkMode ? "#24B844" : "#28CD41"
        let selectedBg = darkMode ? "#0A84FF" : "#007AFF"
        let textPrimary = darkMode ? "#F5F5F7" : "#111114"
        let textSecondary = darkMode ? "#9A9AA2" : "#6E6E73"
        let border = darkMode ? "rgba(255,255,255,0.09)" : "rgba(0,0,0,0.08)"

        let css = """
        :root {
            color-scheme: \(darkMode ? "dark" : "light") !important;
            --gm-bg: \(bg);
            --gm-sidebar: \(sidebarBg);
            --gm-surface: \(surface);
            --gm-text: \(textPrimary);
            --gm-sub: \(textSecondary);
            --gm-border: \(border);
        }
        html, body, mw-app, mw-main-container, .main-content, mw-conversation-container, mws-conversation-container {
            background-color: \(bg) !important;
            color: \(textPrimary) !important;
            font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", "Helvetica Neue", sans-serif !important;
        }
        /* Frosted macOS Messages Sidebar */
        mw-main-nav, mws-conversations-list, .main-nav, .nav-header, .conversations-list-container {
            background-color: \(sidebarBg) !important;
            border-right: 1px solid \(border) !important;
        }
        /* Hide bulky web marketing banners */
        mw-banner, mws-banner, .promo-banner, .download-banner {
            display: none !important;
        }
        /* Conversation List Rows & Apple Blue Active Pill */
        mws-conversation-list-item, .list-item-container {
            border-radius: 11px !important;
            margin: 2px 8px !important;
        }
        mws-conversation-list-item a, mws-conversation-list-item .name, mws-conversation-list-item .snippet-text {
            color: \(textPrimary) !important;
        }
        mws-conversation-list-item .snippet-text, mws-conversation-list-item mws-relative-timestamp {
            color: \(textSecondary) !important;
        }
        mws-conversation-list-item[data-e2e-is-selected="true"] > *,
        mws-conversation-list-item .selected,
        .list-item-container.selected,
        a.list-item.selected {
            background-color: \(selectedBg) !important;
            border-radius: 11px !important;
            color: #FFFFFF !important;
        }
        mws-conversation-list-item .selected *,
        a.list-item.selected * {
            color: #FFFFFF !important;
        }
        /* Apple Green Outgoing Bubbles & Apple Gray Incoming Bubbles */
        mws-message-wrapper[is-outgoing="true"] .text-msg,
        mws-text-message-part .text-msg-content[is-outgoing="true"],
        .outgoing .text-msg,
        [data-e2e-is-outgoing="true"] .text-msg {
            background-color: \(outgoingBg) !important;
            color: #FFFFFF !important;
            border-radius: 18px 18px 4px 18px !important;
        }
        mws-message-wrapper[is-outgoing="true"] .text-msg *,
        .outgoing .text-msg * {
            color: #FFFFFF !important;
        }
        mws-message-wrapper[is-outgoing="false"] .text-msg,
        .incoming .text-msg,
        [data-e2e-is-outgoing="false"] .text-msg {
            background-color: \(incomingBg) !important;
            color: \(incomingFg) !important;
            border-radius: 18px 18px 18px 4px !important;
        }
        /* Rounded Apple Composer Bar & Search Pill */
        mws-autosize-textarea, .input-box, .compose-container, mws-message-compose .input-container {
            background-color: \(surface) !important;
            color: \(textPrimary) !important;
            border-radius: 18px !important;
            border: 1px solid \(border) !important;
        }
        textarea, input {
            color: \(textPrimary) !important;
            caret-color: \(selectedBg) !important;
        }
        /* Header bar */
        mws-header, .header-container, mw-conversation-header {
            background-color: \(bg) !important;
            border-bottom: 1px solid \(border) !important;
            color: \(textPrimary) !important;
        }
        /* QR Pairing card stays high-contrast scannable */
        mw-qr-code, .qr-code-wrapper, canvas {
            background-color: #FFFFFF !important;
            border-radius: 14px !important;
            padding: 8px !important;
        }
        """

        let escaped = css
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "`", with: "\\`")
        let js = """
        (function() {
            var id = 'apple-messages-skin-css';
            var style = document.getElementById(id);
            if (!style) {
                style = document.createElement('style');
                style.id = id;
                (document.head || document.documentElement).appendChild(style);
            }
            style.textContent = `\(escaped)`;
            document.documentElement.classList.toggle('dark-theme', \(darkMode ? "true" : "false"));
            document.body && document.body.setAttribute('theme', '\(darkMode ? "dark" : "light")');
        })();
        """
        webView.evaluateJavaScript(js, completionHandler: nil)
    }

    // MARK: WKNavigationDelegate

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        spinner.stopAnimation(nil)
        spinner.isHidden = true
        injectAppleThemeCSS(darkMode: isDarkMode)
        // Re-apply shortly after Angular hydrates DOM
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            guard let self = self else { return }
            self.injectAppleThemeCSS(darkMode: self.isDarkMode)
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        spinner.stopAnimation(nil)
        spinner.isHidden = true
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        spinner.stopAnimation(nil)
        spinner.isHidden = true
        if (error as NSError).code != NSURLErrorCancelled { failure.isHidden = webView.url != nil }
    }

    // MARK: WKUIDelegate

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = navigationAction.request.url {
            let host = url.host?.lowercased() ?? ""
            if host == "google.com" || host.hasSuffix(".google.com") {
                webView.load(navigationAction.request)
            } else {
                if ["http", "https", "mailto", "tel"].contains(url.scheme?.lowercased() ?? "") { NSWorkspace.shared.open(url) }
            }
        }
        return nil
    }

    // MARK: Saving attachments

    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        navigationResponse.canShowMIMEType ? .allow : .download
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        navigationAction.shouldPerformDownload ? .download : .allow
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) { download.delegate = self }
    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) { download.delegate = self }

    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String) async -> URL? {
        let folder = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        savedFile = folder.map { SharedFile.uniqueURL(in: $0, name: suggestedFilename) }
        return savedFile
    }

    func downloadDidFinish(_ download: WKDownload) {
        guard let url = savedFile else { return }
        FloatingBannerManager.shared.showMessage(title: "Saved to Downloads", body: url.lastPathComponent) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        }
    }

    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping ([URL]?) -> Void) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = parameters.allowsMultipleSelection
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.begin { response in
            completionHandler(response == .OK ? panel.urls : nil)
        }
    }
}
