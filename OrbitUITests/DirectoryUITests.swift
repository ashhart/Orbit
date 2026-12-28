import XCTest

extension OrbitUITests {
    func testManualLinuxConnection() throws {
        try open()
        let add = app.buttons["add"]
        XCTAssertTrue(add.waitForExistence(timeout: 6))
        XCTAssertEqual(add.label, "Add a Computer")
        add.tap()
        let system = app.segmentedControls.firstMatch
        XCTAssertTrue(system.buttons["macOS"].waitForExistence(timeout: 5))
        system.buttons["Linux"].tap()
        XCTAssertTrue(app.secureTextFields["editor.SSH password"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.secureTextFields["editor.VNC password"].exists)
        snapshot("Add Linux computer")
        system.buttons["macOS"].tap()
        XCTAssertTrue(app.secureTextFields["editor.Password"].waitForExistence(timeout: 3))
        system.buttons["Linux"].tap()
        let address = app.textFields["Local"]
        address.tap()
        address.typeText("build.local")
        app.buttons["save"].tap()
        let host = app.buttons["connection.build.local"]
        XCTAssertTrue(host.waitForExistence(timeout: 5))
        host.tap()
        XCTAssertTrue(app.buttons["connect.SSH"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["connect.Files"].exists)
        XCTAssertTrue(app.buttons["connect.Device Tools"].exists)
        XCTAssertFalse(app.buttons["connect.Screen"].exists)
    }

    func testTailscaleDirectoryFromSavedHost() throws {
        try open(true)
        XCTAssertTrue(app.buttons["tailnetDevices"].waitForExistence(timeout: 8))
        app.buttons["tailnetDevices"].tap()
        let source = app.buttons["directory.Studio"]
        XCTAssertTrue(source.waitForExistence(timeout: 5))
        snapshot("Tailscale source")
        source.tap()
        signIn()
        XCTAssertTrue(app.buttons["Trust and connect"].waitForExistence(timeout: 8))
        app.buttons["Trust and connect"].tap()
        let spark = app.buttons["peer.ZGX7"]
        XCTAssertTrue(spark.waitForExistence(timeout: 9))
        XCTAssertTrue(app.buttons["peer.ZGX8"].exists)
        snapshot("Tailnet")
        spark.tap()
        XCTAssertTrue(app.textFields["Name"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.textFields["Name"].value as? String,"ZGX7")
        XCTAssertTrue(app.secureTextFields["editor.SSH password"].exists)
        XCTAssertFalse(app.secureTextFields["editor.VNC password"].exists)
        snapshot("Add Spark")
        app.buttons["save"].tap()
        let new = app.buttons["connection.ZGX7"]
        XCTAssertTrue(new.waitForExistence(timeout: 5))
        XCTAssertEqual(new.value as? String,"HP ZGX Nano G1n")
        new.tap()
        XCTAssertTrue(app.buttons["connect.Device Tools"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.buttons["connect.Files"].exists)
        XCTAssertFalse(app.buttons["connect.Screen"].exists)
        snapshot("Spark services")
    }

    func testTailnetAddMultipleAndRefresh() throws {
        try open(true)
        let action = app.buttons["tailnetDevices"]
        XCTAssertTrue(action.waitForExistence(timeout: 6))
        action.tap()
        app.buttons["directory.Studio"].tap()
        signIn()
        XCTAssertTrue(app.buttons["Trust and connect"].waitForExistence(timeout: 8))
        app.buttons["Trust and connect"].tap()
        XCTAssertTrue(app.buttons["peer.ZGX7"].waitForExistence(timeout: 8))
        app.buttons["Select"].tap()
        app.buttons["peer.ZGX7"].tap()
        app.buttons["peer.ZGX8"].tap()
        app.buttons["Add Selected (2)"].tap()
        app.alerts.buttons["Add Devices"].tap()
        XCTAssertTrue(app.staticTexts["Already added"].waitForExistence(timeout: 5))
        snapshot("Tailnet Groups")
        app.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["connection.ZGX7"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.buttons["connection.ZGX8"].exists)
        action.tap()
        // A second import must authenticate again.
        XCTAssertTrue(app.secureTextFields["password"].waitForExistence(timeout: 7))
        signIn()
        XCTAssertTrue(app.buttons["refreshTailnet"].waitForExistence(timeout: 7))
        XCTAssertTrue(app.staticTexts["Already added"].exists)
    }

    #if targetEnvironment(simulator)
    private func exerciseLinuxSetup() throws {
        let sshPassword = try XCTUnwrap(ProcessInfo.processInfo.environment["ORBIT_LINUX_SSH_PASSWORD"])
        let screenPassword = try XCTUnwrap(ProcessInfo.processInfo.environment["ORBIT_LINUX_VNC_PASSWORD"])
        try open(true, extra:["-orbit-linux-install"])
        let device = app.buttons["connection.ZGX7"]
        XCTAssertTrue(device.waitForExistence(timeout: 7))
        device.tap()
        app.buttons["connect.Device Tools"].tap()
        let password = app.secureTextFields["password"]
        XCTAssertTrue(password.waitForExistence(timeout: 5))
        password.tap()
        password.typeText(sshPassword)
        app.buttons["submit"].tap()
        XCTAssertTrue(app.buttons["Trust and connect"].waitForExistence(timeout: 8))
        app.buttons["Trust and connect"].tap()
        let setup = app.buttons["setupPrivate"]
        XCTAssertTrue(setup.waitForExistence(timeout: 10))
        snapshot("Linux Setup")
        setup.tap()
        XCTAssertTrue(app.alerts.buttons["Continue"].waitForExistence(timeout: 4))
        app.alerts.buttons["Continue"].tap()
        let keyboard = app.buttons["Keyboard"]
        XCTAssertTrue(keyboard.waitForExistence(timeout: 9))
        keyboard.tap()
        app.typeText(screenPassword + "\n")
        app.typeText(screenPassword + "\n")
        app.typeText("n\n")
        XCTAssertTrue(app.alerts.buttons["OK"].waitForExistence(timeout: 10))
        app.alerts.buttons["OK"].tap()
        let start = app.buttons["startPrivate"]
        XCTAssertTrue(start.waitForExistence(timeout: 9))
        start.tap()
        let desktop = app.buttons["openPrivate"]
        XCTAssertTrue(desktop.waitForExistence(timeout: 15))
        snapshot("Linux Apps")
        let editor = app.buttons["launch.editor"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        editor.tap()
        XCTAssertTrue(app.staticTexts["Sent a request to open Text Editor."].waitForExistence(timeout: 8))
        desktop.tap()
        app.alerts.buttons["Continue"].tap()
        XCTAssertTrue(app.staticTexts["Sign in to the SSH tunnel"].waitForExistence(timeout: 6))
        signIn()
        XCTAssertTrue(app.staticTexts["VNC password"].waitForExistence(timeout: 5))
        let field = app.secureTextFields["password"]
        field.tap()
        field.typeText(screenPassword)
        app.buttons["submit"].tap()
        XCTAssertTrue(app.buttons["Session controls"].waitForExistence(timeout: 15))
        app.buttons["screenRoute"].tap()
        app.buttons["Fit entire screen"].tap()
        snapshot("Ubuntu over SSH")
        app.buttons["Disconnect"].tap()
        XCTAssertTrue(device.waitForExistence(timeout: 7))
    }
    #endif

    func testDeviceToolsWindowLaunch() throws {
        #if targetEnvironment(simulator)
        if ProcessInfo.processInfo.environment["ORBIT_DESKTOP_QA"] == "1" { try exerciseLinuxSetup(); return }
        #endif
        try open(true)
        login("Device Tools")
        XCTAssertTrue(app.buttons["Trust and connect"].waitForExistence(timeout: 8))
        app.buttons["Trust and connect"].tap()
        let finder = app.buttons["launch.finder"]
        XCTAssertTrue(finder.waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["setupPrivate"].exists)
        snapshot("Mac Device Tools")
        finder.tap()
        XCTAssertTrue(app.staticTexts["Sent a request to open Finder."].waitForExistence(timeout: 6))
    }
}
