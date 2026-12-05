import AVFoundation
import SwiftUI
import UIKit
import WebKit

/// Website data shared by the phone's page and the page on the TV screen, so a sign-in or a
/// "verify you are human" check done on the phone also counts on the TV. Kept in memory only.
enum WebSession {
    @MainActor static let store = WKWebsiteDataStore.nonPersistent()
}

/// The TV as a second screen over AirPlay (Screen Mirroring): instead of a copy of the phone,
/// the TV shows the page the phone has open, full size, and plays its videos. The phone stays
/// the remote: links, typing and sign-ins happen there; the TV follows.
@MainActor @Observable final class TVScreen {
    static let shared = TVScreen()

    private(set) var isConnected = false
    /// True while the phone browser is open; otherwise the TV shows a short hint.
    var showsWeb = false
    /// A page video playing full screen on the TV, controlled from the phone.
    private(set) var video: TVScreenVideo?

    @ObservationIgnored private var page: WKWebView?
    @ObservationIgnored private var lastLoaded: URL?

    /// The TV's page; made on first use so a phone without a second screen never loads it.
    var webView: WKWebView {
        if let page { return page }
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = WebSession.store
        configuration.allowsInlineMediaPlayback = true
        configuration.allowsAirPlayForMediaPlayback = false
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.defaultWebpagePreferences.preferredContentMode = .desktop
        configuration.userContentController.addUserScript(WKUserScript(source: TVScreenScript.quiet, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.customUserAgent = BrowserAddress.webOSUserAgent
        view.isUserInteractionEnabled = false
        // The TV only shows; VoiceOver and touches stay with the phone's copy of the page.
        view.accessibilityElementsHidden = true
        view.pageZoom = 1.25
        view.navigationDelegate = guardian
        view.uiDelegate = guardian
        view.backgroundColor = .black
        page = view
        return view
    }
    @ObservationIgnored private let guardian = TVPageGuardian()

    func attach() { isConnected = true }
    func detach() {
        isConnected = false
        stopVideo()
        page?.stopLoading()
        page?.load(URLRequest(url: URL(string: "about:blank")!))
        lastLoaded = nil
    }

    /// Opens `url` on the TV unless it already shows it.
    func show(_ url: URL) {
        guard isConnected, ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return }
        if TVScreenSync.sameDocument(url, webView.url) || TVScreenSync.sameDocument(url, lastLoaded) { return }
        lastLoaded = url
        webView.load(URLRequest(url: url))
    }

    /// Scrolls the TV's page to the same share of its height as the phone's page.
    func scroll(to ratio: Double) {
        guard isConnected, page != nil, video == nil else { return }
        webView.evaluateJavaScript(TVScreenSync.scrollScript(ratio), completionHandler: nil)
    }

    func browserClosed() {
        showsWeb = false
        stopVideo()
        page?.stopLoading()
        page?.load(URLRequest(url: URL(string: "about:blank")!))
        lastLoaded = nil
    }

    /// Plays `source` full screen on the TV with the page's cookies; without an address the
    /// page's own player is started on the TV instead.
    func play(_ source: WebVideo?, page pageURL: URL?) async {
        guard isConnected else { return }
        guard let source else {
            webView.evaluateJavaScript(TVScreenScript.playInPage, completionHandler: nil)
            return
        }
        stopVideo()
        let cookies = TVScreenSync.cookies(await WebSession.store.httpCookieStore.allCookies(), for: source.url)
        var headers = ["User-Agent": BrowserAddress.webOSUserAgent]
        if let pageURL { headers["Referer"] = pageURL.absoluteString }
        let asset = AVURLAsset(url: source.url, options: [AVURLAssetHTTPCookiesKey: cookies, "AVURLAssetHTTPHeaderFieldsKey": headers])
        video = TVScreenVideo(title: source.title, item: AVPlayerItem(asset: asset))
        webView.evaluateJavaScript(TVScreenScript.pauseAll, completionHandler: nil)
    }

    func stopVideo() {
        video?.close()
        video = nil
    }
}

/// The TV page only shows; it never opens other apps, windows or downloads.
private final class TVPageGuardian: NSObject, WKNavigationDelegate, WKUIDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        let scheme = action.request.url?.scheme?.lowercased() ?? ""
        decisionHandler(["http", "https", "about", "blob", "data"].contains(scheme) ? .allow : .cancel)
    }
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? { nil }
}

