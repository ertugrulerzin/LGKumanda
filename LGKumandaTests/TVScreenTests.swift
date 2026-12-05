import WebKit
import XCTest
@testable import LGKumanda

final class TVScreenTests: XCTestCase {
    func testSameDocumentIgnoresOnlyTheFragment() {
        let a = URL(string: "https://example.com/film?id=1#top")!
        XCTAssertTrue(TVScreenSync.sameDocument(a, URL(string: "https://example.com/film?id=1")!))
        XCTAssertFalse(TVScreenSync.sameDocument(a, URL(string: "https://example.com/film?id=2")!))
        XCTAssertFalse(TVScreenSync.sameDocument(a, nil))
    }

    func testScrollScriptClampsTheShare() {
        XCTAssertTrue(TVScreenSync.scrollScript(0.5).hasSuffix("(0.5000)"))
        XCTAssertTrue(TVScreenSync.scrollScript(3).hasSuffix("(1.0000)"))
        XCTAssertTrue(TVScreenSync.scrollScript(-.infinity).hasSuffix("(0.0000)"))
        XCTAssertTrue(TVScreenSync.scrollScript(.nan).hasSuffix("(0.0000)"))
    }

    func testScrollStepsKeepTheRemainder() {
        var rest = 0.0
        XCTAssertEqual(TVScreenSync.scrollSteps(&rest, moved: 60, perStep: 100), 0)
        XCTAssertEqual(TVScreenSync.scrollSteps(&rest, moved: 60, perStep: 100), 1)
        XCTAssertEqual(rest, 20, accuracy: 0.001)
        XCTAssertEqual(TVScreenSync.scrollSteps(&rest, moved: -250, perStep: 100), -2)
        XCTAssertEqual(TVScreenSync.scrollSteps(&rest, moved: .nan, perStep: 100), 0)
    }

    func testCookiesFollowDomainPathAndSecurity() throws {
        func cookie(_ domain: String, path: String = "/", secure: Bool = false) throws -> HTTPCookie {
            var p: [HTTPCookiePropertyKey: Any] = [.domain: domain, .path: path, .name: "n" + domain + path, .value: "v"]
            if secure { p[.secure] = "TRUE" }
            return try XCTUnwrap(HTTPCookie(properties: p))
        }
        let all = [try cookie(".example.com"), try cookie("cdn.example.com", path: "/video"),
                   try cookie("other.com"), try cookie("example.com", secure: true), try cookie("cdn.example.com", path: "/admin")]
        let http = TVScreenSync.cookies(all, for: URL(string: "http://cdn.example.com/video/a.m3u8")!)
        XCTAssertEqual(Set(http.map(\.name)), ["n.example.com/", "ncdn.example.com/video"])
        let https = TVScreenSync.cookies(all, for: URL(string: "https://example.com/x")!)
        XCTAssertEqual(Set(https.map(\.name)), ["n.example.com/", "nexample.com/"])
    }

    func testPickPrefersThePressedVideoThenTheLatestStream() throws {
        let mp4 = try XCTUnwrap(WebVideo.parse(["url": "https://example.com/a.mp4"]))
        let hls = try XCTUnwrap(WebVideo.parse(["url": "https://example.com/b.m3u8"]))
        let later = try XCTUnwrap(WebVideo.parse(["url": "https://example.com/c.mp4"]))
        XCTAssertEqual(TVScreenSync.pick(pressed: mp4, found: [hls]), mp4)
        XCTAssertEqual(TVScreenSync.pick(pressed: nil, found: [mp4, hls, later]), hls)
        XCTAssertEqual(TVScreenSync.pick(pressed: nil, found: [mp4, later]), later)
        XCTAssertNil(TVScreenSync.pick(pressed: nil, found: []))
    }

    /// The TV page does not start videos by itself, and plays the largest one when asked,
    /// including inside a frame.
    @MainActor func testTVPageStaysQuietUntilAskedToPlay() async throws {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.mediaTypesRequiringUserActionForPlayback = []
        config.userContentController.addUserScript(WKUserScript(source: TVScreenScript.quiet, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 800, height: 600), configuration: config)
        defer { web.stopLoading() }
        let loaded = expectation(description: "loaded")
        let delegate = LoadWaiter { loaded.fulfill() }
        web.navigationDelegate = delegate
        web.loadHTMLString("""
        <video id=v style="width:400px;height:300px"></video>
        <script>
        var v = document.getElementById('v'); window.played = 0;
        v.play = function () { window.played++; this.dispatchEvent(new Event('play')); return Promise.resolve(); };
        v.pause = function () { window.paused = (window.paused || 0) + 1; };
        v.dispatchEvent(new Event('play'));
        </script>
        """, baseURL: URL(string: "https://example.com"))
        await fulfillment(of: [loaded], timeout: 10)
        let pausedBefore = try await web.evaluateJavaScript("window.paused || 0") as? Int
        XCTAssertEqual(pausedBefore, 1, "A page's own start is stopped")
        _ = try await web.evaluateJavaScript(TVScreenScript.playInPage)
        try await Task.sleep(for: .milliseconds(300))
        let played = try await web.evaluateJavaScript("window.played") as? Int
        let pausedAfter = try await web.evaluateJavaScript("window.paused || 0") as? Int
        XCTAssertEqual(played, 1)
        XCTAssertEqual(pausedAfter, 1, "A requested play is left alone")
    }
}

@MainActor private final class LoadWaiter: NSObject, WKNavigationDelegate {
    let done: () -> Void
    init(_ done: @escaping () -> Void) { self.done = done }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { done() }
}
