import XCTest

/// App Store screenshots from the DEBUG-only preview state (sample TV, nothing on the network) and,
/// for the AirPlay screen, sample pages served at STORE_WEB (see scripts/store-shots.sh, which also
/// turns on the simulator's second display and saves its picture at each "tv-" attachment).
/// Run on a 6.9-inch iPhone simulator; images are attached to the test result.
final class ScreenshotTests: XCTestCase {
    private var english: Bool { ProcessInfo.processInfo.environment["STORE_LANG"] == "en" }

    func testAppStoreScreenshots() {
        let app = XCUIApplication()
        app.launchEnvironment["UITEST_SCREENSHOTS"] = "1"
        app.launch()
        XCTAssertTrue(app.buttons["Sesi artır"].firstMatch.waitForExistence(timeout: 8))
        sleep(1)
        shot(app, "3-kumanda")
        app.tabBars.buttons["Uygulamalar"].tap(); sleep(1)
        shot(app, "4-uygulamalar")
        app.tabBars.buttons["Klavye"].tap(); sleep(1)
        shot(app, "5-klavye")
        app.tabBars.buttons["Cihazlar"].tap(); sleep(1)
        shot(app, "6-cihazlar")
    }

    /// The page on the phone and on the TV (AirPlay second screen), then a page video on the TV.
    func testAirPlayScreenshots() throws {
        let web = try XCTUnwrap(ProcessInfo.processInfo.environment["STORE_WEB"], "Set STORE_WEB to the sample site")
        let app = XCUIApplication()
        app.launchEnvironment["UITEST_PHONE_BROWSER"] = web + "/article.html" + (english ? "?en" : "")
        app.launch()
        let page = app.webViews["phoneBrowser"]
        let link = page.links.firstMatch
        XCTAssertTrue(link.waitForExistence(timeout: 15))
        sleep(4)
        shot(app, "1-web")
        mark("tv-1-web")
        link.tap()
        let play = page.buttons.firstMatch
        XCTAssertTrue(play.waitForExistence(timeout: 10))
        sleep(3)
        play.tap()
        XCTAssertTrue(app.buttons["tvVideoToggle"].waitForExistence(timeout: 10))
        sleep(5)
        shot(app, "2-video")
        mark("tv-2-video")
    }

    /// Walks through the app at a viewer's pace for a screen recording (scripts/store-video.sh).
    func testDemoVideo() throws {
        let web = try XCTUnwrap(ProcessInfo.processInfo.environment["STORE_WEB"], "Set STORE_WEB to the sample site")
        let app = XCUIApplication()
        app.launchEnvironment["UITEST_PHONE_BROWSER"] = web + "/article.html" + (english ? "?en" : "")
        app.launch()
        let page = app.webViews["phoneBrowser"]
        XCTAssertTrue(page.links.firstMatch.waitForExistence(timeout: 15))
        sleep(1)
        mark("start")   // the recording is cut from here
        sleep(2)
        page.swipeUp(); sleep(2)
        page.swipeDown(); sleep(2)
        page.links.firstMatch.tap(); sleep(3)
        page.buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["tvVideoToggle"].waitForExistence(timeout: 10))
        sleep(4)
        app.buttons["tvVideoToggle"].tap(); sleep(2)
        app.buttons["tvVideoToggle"].tap(); sleep(6)
    }

    private func shot(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// The TV picture is taken outside the test (simctl io), so the test pauses here while the
    /// script waits for this marker file.
    private func mark(_ name: String) {
        guard let dir = ProcessInfo.processInfo.environment["STORE_MARKS"] else { return }
        FileManager.default.createFile(atPath: dir + "/" + name, contents: nil)
        let done = dir + "/" + name + ".done"
        for _ in 0..<40 where !FileManager.default.fileExists(atPath: done) { usleep(250_000) }
    }
}
