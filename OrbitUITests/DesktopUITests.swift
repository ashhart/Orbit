import XCTest

extension OrbitUITests {
    func testLiveDesktop() throws {
        let rotate = UIDevice.current.userInterfaceIdiom == .pad
        if rotate { XCUIDevice.shared.orientation = .landscapeLeft }
        defer { if rotate { XCUIDevice.shared.orientation = .portrait } }
        try open(true)
        login("Screen")
        XCTAssertTrue(app.buttons["Disconnect"].waitForExistence(timeout: 10))
        snapshot("Screen control")
        app.coordinate(withNormalizedOffset: .init(dx: 0.47, dy: 0.49)).tap()
        app.buttons["Use direct touch"].tap()
        XCTAssertTrue(app.buttons["Use trackpad"].waitForExistence(timeout: 3))
        app.coordinate(withNormalizedOffset: .init(dx: 0.35, dy: 0.45)).tap()
        app.buttons["Keyboard"].tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Command"].waitForExistence(timeout: 4))
        app.buttons["Command"].tap()
        XCTAssertTrue(app.buttons["Command"].isSelected)
        app.keyboards.keys["a"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Command"].wait(for: \.isSelected, toEqual: false, timeout: 3))
        snapshot("Keyboard")
        app.buttons["moreSessionKeys"].tap()
        XCTAssertTrue(app.buttons["Function Keys"].waitForExistence(timeout: 4))
        app.buttons["Function Keys"].tap()
        let function = app.buttons["F5"]
        XCTAssertTrue(function.wait(for: \.isHittable, toEqual: true, timeout: 5))
        function.tap()
        XCTAssertTrue(function.waitForNonExistence(timeout: 4))
        XCTAssertTrue(app.buttons["hideMacKeyboard"].wait(for: \.isHittable, toEqual: true, timeout: 4))
        app.buttons["hideMacKeyboard"].tap()
        XCTAssertTrue(app.buttons["Editing shortcuts"].wait(for: \.isHittable, toEqual: true, timeout: 5))
        app.buttons["Editing shortcuts"].tap()
        XCTAssertTrue(app.buttons["Select All"].waitForExistence(timeout: 3))
        app.buttons["Select All"].tap()
        snapshot("Editing controls")
        app.buttons["Disconnect"].tap()
        XCTAssertTrue(app.buttons["connection.Studio"].waitForExistence(timeout: 3))
    }

    func testAppOpensWidgetLinkWithConfirmation() throws {
        try open(true)
        XCTAssertTrue(app.buttons["Computer options"].waitForExistence(timeout: 6))
        app.buttons["Computer options"].tap()
        app.buttons["Set as favorite"].tap()
        app.open(URL(string: "orbit://observe/favorite")!)
        XCTAssertTrue(app.alerts["Open Observe?"].waitForExistence(timeout: 6))
        app.alerts.buttons["Cancel"].tap()
        XCTAssertTrue(app.buttons["connection.Studio"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.secureTextFields["password"].exists)
    }

    func testObserveCaptureAndResume() throws {
        try open(true)
        XCTAssertTrue(app.buttons["Computer options"].waitForExistence(timeout: 7))
        app.buttons["Computer options"].tap()
        app.buttons["Observe only"].tap()
        signInToScreen()
        XCTAssertTrue(app.buttons["Control"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["Keyboard"].exists)
        app.coordinate(withNormalizedOffset: .init(dx: 0.48, dy: 0.5)).tap()
        snapshot("Observe")
        app.buttons["Control"].tap()
        XCTAssertTrue(app.buttons["Keyboard"].waitForExistence(timeout: 4))
        app.buttons["Session controls"].tap()
        XCTAssertTrue(app.buttons["Capture screen"].waitForExistence(timeout: 3))
        snapshot("Inspector")
        app.buttons["Capture screen"].tap()
        XCTAssertTrue(app.navigationBars["Screen capture"].waitForExistence(timeout: 5))
        snapshot("Capture")
        app.buttons["Use as Preview"].tap()
        app.buttons["Save Preview"].tap()
        XCTAssertTrue(app.buttons["Preview Saved"].waitForExistence(timeout: 4))
        app.navigationBars["Screen capture"].buttons["Done"].tap()
        XCTAssertTrue(app.buttons["minimize"].waitForExistence(timeout: 3))
        app.buttons["minimize"].tap()
        XCTAssertTrue(app.buttons["resume.Screen"].waitForExistence(timeout: 5))
        snapshot("Sessions")
        app.buttons["resume.Screen"].tap()
        XCTAssertTrue(app.buttons["Keyboard"].waitForExistence(timeout: 5))
        snapshot("Resumed")
        app.buttons["Disconnect"].tap()
        XCTAssertTrue(app.buttons["connection.Studio"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["resume.Screen"].exists)
    }

    func returnToEditor() {
        let back = app.buttons["BackButton"].firstMatch
        if back.exists { back.tap() }
        else { app.navigationBars.buttons.firstMatch.tap() }
        XCTAssertTrue(app.buttons["save"].waitForExistence(timeout: 4))
    }

    private func openScreenOptions() {
        let option = app.buttons["screenOptions"]
        XCTAssertTrue(app.buttons["deviceIcon"].waitForExistence(timeout: 5))
        // The cover can place tab actions in the side rail.
        for _ in 0..<3 where !option.exists || !option.isHittable {
            let start = app.windows.firstMatch.coordinate(withNormalizedOffset: .init(dx: 0.4, dy: 0.76))
            let end = app.windows.firstMatch.coordinate(withNormalizedOffset: .init(dx: 0.4, dy: 0.34))
            start.press(forDuration: 0.12, thenDragTo: end)
        }
        XCTAssertTrue(option.waitForExistence(timeout: 4))
        option.tap()
    }

    func testDirectMacLoginRequiresConfirmation() throws {
        try open(gallery: true)
        XCTAssertTrue(app.buttons["Computer options"].firstMatch.waitForExistence(timeout: 6))
        app.buttons["Computer options"].firstMatch.tap()
        app.buttons["Edit Computer"].tap()
        openScreenOptions()
        let toggle = app.switches["screenTunnel"].switches.firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 3))
        XCTAssertEqual(toggle.value as? String, "1")
        toggle.tap()
        app.buttons["Keep SSH"].tap()
        XCTAssertEqual(toggle.value as? String, "1")
        toggle.tap()
        app.buttons["Use direct connection"].tap()
        XCTAssertEqual(toggle.value as? String, "0")
        returnToEditor()
        app.buttons["save"].tap()
        app.buttons["connection.Mac Studio"].tap()
        XCTAssertTrue(app.staticTexts["Direct screen · Tailscale only"].waitForExistence(timeout: 4))
        app.buttons["route.Local"].tap()
        XCTAssertTrue(app.staticTexts["Direct screen · Local only"].waitForExistence(timeout: 3))
    }

    func testScreenPreferencesPersist() throws {
        try open(true)
        XCTAssertTrue(app.buttons["Computer options"].waitForExistence(timeout: 7))
        app.buttons["Computer options"].tap()
        app.buttons["Edit Computer"].tap()
        openScreenOptions()
        XCTAssertTrue(app.switches["screenTunnel"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.switches["screenTunnel"].switches.firstMatch.value as? String, "1")
        XCTAssertFalse(app.switches["screenTunnel"].switches.firstMatch.isEnabled)
        snapshot("Options")
        returnToEditor()
        app.buttons["save"].tap()
        openConnection()
        app.buttons["connect.Screen"].tap()
        XCTAssertTrue(app.staticTexts["Sign in to the SSH tunnel"].waitForExistence(timeout: 4))
        signIn()
        XCTAssertTrue(app.staticTexts["VNC password"].waitForExistence(timeout: 4))
        let box = app.secureTextFields["password"]
        box.tap()
        box.typeText(fixturePassword)
        app.buttons["submit"].tap()
        XCTAssertTrue(app.buttons["Trust and connect"].waitForExistence(timeout: 8))
        app.buttons["Trust and connect"].tap()
        XCTAssertTrue(app.buttons["Session controls"].waitForExistence(timeout: 8))
        app.buttons["Session controls"].tap()
        XCTAssertTrue(app.buttons["Capture screen"].waitForExistence(timeout: 3))
        snapshot("Tunneled screen")
    }

    func testSwitchBetweenLiveScreenAndSSH() throws {
        try open(true)
        login("SSH")
        XCTAssertTrue(app.buttons["Trust and connect"].waitForExistence(timeout: 8))
        app.buttons["Trust and connect"].tap()
        XCTAssertTrue(app.buttons["Terminal options"].waitForExistence(timeout: 8))
        app.buttons["Terminal options"].tap()
        app.buttons["Minimize session"].tap()
        XCTAssertTrue(app.buttons["resume.SSH"].waitForExistence(timeout: 4))
        login("Screen", trusted: true)
        XCTAssertTrue(app.buttons["Session controls"].waitForExistence(timeout: 8))
        app.buttons["Session controls"].tap()
        XCTAssertTrue(app.buttons["minimize"].waitForExistence(timeout: 4))
        app.buttons["minimize"].tap()
        XCTAssertTrue(app.buttons["resume.Screen"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["resume.SSH"].exists)
        snapshot("Two sessions")
        navigate(to: "Sessions")
        XCTAssertTrue(app.navigationBars["Sessions"].waitForExistence(timeout: 4))
        snapshot("Session tab")
        app.buttons["resume.SSH"].tap()
        XCTAssertTrue(app.buttons["Keyboard"].waitForExistence(timeout: 4))
        app.buttons["Keyboard"].tap()
        app.typeText("size\n")
        snapshot("Resumed shell")
        app.buttons["Disconnect"].tap()
        XCTAssertTrue(app.buttons["resume.Screen"].waitForExistence(timeout: 4))
        app.buttons["resume.Screen"].tap()
        XCTAssertTrue(app.buttons["Use direct touch"].waitForExistence(timeout: 4))
        app.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.5)).tap()
        snapshot("Resumed control")
        app.buttons["Disconnect"].tap()
        XCTAssertTrue(app.buttons["Open Library"].waitForExistence(timeout: 4))
        app.buttons["Open Library"].tap()
        XCTAssertTrue(app.buttons["connection.Studio"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["resume.SSH"].exists)
        XCTAssertFalse(app.buttons["resume.Screen"].exists)
    }
}
