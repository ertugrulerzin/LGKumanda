import XCTest
@testable import LGKumanda

final class AppLogTests: XCTestCase {
    func testLinesReachTheSharedFile() throws {
        AppLog.clear()
        AppLog.log("wake", "start host=192.0.2.10 test-marker")
        let url = try AppLog.export()
        let text = try String(contentsOf: url, encoding: .utf8)
        XCTAssertTrue(text.contains("[wake] start host=192.0.2.10 test-marker"))
        XCTAssertTrue(url.lastPathComponent.hasPrefix("Kumanda-kayitlari-"))
    }
}
