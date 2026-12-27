import XCTest

extension OrbitUITests {
    #if targetEnvironment(simulator)
    func testWorkspaceAlertPresentation() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["ORBIT_ALERT_QA"] == "1",
                          "Use Tools/test-alerts.py with an isolated simulator.")
        try open(gallery: true)
        let settings = app.buttons["Settings"]
        if !settings.isHittable && app.buttons["Show Sidebar"].exists { app.buttons["Show Sidebar"].tap() }
        settings.tap()
        app.buttons["Agent notifications"].tap()
        let enable = app.buttons["Allow notifications"]
        if enable.waitForExistence(timeout: 3) {
            enable.tap()
            let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
            let allow = springboard.alerts.buttons["Allow"].firstMatch
            if allow.waitForExistence(timeout: 4) { allow.tap() }
        }
        XCTAssertTrue(app.staticTexts["Notifications allowed"].firstMatch.waitForExistence(timeout: 6))
        snapshot("Ready for fixture alert")
        let banner = XCUIApplication(bundleIdentifier: "com.apple.springboard").staticTexts["Needs input"].firstMatch
        XCTAssertTrue(banner.waitForExistence(timeout: 12))
        snapshot("Needs input notification")
    }
    #endif

    func testReviewedRequestAndTestRun() throws {
        try open(true)
        openConnection()
        app.buttons["openProject"].tap()
        signInToScreen()
        XCTAssertTrue(app.buttons["new.Shell"].waitForExistence(timeout: 8))
        app.buttons["askScreen"].tap()
        let review = app.buttons["reviewOMP"]
        XCTAssertTrue(review.waitForExistence(timeout: 7))
        XCTAssertFalse(review.isEnabled)
        let note = app.descendants(matching: .any)["ompNote"].firstMatch
        note.tap()
        app.typeText("Explain the test image.")
        let toggle = app.switches["reviewAlerts"].switches.firstMatch
        if toggle.value as? String == "1" { toggle.tap() }
        XCTAssertEqual(toggle.value as? String, "0")
        review.tap()
        let send = app.buttons["Send to OMP"]
        XCTAssertTrue(send.waitForExistence(timeout: 5))
        snapshot("Confirm OMP")
        send.tap()
        let attached = app.buttons["Back to workspaces"]
        XCTAssertTrue(attached.waitForExistence(timeout: 10))
        app.buttons["projectPicker"].tap()
        app.buttons["Run tests…"].tap()
        let disable = app.switches["testAlerts"].switches.firstMatch
        XCTAssertTrue(disable.waitForExistence(timeout: 4))
        if disable.value as? String == "1" { disable.tap() }
        app.buttons["Review"].tap()
        XCTAssertTrue(app.buttons["Run tests"].waitForExistence(timeout: 4))
        snapshot("Test confirmation")
        app.buttons["Run tests"].tap()
        XCTAssertTrue(app.buttons["projectPicker"].wait(for: \.isHittable, toEqual: true, timeout: 6))
        app.buttons["projectPicker"].tap()
        XCTAssertTrue(app.buttons["swift test"].firstMatch.waitForExistence(timeout: 5))
        snapshot("Project picker")
    }

    func testSplitWorkspace() throws {
        try open(true, extra: ["-orbit-mac-controls"])
        openConnection()
        app.buttons["openProject"].tap()
        signInToScreen()
        let shell = app.buttons["new.Shell"]
        XCTAssertTrue(shell.waitForExistence(timeout: 10))
        snapshot("Project start")
        shell.tap()
        app.buttons["startWorkspace"].tap()
        XCTAssertTrue(app.buttons["Back to workspaces"].waitForExistence(timeout: 8))
        snapshot("Project terminal")
        app.buttons["projectKeyboard"].tap()
        XCTAssertTrue(app.buttons["hideTerminalKeyboard"].waitForExistence(timeout: 5))
        app.typeText("size\n")
        snapshot("Split keyboard")
        app.buttons["hideTerminalKeyboard"].tap()
        XCTAssertTrue(app.buttons["project.Files"].wait(for: \.isHittable, toEqual: true, timeout: 6))
        app.buttons["project.Files"].tap()
        XCTAssertTrue(app.buttons["file.Projects"].waitForExistence(timeout: 8))
        snapshot("Project files")
        app.buttons["project.Activity"].tap()
        XCTAssertTrue(app.staticTexts["AC · 82%"].firstMatch.waitForExistence(timeout: 7))
        snapshot("Project activity")
        app.buttons["askScreen"].tap()
        XCTAssertTrue(app.navigationBars["Ask Oh My Pi"].waitForExistence(timeout: 8))
        snapshot("Project review")
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.buttons["Back to workspaces"].waitForExistence(timeout: 5))
        app.buttons["closeProject"].tap()
        XCTAssertTrue(app.buttons["screenRoute"].waitForExistence(timeout: 5))
        app.buttons["Editing shortcuts"].tap()
        XCTAssertTrue(app.buttons["appKey.Build"].waitForExistence(timeout: 8))
        snapshot("App shortcuts")
        app.buttons["appKey.Build"].tap()
        app.buttons["Editing shortcuts"].tap()
        app.buttons["Disconnect"].tap()
        XCTAssertTrue(app.buttons["connection.Studio"].waitForExistence(timeout: 6))
    }
}
