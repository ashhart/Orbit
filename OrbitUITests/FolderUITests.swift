import XCTest

extension OrbitUITests {
    func testFolderLaunchesSSHAndReturns() throws {
        try open(true)
        XCTAssertTrue(app.buttons["Computer options"].waitForExistence(timeout: 7))
        app.buttons["Computer options"].tap()
        app.buttons["moveToFolder"].tap()
        app.buttons["New Folder"].firstMatch.tap()
        let name = app.textFields["folderName"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Work")
        app.buttons["saveFolder"].tap()
        let folder = app.buttons["folder.Work"]
        XCTAssertTrue(folder.waitForExistence(timeout: 6))
        folder.tap()
        login("SSH")
        XCTAssertTrue(app.buttons["Trust and connect"].waitForExistence(timeout: 7))
        app.buttons["Trust and connect"].tap()
        XCTAssertTrue(app.buttons["Terminal options"].waitForExistence(timeout: 7))
        app.buttons["Disconnect"].tap()
        XCTAssertTrue(app.buttons["closeFolder"].waitForExistence(timeout: 5))
        app.buttons["closeFolder"].tap()
        XCTAssertTrue(folder.waitForExistence(timeout: 6))
    }

    func testOpenFolderAcrossHinge() async throws {
        try open(extra: ["-orbit-folder-gallery"])
        let folder = app.buttons["folder.Macs"]
        XCTAssertTrue(folder.waitForExistence(timeout: 7))
        folder.tap()
        let tile = app.buttons["connection.Mac Studio"]
        XCTAssertTrue(tile.waitForExistence(timeout: 5))
        #if targetEnvironment(simulator) && compiler(>=6.4)
        if #available(iOS 27.1, *), let hinge = XCUIDevice.shared.hinge {
            let start = hinge.angle
            for (label, degrees) in [("Book",CGFloat.pi/2),("Open",CGFloat.pi),("Cover",CGFloat.zero)] {
                hinge.angle = degrees
                try await Task.sleep(for:.milliseconds(1800))
                XCTAssertEqual(hinge.angle, degrees, accuracy: 0.05)
                XCTAssertTrue(tile.wait(for:\.isHittable, toEqual: true, timeout:5))
                XCTAssertTrue(app.buttons["closeFolder"].isHittable)
                snapshot("Open Folder " + label)
            }
            if start > 0.05 {
                hinge.angle = start
                try await Task.sleep(for:.milliseconds(1800))
            }
        }
        #endif
        app.buttons["closeFolder"].tap()
        XCTAssertTrue(folder.waitForExistence(timeout: 5))
    }

