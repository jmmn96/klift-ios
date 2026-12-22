import XCTest

/// Taps through the app against a Klift server on this Mac (README.md: UI test). Skipped without one.
final class LogLiftTests: XCTestCase {
    @MainActor
    func testOpenASessionThenLogALift() throws {
        guard let server = ProcessInfo.processInfo.environment["KLIFT_LOCAL_SERVER"] else { throw XCTSkip("no local server") }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["KLIFT_LOCAL_SERVER"] = server
        app.launch()

        // An earlier session opens, read-only
        let earlier = app.staticTexts["Snatch + squat"].firstMatch
        XCTAssert(earlier.waitForExistence(timeout: 20))
        shot("1 sessions")
        app.buttons.containing(NSPredicate(format: "label CONTAINS 'Snatch + squat'")).firstMatch.tap()
        XCTAssert(app.staticTexts["WODs"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Add lift"].exists)
        shot("2 earlier session")
        app.navigationBars.buttons.firstMatch.tap()

        // Start one, and pick a lift: the sets from last time come along
        app.buttons["Start session"].tap()
        app.alerts.textFields.firstMatch.typeText("UI test")
        app.alerts.buttons["Start"].tap()
        XCTAssert(app.buttons["Add lift"].waitForExistence(timeout: 10))
        app.buttons["Add lift"].tap()
        let search = app.searchFields.firstMatch
        XCTAssert(search.waitForExistence(timeout: 5))
        search.tap()
        shot("0 recent lifts")
        search.typeText("back squat")
        app.buttons.containing(NSPredicate(format: "label BEGINSWITH 'Back squat'")).firstMatch.tap()
        XCTAssert(app.buttons["Set 2 done"].waitForExistence(timeout: 5))
        XCTAssert(app.buttons["Save lift"].exists)
        shot("3 suggested sets")

        // −/+ carries on to the later sets and does not count
        app.textFields["Set 2 weight in kg"].tap()
        app.buttons["2.5 kg more"].tap()
        shot("4 keyboard")
        XCTAssertEqual(app.textFields["Set 4 weight in kg"].value as? String, "102.5")
        app.buttons["Done"].firstMatch.tap()
        XCTAssert(app.buttons["Save lift"].waitForExistence(timeout: 5)) // still nothing to save
        app.buttons["Set 1 done"].tap()
        app.buttons["Set 2 done"].tap()
        XCTAssert(app.buttons["Save 2 sets"].exists)

        // Closing the app between sets loses nothing
        app.terminate()
        app.launch()
        XCTAssert(app.buttons["Save 2 sets"].waitForExistence(timeout: 20))
        XCTAssertEqual(app.textFields["Set 2 weight in kg"].value as? String, "102.5")
        shot("5 after a restart")
        app.buttons["Save 2 sets"].tap()
        let row = app.buttons.containing(NSPredicate(format: "label CONTAINS '102.5×5 · +1 warm-up'")).firstMatch
        XCTAssert(row.waitForExistence(timeout: 10))
        shot("6 open session")

        // Change it, then finish
        row.tap()
        XCTAssert(app.buttons["Save changes"].waitForExistence(timeout: 5))
        app.buttons["Add set"].tap()
        app.buttons["Save changes"].tap()
        XCTAssert(app.buttons.containing(NSPredicate(format: "label CONTAINS '102.5×5 ×2'")).firstMatch.waitForExistence(timeout: 10))
        app.buttons["Finish session"].tap()
        XCTAssert(app.buttons["Start session"].waitForExistence(timeout: 10))
        shot("7 finished")
    }

    @MainActor
    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
