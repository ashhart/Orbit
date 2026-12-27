import XCTest

extension OrbitUITests {
    func testBackFromActivityKeepsDeviceFolder() throws {
        try open(extra: ["-orbit-folder-gallery", "-orbit-board-fixture"])
        let folder = app.buttons["folder.Macs"]
        XCTAssertTrue(folder.waitForExistence(timeout: 7))
        folder.tap()
        let studio = app.buttons["connection.Mac Studio"]
        XCTAssertTrue(studio.waitForExistence(timeout: 5))
        studio.tap()
        let activity = app.buttons["showActivity"]
        XCTAssertTrue(activity.waitForExistence(timeout: 5))
        activity.tap()
        XCTAssertTrue(app.buttons["liveActivity"].waitForExistence(timeout: 4))
        snapshot("Expanded activity")
        let back = app.buttons["Back to devices"]
        XCTAssertTrue(back.wait(for: \.isHittable, toEqual: true, timeout: 4))
        let initialY = back.frame.midY
        app.swipeUp()
        snapshot("Scrolled activity")
        XCTAssertTrue(back.isHittable)
        XCTAssertEqual(back.frame.midY, initialY, accuracy: 2)
        back.tap()
        let mini = app.buttons["connection.Mac mini"]
        XCTAssertTrue(mini.wait(for: \.isHittable, toEqual: true, timeout: 5))
        mini.tap()
        XCTAssertTrue(activity.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["liveActivity"].exists)
    }

    func testActivityFromMachine() throws {
        try open(true)
        openConnection()
        let show = app.buttons["showActivity"]
        XCTAssertTrue(show.waitForExistence(timeout: 6))
        show.tap()
        app.buttons["liveActivity"].tap()
        signIn()
        let trust = app.buttons["Trust and connect"]
        XCTAssertTrue(trust.waitForExistence(timeout: 8))
        trust.tap()
        XCTAssertTrue(app.staticTexts["AC · 82%"].waitForExistence(timeout: 10))
        snapshot("LiveActivity")
        app.swipeUp()
        let back = app.buttons["Back to devices"]
        XCTAssertTrue(back.isHittable)
        back.tap()
        XCTAssertTrue(app.buttons["connection.Studio"].wait(for: \.isHittable, toEqual: true, timeout: 5))
        openConnection()
        XCTAssertTrue(app.staticTexts["25%"].firstMatch.waitForExistence(timeout: 5) || show.label.contains("25%"))
        snapshot("MachineStatus")
    }

    func testStatusSettingsLink() throws {
        try open(true, extra: ["-orbit-folder-gallery"])
        app.open(URL(string: "orbit://status/settings")!)
        XCTAssertTrue(app.navigationBars["Status Widgets"].waitForExistence(timeout: 7))
        XCTAssertTrue(app.staticTexts["Preview"].firstMatch.waitForExistence(timeout: 5))
        snapshot("WidgetSettings")
    }
}