    func testAddConnectionInsideEmptyFolder() throws {
        try open()
        XCTAssertTrue(app.buttons["addToolbar"].waitForExistence(timeout: 7))
        app.buttons["addToolbar"].tap()
        app.buttons["newFolder"].tap()
        let name = app.textFields["folderName"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Lab")
        app.buttons["saveFolder"].tap()
        let folder = app.buttons["folder.Lab"]
        XCTAssertTrue(folder.waitForExistence(timeout: 4))
        XCTAssertEqual(folder.value as? String, "Empty")
        folder.tap()
        XCTAssertTrue(app.buttons["New Connection"].waitForExistence(timeout: 5))
        snapshot("Empty Folder")
        app.buttons["New Connection"].tap()
        XCTAssertTrue(app.textFields["Name"].waitForExistence(timeout: 5))
        app.textFields["Name"].tap()
        app.textFields["Name"].typeText("Design Mac")
        app.textFields["Local"].tap()
        app.textFields["Local"].typeText("work.example")
        app.buttons["save"].tap()
        let tile = app.buttons["connection.Design Mac"]
        XCTAssertTrue(tile.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["closeFolder"].wait(for: \.isHittable, toEqual: true, timeout: 5))
        snapshot("New device in folder")
        app.buttons["closeFolder"].tap()
        XCTAssertTrue(folder.waitForExistence(timeout: 5))
        XCTAssertEqual(folder.value as? String,"1 device")
        XCTAssertFalse(tile.exists)
        folder.tap()
        XCTAssertTrue(app.buttons["Computer options"].waitForExistence(timeout: 5))
        app.buttons["Computer options"].tap()
        app.buttons["moveToFolder"].tap()
        app.buttons["Remove from Folder"].tap()
        XCTAssertTrue(app.buttons["Choose Devices"].waitForExistence(timeout: 5))
        app.buttons["closeFolder"].tap()
        XCTAssertTrue(tile.waitForExistence(timeout: 5))
    }

    func testDragDevicesIntoFolder() throws {
        try open(gallery: true)
        let source = app.buttons["connection.Mac Studio"]
        XCTAssertTrue(source.waitForExistence(timeout: 6))
        let book = app.buttons["connection.MacBook Pro"]
        source.press(forDuration: 0.55, thenDragTo: book)
        let name = app.textFields["folderName"]
        XCTAssertTrue(name.waitForExistence(timeout: 6))
        name.tap()
        name.typeText("Design")
        app.buttons["saveFolder"].tap()
        let folder = app.buttons["folder.Design"]
        XCTAssertTrue(folder.waitForExistence(timeout: 5))
        XCTAssertEqual(folder.value as? String,"2 devices")
        let mac = app.buttons["connection.Office iMac"]
        mac.press(forDuration: 0.55, thenDragTo: folder)
        let group = app.buttons.matching(NSPredicate(format: "identifier == 'folder.Design' AND value == '3 devices'")).firstMatch
        XCTAssertTrue(group.waitForExistence(timeout: 5))
        group.tap()
        XCTAssertTrue(source.waitForExistence(timeout: 5))
        XCTAssertTrue(mac.exists)
    }

    func testDashboardFolders() throws {
        try open(extra: ["-orbit-folder-gallery"])
        let macs = app.buttons["folder.Macs"]
        XCTAssertTrue(macs.waitForExistence(timeout: 7))
        XCTAssertFalse(app.buttons["connection.Mac Studio"].exists)
        XCTAssertTrue(app.buttons["connection.Lab Mac Pro"].exists)
        snapshot("Folders Dashboard")
        macs.tap()
        let studio = app.buttons["connection.Mac Studio"]
        XCTAssertTrue(studio.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["connection.Mac mini"].exists)
        snapshot("Folder Macs")
        studio.tap()
        XCTAssertTrue(app.buttons["connect.Screen"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["connect.Files"].exists)
        snapshot("Folder Connection")
        app.buttons["Back to devices"].tap()
        XCTAssertTrue(studio.waitForExistence(timeout: 5))
        app.buttons["closeFolder"].tap()
        XCTAssertTrue(macs.waitForExistence(timeout: 4))
        app.buttons["folder.Inference"].tap()
        XCTAssertTrue(app.buttons["connection.ZGX7"].waitForExistence(timeout: 4))
        snapshot("Folder Inference")
        app.buttons["closeFolder"].tap()
        app.buttons["layout"].tap()
        app.buttons["List"].tap()
        XCTAssertTrue(macs.waitForExistence(timeout: 4))
        snapshot("Folder List")
        macs.tap()
        XCTAssertTrue(studio.waitForExistence(timeout: 5))
        snapshot("Open Folder List")
        app.buttons["closeFolder"].tap()
        navigate(to: "Search")
        let search = app.textFields["macSearch"]
        XCTAssertTrue(search.waitForExistence(timeout: 4))
        search.tap()
        search.typeText("Inference")
        XCTAssertTrue(app.buttons["connection.ZGX7"].waitForExistence(timeout: 5))
        XCTAssertFalse(studio.exists)
    }

    func testCreateEditAndRemoveFolder() throws {
        try open(gallery: true)
        XCTAssertTrue(app.buttons["addToolbar"].waitForExistence(timeout: 7))
        app.buttons["addToolbar"].tap()
        app.buttons["newFolder"].tap()
        let create = app.buttons["saveFolder"]
        XCTAssertTrue(create.waitForExistence(timeout: 5))
        XCTAssertFalse(create.isEnabled)
        snapshot("New Folder")
        app.buttons["suggest.Macs"].tap()
        app.buttons["folderTint.violet"].tap()
        XCTAssertTrue(app.buttons["folderDevice.Mac Studio"].isSelected)
        app.buttons["folderDevice.MacBook Pro"].tap()
        snapshot("Customize Folder")
        create.tap()
        let folder = app.buttons["folder.Macs"]
        XCTAssertTrue(folder.waitForExistence(timeout: 4))
        XCTAssertEqual(folder.value as? String, "3 devices")
        XCTAssertTrue(app.buttons["connection.MacBook Pro"].exists)
        app.terminate()
        app.launch()
        XCTAssertTrue(folder.waitForExistence(timeout: 7))
        XCTAssertEqual(folder.value as? String, "3 devices")
        folder.tap()
        app.buttons["openFolderOptions"].tap()
        app.buttons["editOpenFolder"].tap()
        let name = app.textFields["folderName"]
        XCTAssertTrue(name.waitForExistence(timeout: 4))
        name.tap()
        name.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 4) + "Office")
        create.tap()
        XCTAssertTrue(app.buttons["closeFolder"].wait(for: \.isHittable, toEqual: true, timeout: 6))
        app.buttons["closeFolder"].tap()
        let office = app.buttons["folder.Office"]
        XCTAssertTrue(office.waitForExistence(timeout: 5))
        app.buttons["Computer options"].firstMatch.tap()
        app.buttons["moveToFolder"].tap()
        app.buttons["Office"].firstMatch.tap()
        let group = app.buttons.matching(NSPredicate(format: "identifier == 'folder.Office' AND value == '4 devices'")).firstMatch
        XCTAssertTrue(group.waitForExistence(timeout: 4))
        app.buttons["folderOptions.Office"].tap()
        app.buttons["Remove Folder"].tap()
        app.alerts.buttons["Remove Folder"].tap()
        XCTAssertTrue(app.buttons["connection.Mac Studio"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.buttons["connection.MacBook Pro"].exists)
        XCTAssertFalse(office.exists)
    }
}
