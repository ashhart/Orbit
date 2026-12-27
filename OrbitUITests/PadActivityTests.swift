import XCTest

extension OrbitUITests {
    func testPadActivityAndRotation() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad)
        let device = XCUIDevice.shared
        let original = device.orientation == .unknown ? .portrait : device.orientation
        defer { device.orientation = original }
        device.orientation = .landscapeLeft
        try open(extra: ["-orbit-folder-gallery", "-orbit-board-fixture"])
        XCTAssertTrue(app.buttons["folder.Macs"].waitForExistence(timeout: 6))
        snapshot("Pad Library")
        navigate(to: "Activity")
        let studio = app.buttons["activity.Mac Studio"]
        XCTAssertTrue(studio.waitForExistence(timeout: 6))
        snapshot("Pad Activity")
        app.buttons["activityFolder"].tap()
        app.buttons["Macs"].firstMatch.tap()
        XCTAssertTrue(app.buttons["activity.Office iMac"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["activity.Build server"].exists)
        device.orientation = .portrait
        XCTAssertTrue(studio.wait(for: \.isHittable, toEqual: true, timeout: 4))
        snapshot("Pad Portrait")
        studio.tap()
        XCTAssertTrue(app.buttons["showActivity"].waitForExistence(timeout: 5))
        app.buttons["showActivity"].tap()
        XCTAssertTrue(app.buttons["liveActivity"].waitForExistence(timeout: 4))
        snapshot("Pad Details")
        app.buttons["Back to devices"].tap()
        let other = app.buttons["activity.Office iMac"]
        XCTAssertTrue(other.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertFalse(app.buttons["activity.Build server"].exists)
        other.tap()
        XCTAssertTrue(app.buttons["showActivity"].waitForExistence(timeout: 5))
        app.buttons["Back to devices"].tap()
        XCTAssertTrue(studio.wait(for: \.isHittable, toEqual: true, timeout: 5))
    }
}
