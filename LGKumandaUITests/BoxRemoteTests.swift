import XCTest

final class BoxRemoteTests: XCTestCase {
    /// A paired box gets its own tab next to TV; the box remote fits on one screen.
    func testTivibuRemoteLayout() {
        let app = XCUIApplication()
        // Seed a paired box (TEST-NET address, never reachable) through the defaults argument domain.
        app.launchArguments += ["-androidTVBox", "<7b22686f7374223a20223139322e302e322e3130222c20226e616d65223a2022546976696275222c2022696e7075744944223a202248444d495f33222c2022706169726564223a20747275657d>"]
        app.launch()
        let boxTab = app.buttons["remoteTarget.box"]
        XCTAssertTrue(boxTab.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["remoteTarget.add"].exists)
        boxTab.tap()
        let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = "box-tab"; shot.lifetime = .keepAlways; add(shot)
        // Everyday keys fit on one screen; numbers and settings are in "Daha fazla".
        XCTAssertTrue(app.staticTexts["boxStatus"].waitForExistence(timeout: 3) || app.otherElements["boxStatus"].exists)
        XCTAssertTrue(app.buttons["boxPlayPause"].isHittable)
        XCTAssertTrue(app.buttons["boxApps"].isHittable)
        app.buttons["boxApps"].tap()
        XCTAssertTrue(app.buttons["boxApp.YouTube"].waitForExistence(timeout: 3))
        app.navigationBars["Uygulamalar"].buttons["Bitti"].tap()
        app.buttons["boxMore"].tap()
        XCTAssertTrue(app.buttons["boxDigit1"].waitForExistence(timeout: 3))
        app.buttons["boxDigit1"].tap()
        XCTAssertTrue(app.staticTexts["boxTypedChannel"].label.contains("1"))
        app.swipeUp()
        XCTAssertTrue(app.buttons["boxDigit0"].exists)
        app.swipeUp()
        XCTAssertTrue(app.buttons["boxSettings"].waitForExistence(timeout: 3))
        let done = app.buttons["Bitti"].firstMatch
        if done.waitForExistence(timeout: 2) { done.tap() } else { app.swipeDown() }
        XCTAssertTrue(app.buttons["remoteTarget.tv"].waitForExistence(timeout: 3))
        app.buttons["remoteTarget.tv"].tap()
        XCTAssertFalse(app.buttons["boxDigit1"].exists)
    }
}
