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
    private func attach(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = name; shot.lifetime = .keepAlways; add(shot)
    }
}
