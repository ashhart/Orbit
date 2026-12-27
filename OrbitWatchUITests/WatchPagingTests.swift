import XCTest

@MainActor
final class WatchPagingTests: XCTestCase {
    func testSwipeAndSelect() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-orbit-watch-gallery"]
        app.launch()
        let studio = app.buttons["watchDevice.Mac Studio"]
        XCTAssertTrue(studio.waitForExistence(timeout: 8))
        capture("Watch Studio")
        studio.swipeLeft()
        let laptop = app.buttons["watchDevice.MacBook Pro"]
        XCTAssertTrue(laptop.wait(for: \.isHittable, toEqual: true, timeout: 5))
        capture("Watch Laptop")
        laptop.swipeRight()
        XCTAssertTrue(studio.wait(for: \.isHittable, toEqual: true, timeout: 5))
        app.buttons["allDevices"].tap()
        XCTAssertTrue(app.staticTexts["Mac mini"].waitForExistence(timeout: 4))
        capture("Watch List")
        app.staticTexts["Mac mini"].tap()
        let mini = app.buttons["watchDevice.Mac mini"]
        XCTAssertTrue(mini.wait(for: \.isHittable, toEqual: true, timeout: 4))
        capture("Watch Offline")
        mini.swipeLeft()
        let spark = app.buttons["watchDevice.DGX Spark"]
        XCTAssertTrue(spark.wait(for: \.isHittable, toEqual: true, timeout: 5))
        spark.tap()
        XCTAssertTrue(app.staticTexts["CPU"].waitForExistence(timeout: 4))
        capture("Watch Details")
        let back = app.buttons.matching(identifier: "Back to devices").firstMatch
        XCTAssertTrue(back.wait(for: \.isHittable, toEqual: true, timeout: 5))
        app.swipeUp()
        capture("Watch Details Scrolled")
        back.tap()
        XCTAssertTrue(spark.wait(for: \.isHittable, toEqual: true, timeout: 5))
        app.buttons["allDevices"].tap()
        XCTAssertTrue(app.staticTexts["Mac Studio"].waitForExistence(timeout: 5))
        app.staticTexts["Mac Studio"].tap()
        XCTAssertTrue(studio.wait(for: \.isHittable, toEqual: true, timeout: 5))
    }

    private func capture(_ name: String) {
        let image = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        image.name = name
        image.lifetime = .keepAlways
        add(image)
    }
}
