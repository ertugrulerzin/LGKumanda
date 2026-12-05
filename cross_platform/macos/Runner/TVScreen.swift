import Cocoa
import FlutterMacOS
import WebKit

/// The TV as a second display: AirPlay "Use as separate display" (or a cable) adds a screen;
/// the page opened in the app is shown there full screen in a web view the app drives.
final class TVScreen: NSObject, WKNavigationDelegate, WKUIDelegate {
    private let channel: FlutterMethodChannel
    private weak var appWindow: NSWindow?
    private var window: NSWindow?
    private var webView: WKWebView?
    private var hint: NSTextField?
    private var script: String?
    private var reported: String?

    init(messenger: FlutterBinaryMessenger, window: NSWindow) {
        channel = FlutterMethodChannel(name: "lgkumanda/tvscreen", binaryMessenger: messenger)
        appWindow = window
        super.init()
        channel.setMethodCallHandler { [weak self] call, result in self?.handle(call, result) }
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
                                               name: NSWindow.didChangeScreenNotification, object: window)
    }

    /// A screen other than the one the app is on; a TV's name wins when there are several.
    private func target() -> NSScreen? {
        #if DEBUG
        // Test mode for a Mac with a single display: the "TV" is a small window on the main screen.
        if ProcessInfo.processInfo.environment["KUMANDA_TV_SCREEN_TEST"] == "1" { return NSScreen.main }
        #endif
        let home = appWindow?.screen ?? NSScreen.main
        let others = NSScreen.screens.filter { $0 != home }
        return others.first { $0.localizedName.localizedCaseInsensitiveContains("LG") || $0.localizedName.localizedCaseInsensitiveContains("TV") }
            ?? others.first
    }

    @objc private func screensChanged() {
        let screen = target()
        if let window, let screen {
            if window.frame != frame(on: screen) { window.setFrame(frame(on: screen), display: true) }
        } else if screen == nil {
            tearDown()
        }
        let name = screen?.localizedName
        if name != reported {
            reported = name
            channel.invokeMethod("display", arguments: name)
        }
    }

    private func tearDown() {
        webView?.stopLoading()
        window?.orderOut(nil)
        window = nil
        webView = nil
        hint = nil
    }

    private func frame(on screen: NSScreen) -> NSRect {
        #if DEBUG
        if ProcessInfo.processInfo.environment["KUMANDA_TV_SCREEN_TEST"] == "1" {
            return NSRect(x: screen.frame.maxX - 980, y: screen.frame.maxY - 600, width: 960, height: 540)
        }
        #endif
        return screen.frame
    }

    private func screenWindow() -> WKWebView? {
        if let webView { return webView }
        guard let screen = target() else { return nil }
        let window = NSWindow(contentRect: frame(on: screen), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.backgroundColor = .black
        window.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 1)
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        window.title = "Kumanda TV ekranı"
        window.setFrame(frame(on: screen), display: false)

        let configuration = WKWebViewConfiguration()
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        let size = frame(on: screen).size
        let web = WKWebView(frame: NSRect(origin: .zero, size: size), configuration: configuration)
        web.autoresizingMask = [.width, .height]
        web.navigationDelegate = self
        web.uiDelegate = self
        web.pageZoom = 1.25
        web.isHidden = true
        web.setAccessibilityElement(false)

        let label = NSTextField(labelWithString: "Kumanda\n\nWeb sayfasını uygulamada aç; burada tam ekran görünür.")
        label.alignment = .center
        label.font = .systemFont(ofSize: 34, weight: .medium)
        label.textColor = .white
        label.maximumNumberOfLines = 0
        label.translatesAutoresizingMaskIntoConstraints = false

        let root = NSView(frame: NSRect(origin: .zero, size: size))
        root.wantsLayer = true
        root.layer?.backgroundColor = NSColor.black.cgColor
        root.addSubview(label)
        root.addSubview(web)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: root.centerXAnchor),
            label.centerYAnchor.constraint(equalTo: root.centerYAnchor),
            label.widthAnchor.constraint(lessThanOrEqualTo: root.widthAnchor, multiplier: 0.8),
        ])
        window.contentView = root
        window.orderFrontRegardless()
        self.window = window
        self.webView = web
        self.hint = label
        return web
    }

    private func showWeb(_ web: WKWebView, userAgent: String?) {
        if let userAgent, !userAgent.isEmpty { web.customUserAgent = userAgent }
        web.isHidden = false
        hint?.isHidden = true
    }

    private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
        let args = call.arguments as? [String: Any] ?? [:]
        switch call.method {
        case "display":
            reported = target()?.localizedName
            result(reported)
        case "open":
            guard let raw = args["url"] as? String, let url = URL(string: raw), ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
                  let web = screenWindow() else {
                result(FlutterError(code: "unavailable", message: "TV ekranı yok.", details: nil)); return
            }
            if let quiet = args["script"] as? String, script == nil {
                script = quiet
                web.configuration.userContentController.addUserScript(
                    WKUserScript(source: quiet, injectionTime: .atDocumentStart, forMainFrameOnly: false))
            }
            showWeb(web, userAgent: args["userAgent"] as? String)
            web.load(URLRequest(url: url))
            result(true)
        case "html":
            guard let html = args["html"] as? String, let web = screenWindow() else {
                result(FlutterError(code: "unavailable", message: "TV ekranı yok.", details: nil)); return
            }
            showWeb(web, userAgent: args["userAgent"] as? String)
            web.loadHTMLString(html, baseURL: (args["baseUrl"] as? String).flatMap(URL.init(string:)))
            result(true)
        case "eval":
            guard let js = args["js"] as? String, let web = webView else { result(nil); return }
            web.evaluateJavaScript(js) { value, _ in result(value as? String) }
        case "close":
            webView?.load(URLRequest(url: URL(string: "about:blank")!))
            webView?.isHidden = true
            hint?.isHidden = false
            result(true)
        default:
            result(FlutterMethodNotImplemented)
        }
    }

    // Only web pages; no new windows on the TV.
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        let scheme = navigationAction.request.url?.scheme?.lowercased() ?? ""
        decisionHandler(["http", "https", "about", "blob", "data"].contains(scheme) ? .allow : .cancel)
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        nil
    }
}
