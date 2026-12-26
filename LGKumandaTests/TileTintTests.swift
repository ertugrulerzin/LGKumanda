import UIKit
import XCTest
@testable import LGKumanda

final class TileTintTests: XCTestCase {
    func testKnownAppsGetTheirOwnColour() throws {
        let netflix = try XCTUnwrap(TVShortcut(kind: .app, targetID: "netflix", title: "Netflix").knownTint)
        XCTAssertGreaterThan(netflix.0, 0.8); XCTAssertLessThan(netflix.1, 0.1)
        let spotify = try XCTUnwrap(TVShortcut(kind: .app, targetID: "spotify-beehive", title: "Spotify").knownTint)
        XCTAssertGreaterThan(spotify.1, spotify.0)
        XCTAssertNotNil(TVShortcut(kind: .app, targetID: "com.webos.app.browser", title: "Web tarayıcısı").knownTint)
        XCTAssertNil(TVShortcut(kind: .app, targetID: "com.example.unknown", title: "Bilinmeyen").knownTint)
    }

    func testIconColourIgnoresGreyAndTransparentPixels() throws {
        let red = UIGraphicsImageRenderer(size: CGSize(width: 40, height: 40)).image { c in
            UIColor.white.setFill(); c.fill(CGRect(x: 0, y: 0, width: 40, height: 10))
            UIColor(red: 0.9, green: 0.1, blue: 0.1, alpha: 1).setFill(); c.fill(CGRect(x: 0, y: 10, width: 40, height: 30))
        }
        let rgb = try XCTUnwrap(TileTints.average(try XCTUnwrap(red.pngData())))
        XCTAssertGreaterThan(rgb.0, 0.8); XCTAssertLessThan(rgb.1, 0.2)
        let grey = UIGraphicsImageRenderer(size: CGSize(width: 20, height: 20)).image { c in
            UIColor.gray.setFill(); c.fill(CGRect(x: 0, y: 0, width: 20, height: 20))
        }
        XCTAssertNil(TileTints.average(try XCTUnwrap(grey.pngData())))
    }
}