/// A page video on the TV screen; its position is shown and set from the phone.
@MainActor @Observable final class TVScreenVideo {
    let title: String
    let player: AVPlayer
    private(set) var position: Double = 0
    private(set) var duration: Double = 0
    private(set) var isPlaying = true
    private(set) var failure: String?
    @ObservationIgnored private var timeObserver: Any?
    @ObservationIgnored private var statusObservation: NSKeyValueObservation?

    init(title: String, item: AVPlayerItem) {
        self.title = title
        player = AVPlayer(playerItem: item)
        player.allowsExternalPlayback = false
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.5, preferredTimescale: 600), queue: .main) { [weak self] time in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.position = time.seconds.isFinite ? time.seconds : 0
                let total = self.player.currentItem?.duration.seconds ?? 0
                self.duration = total.isFinite ? total : 0
                self.isPlaying = self.player.rate != 0
            }
        }
        statusObservation = item.observe(\.status) { [weak self] item, _ in
            guard item.status == .failed else { return }
            let reason = item.error?.localizedDescription ?? ""
            Task { @MainActor in self?.failure = "Video TV'de açılamadı. \(reason)" }
        }
        player.play()
    }

    /// Live streams have no length; they can be paused but not moved.
    var isLive: Bool { duration <= 0 }

    func toggle() {
        if player.rate == 0 { player.play(); isPlaying = true } else { player.pause(); isPlaying = false }
    }
    func seek(by seconds: Double) { seek(to: position + seconds) }
    func seek(to seconds: Double) {
        guard !isLive else { return }
        let target = min(max(0, seconds), duration)
        position = target
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }
    func close() {
        player.pause()
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        timeObserver = nil
        statusObservation = nil
        player.replaceCurrentItem(with: nil)
    }
}

/// Pure helpers, kept apart so they can be tested without a screen.
enum TVScreenSync {
    /// The same page apart from the fragment.
    static func sameDocument(_ a: URL?, _ b: URL?) -> Bool {
        guard let a, let b else { return false }
        var x = URLComponents(url: a, resolvingAgainstBaseURL: false), y = URLComponents(url: b, resolvingAgainstBaseURL: false)
        x?.fragment = nil; y?.fragment = nil
        return x?.url == y?.url && x != nil
    }

    static func scrollScript(_ ratio: Double) -> String {
        let r = ratio.isFinite ? min(max(ratio, 0), 1) : 0
        return "(function(r){var e=document.scrollingElement||document.documentElement;var m=Math.max(0,e.scrollHeight-window.innerHeight);window.scrollTo({top:Math.round(r*m),behavior:'instant'});})(\(String(format: "%.4f", r)))"
    }

    /// Cookies that would be sent to `url`.
    static func cookies(_ all: [HTTPCookie], for url: URL) -> [HTTPCookie] {
        guard let host = url.host?.lowercased() else { return [] }
        let secure = url.scheme?.lowercased() == "https"
        return all.filter { cookie in
            var domain = cookie.domain.lowercased()
            if domain.hasPrefix(".") { domain.removeFirst() }
            guard host == domain || host.hasSuffix("." + domain) else { return false }
            if cookie.isSecure && !secure { return false }
            if let expires = cookie.expiresDate, expires < Date() { return false }
            let path = url.path.isEmpty ? "/" : url.path
            return path.hasPrefix(cookie.path)
        }
    }

    /// Whole wheel steps for a scroll of `moved` CSS pixels; the rest is kept for the next one.
    static func scrollSteps(_ remainder: inout Double, moved: Double, perStep: Double) -> Int {
        guard moved.isFinite, perStep > 0 else { return 0 }
        remainder += moved
        let steps = Int(remainder / perStep)
        remainder -= Double(steps) * perStep
        return steps
    }

