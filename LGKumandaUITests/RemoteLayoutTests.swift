import XCTest

final class RemoteLayoutTests: XCTestCase {
    /// Everyday keys fit on one screen without scrolling; the rest open from "Daha fazla".
    func testOneScreenRemoteAndMoreKeys() {
        let app = XCUIApplication()
        app.launchEnvironment["UITEST_SCREENSHOTS"] = "1"
        app.launch()
        XCTAssertTrue(app.buttons["Sesi artır"].firstMatch.waitForExistence(timeout: 8))
        for label in ["tvPower", "remoteMore"] { XCTAssertTrue(app.buttons[label].isHittable, label) }
        for label in ["Ana ekran", "İleri sar", "Geri sar"] { XCTAssertTrue(app.buttons[label].isHittable, label) }
        attach(app, "kumanda")
        app.buttons["remoteMore"].tap()
        XCTAssertTrue(app.navigationBars["Tüm tuşlar"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["Rehber"].exists)
        attach(app, "tum-tuslar")
        app.navigationBars["Tüm tuşlar"].buttons["Bitti"].tap()
        XCTAssertTrue(app.buttons["remoteMore"].waitForExistence(timeout: 3))
    }
    /// A banner that loads after the first layout must not cover any key (iPhone 14 Pro / 16 height).
    func testLateAdDoesNotCoverKeys() {
        let app = XCUIApplication()
        app.launchEnvironment["UITEST_SCREENSHOTS"] = "1"
        app.launchEnvironment["UITEST_FAKE_AD"] = "1"
        // A paired box adds the TV/box chips row: the fullest remote screen.
        app.launchArguments += ["-androidTVBox", "<7b22686f7374223a20223139322e302e322e3130222c20226e616d65223a2022546976696275222c2022696e7075744944223a202248444d495f33222c2022706169726564223a20747275657d>"]
        app.launch()
        let ad = app.otherElements["fakeAd"]
        XCTAssertTrue(app.buttons["Sesi artır"].firstMatch.waitForExistence(timeout: 8))
        let deadline = Date().addingTimeInterval(8)
        while (!ad.exists || ad.frame.height < 50), Date() < deadline { usleep(250_000) }
        XCTAssertGreaterThan(ad.frame.height, 50, "the stand-in ad did not appear")
        sleep(1)
        attach(app, "gec-reklam")
        for label in ["Geri sar", "Oynat", "Duraklat", "İleri sar", "Ana ekran"] {
            let key = app.buttons[label]
            XCTAssertLessThanOrEqual(key.frame.maxY, ad.frame.minY + 0.5, "\(label) is under the ad")
        }
    }
    /// Devices → "Kayıtları paylaş" opens the system share sheet with the log file.
    func testShareLogsOpensShareSheet() {
        let app = XCUIApplication()
        app.launchEnvironment["UITEST_SCREENSHOTS"] = "1"
        app.launch()
        app.tabBars.buttons["Cihazlar"].tap()
        let share = app.buttons["shareLogs"]
        for _ in 0..<6 where !share.isHittable { app.swipeUp() }
        share.tap()
        let sheet = app.otherElements["ActivityListView"]
        XCTAssertTrue(sheet.waitForExistence(timeout: 5) || app.navigationBars["UIActivityContentView"].waitForExistence(timeout: 2))
        attach(app, "kayit-paylas")
    }
    /// The photo and video screen opens from the remote's toolbar with the system picker button.
    func testCastScreenOpensFromTheRemote() {
        let app = XCUIApplication()
        app.launchEnvironment["UITEST_SCREENSHOTS"] = "1"
        app.launch()
        XCTAssertTrue(app.buttons["remoteCast"].waitForExistence(timeout: 8))
        app.buttons["remoteCast"].tap()
        XCTAssertTrue(app.navigationBars["Fotoğraf ve video"].waitForExistence(timeout: 3))
        // Photos come straight from the library; the first run asks for access.
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for label in ["Allow Full Access", "Tam Erişime İzin Ver"] where springboard.buttons[label].waitForExistence(timeout: 2) {
            springboard.buttons[label].tap()
        }
        XCTAssertTrue(app.buttons["Fotoğraf"].firstMatch.waitForExistence(timeout: 5))
        attach(app, "fotograf-video")
        app.buttons["Fotoğraf"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Durdur"].waitForExistence(timeout: 5), "the now-showing bar appears")
        attach(app, "fotograf-gonderiliyor")
        app.buttons["Dosyalar"].tap()
        XCTAssertTrue(app.buttons["castFiles"].waitForExistence(timeout: 3))
        attach(app, "dosyalar")
        app.navigationBars["Fotoğraf ve video"].buttons["Bitti"].tap()
        XCTAssertTrue(app.buttons["remoteCast"].waitForExistence(timeout: 3))
    }
    private func attach(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = name; shot.lifetime = .keepAlways; add(shot)
        // Local review: TEST_RUNNER_KUMANDA_SHOTS=<folder> also writes the picture there.
        if let folder = ProcessInfo.processInfo.environment["KUMANDA_SHOTS"] {
            try? app.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: folder).appendingPathComponent(name + ".png"))
        }
    }
}
