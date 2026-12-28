import XCTest

extension OrbitUITests {
    func testSparkGridAndReachability() throws {
        try open(true, sparks: true)
        let tile = app.buttons["connection.ZGX7"]
        XCTAssertTrue(tile.waitForExistence(timeout: 7))
        XCTAssertEqual(tile.value as? String, "HP ZGX Nano G1n")
        let indicators = app.descendants(matching: .any)
        for label in ["Online", "Unknown"] {
            let indicator = indicators.matching(NSPredicate(format: "label == %@", label)).firstMatch
            XCTAssertTrue(indicator.waitForExistence(timeout: 5), "Missing \(label) status in the grid")
        }
        app.buttons["layout"].tap()
        let grid = app.buttons["gridSize"].exists ? app.buttons["gridSize"] : app.buttons["Grid Size"]
        grid.tap()
        let slider = app.sliders["tileSize"]
        XCTAssertTrue(slider.waitForExistence(timeout: 5))
        slider.adjust(toNormalizedSliderPosition: 0.95)
        let wide = tile.frame.width
        slider.adjust(toNormalizedSliderPosition: 0.05)
        XCTAssertLessThan(tile.frame.width, wide)
        snapshot("Compact Spark grid")
        slider.adjust(toNormalizedSliderPosition: 0.533)
        app.buttons["Done"].tap()
    }

    func testPersonalization() throws {
        try open(gallery: true)
        XCTAssertTrue(app.buttons["layout"].waitForExistence(timeout: 7))
        let settings = app.buttons["Settings"]
        if !settings.isHittable && app.buttons["Show Sidebar"].exists { app.buttons["Show Sidebar"].tap() }
        settings.tap()
        app.buttons["appearance"].tap()
        let pacific = app.buttons["background.Pacific"]
        XCTAssertTrue(pacific.waitForExistence(timeout: 4))
        pacific.tap()
        XCTAssertTrue(pacific.isSelected)
        snapshot("Appearance")
        app.buttons["background.Horizon"].tap()
        XCTAssertTrue(app.buttons["choosePhoto"].exists)
    }

    func testRememberGestureChanges() throws {
        try open(gallery: true)
        func editor() {
            XCTAssertTrue(app.buttons["Computer options"].firstMatch.waitForExistence(timeout:7))
            app.buttons["Computer options"].firstMatch.tap()
            app.buttons["Edit Computer"].tap()
            XCTAssertTrue(app.buttons["save"].waitForExistence(timeout: 4))
            let link = app.buttons["editorGestures"]
            for _ in 0..<3 where !link.exists || !link.isHittable {
                let window = app.windows.firstMatch
                let start = window.coordinate(withNormalizedOffset:.init(dx:0.53,dy:0.72))
                start.press(forDuration:0.13,thenDragTo:window.coordinate(withNormalizedOffset:.init(dx:0.53,dy:0.36)))
            }
            XCTAssertTrue(link.waitForExistence(timeout: 4))
            link.tap()
        }
        editor()
        let choose = app.buttons["binding.swipeDown"]
        XCTAssertTrue(choose.waitForExistence(timeout:4))
        choose.tap()
        XCTAssertTrue(app.buttons["App Exposé"].firstMatch.waitForExistence(timeout: 4))
        app.buttons["App Exposé"].firstMatch.tap()
        let preview = app.buttons["practice.swipeDown"]
        preview.tap()
        XCTAssertEqual(app.staticTexts["practiceResult"].label, "App Exposé")
        returnToEditor()
        app.buttons["save"].tap()
        XCTAssertTrue(app.buttons["connection.Mac Studio"].waitForExistence(timeout: 4))
        app.terminate()
        app.launch()
        editor()
        XCTAssertTrue(preview.waitForExistence(timeout: 5))
        preview.tap()
        XCTAssertEqual(app.staticTexts["practiceResult"].label, "App Exposé")
        snapshot("Saved Gesture")
    }
}