    /// The video to play on the TV after the user pressed play on the phone: the one that was
    /// pressed when its address is known, otherwise the stream the page loaded last.
    static func pick(pressed: WebVideo?, found: [WebVideo]) -> WebVideo? {
        if let pressed { return pressed }
        return found.last { $0.format == "HLS" } ?? found.last
    }
}

enum TVScreenScript {
    /// The TV page stays silent until the phone asks it to play: sites that start videos by
    /// themselves would otherwise play twice, once on each screen.
    static let quiet = """
    (function () {
      window.__kumandaPlay = false;
      document.addEventListener('play', function (e) {
        if (!window.__kumandaPlay && e.target && e.target.pause) { e.target.pause(); }
      }, true);
      window.addEventListener('message', function (e) {
        if (!e.data || e.data.kumanda !== 'play') return;
        window.__kumandaPlay = true;
        var best = null, size = 0;
        document.querySelectorAll('video').forEach(function (v) {
          var r = v.getBoundingClientRect(), s = r.width * r.height;
          if (s > size) { size = s; best = v; }
        });
        if (best) { best.muted = false; try { best.play(); } catch (_) {} }
        for (var i = 0; i < window.frames.length; i++) { try { window.frames[i].postMessage({kumanda:'play'}, '*'); } catch (_) {} }
      });
    })();
    """
    static let playInPage = "window.postMessage({kumanda:'play'}, '*');"
    static let pauseAll = "document.querySelectorAll('video,audio').forEach(function(v){try{v.pause()}catch(_){}});"
}

/// Connects the external-display scene (AirPlay Screen Mirroring) to the TV screen.
final class TVSceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: TVScreenView(screen: .shared))
        window.backgroundColor = .black
        window.isHidden = false
        self.window = window
        TVScreen.shared.attach()
    }
    func sceneDidDisconnect(_ scene: UIScene) {
        TVScreen.shared.detach()
        window = nil
    }
}

/// What the TV shows: the page, a page video, or how to start.
struct TVScreenView: View {
    let screen: TVScreen
    var body: some View {
        ZStack {
            Color.black
            if screen.showsWeb { TVPageHost(webView: screen.webView) }
            else {
                VStack(spacing: 18) {
                    Image(systemName: "globe").font(.system(size: 72)).foregroundStyle(.white.opacity(0.8))
                    Text("Kumanda").font(.system(size: 44, weight: .semibold)).foregroundStyle(.white)
                    Text("Telefonda Web'i aç; açtığın sayfa burada görünür.")
                        .font(.system(size: 28)).foregroundStyle(.white.opacity(0.7))
                }
            }
            if let video = screen.video {
                Color.black
                TVVideoLayer(player: video.player)
                if let failure = video.failure {
                    Text(failure).font(.system(size: 28)).foregroundStyle(.white).padding(40)
                }
            }
        }.ignoresSafeArea()
    }
}

private struct TVPageHost: UIViewRepresentable {
    let webView: WKWebView
    func makeUIView(context: Context) -> UIView {
        let host = UIView()
        host.backgroundColor = .black
        webView.removeFromSuperview()
        webView.frame = host.bounds
        webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        host.addSubview(webView)
        return host
    }
    func updateUIView(_ uiView: UIView, context: Context) {
        if webView.superview !== uiView {
            webView.removeFromSuperview()
            webView.frame = uiView.bounds
            uiView.addSubview(webView)
        }
    }
}

private struct TVVideoLayer: UIViewRepresentable {
    let player: AVPlayer
    final class LayerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }
    func makeUIView(context: Context) -> LayerView {
        let view = LayerView()
        view.backgroundColor = .black
        view.playerLayer.videoGravity = .resizeAspect
        view.playerLayer.player = player
        return view
    }
    func updateUIView(_ uiView: LayerView, context: Context) { uiView.playerLayer.player = player }
}
