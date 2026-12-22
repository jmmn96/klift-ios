import XCTest

/// Taps through the app against a Klift server on this Mac (README.md: UI test). Skipped without one.
final class KliftTests: XCTestCase {
    @MainActor private lazy var app = XCUIApplication()

    @MainActor
    private func launch() throws {
        guard let server = ProcessInfo.processInfo.environment["KLIFT_LOCAL_SERVER"] else { throw XCTSkip("no local server") }
        continueAfterFailure = false
        app.launchEnvironment["KLIFT_LOCAL_SERVER"] = server
        app.launch()
        XCTAssert(app.tabBars.buttons["Train"].waitForExistence(timeout: 20))
    }

    @MainActor
    func testEveryTab() throws {
        try launch()
        XCTAssert(app.buttons["Start session"].exists)
        XCTAssert(app.buttons["Repeat Pull day"].exists)
        shot("a train")

        app.tabBars.buttons["Exercises"].tap()
        let search = app.searchFields.firstMatch
        XCTAssert(search.waitForExistence(timeout: 5))
        shot("b exercises")
        search.tap()
        search.typeText("back squat")
        button(startingWith: "Back squat").tap()
        XCTAssert(app.staticTexts["Last time"].waitForExistence(timeout: 5))
        shot("c exercise")

        app.tabBars.buttons["History"].tap()
        XCTAssert(button(containing: "Test day").waitForExistence(timeout: 5) || app.staticTexts["Snatch + squat"].exists)
        shot("d history")

        app.tabBars.buttons["Records"].tap()
        XCTAssert(app.staticTexts["Total"].firstMatch.waitForExistence(timeout: 5) || button(containing: "Total").exists)
        shot("e records")
        button(startingWith: "Back squat").tap()
        XCTAssert(app.staticTexts["Best weight by reps"].waitForExistence(timeout: 5))
        XCTAssert(app.staticTexts["Last top set"].firstMatch.waitForExistence(timeout: 10) || app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'Last top set'")).firstMatch.exists)
        shot("f lift records")

        app.tabBars.buttons["Body"].tap()
        XCTAssert(app.buttons["Weight"].waitForExistence(timeout: 5))
        app.buttons["Weight"].tap()
        let field = app.textFields["Weight in kg"]
        XCTAssert(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("86.4")
        app.buttons["Save"].tap()
        XCTAssert(app.staticTexts.containing(NSPredicate(format: "label CONTAINS '86.4 kg'")).firstMatch.waitForExistence(timeout: 10))
        shot("g bodyweight")
        app.buttons["Muscles"].tap()
        XCTAssert(app.buttons["Quads"].firstMatch.waitForExistence(timeout: 5))
        app.buttons["Quads"].firstMatch.tap()
        shot("h muscles")

        app.navigationBars.buttons["Settings"].tap()
        XCTAssert(app.buttons["Sign out"].waitForExistence(timeout: 5))
        shot("i settings")
    }

    @MainActor
    func testLogALift() throws {
        try launch()
        // Start a session, and pick a lift: the sets from last time come along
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
        button(startingWith: "Back squat").tap()
        XCTAssert(app.buttons["Set 2 done"].waitForExistence(timeout: 5))
        XCTAssert(app.buttons["Save lift"].exists)
        shot("1 suggested sets")

        // −/+ carries on to the later sets and does not count
        app.textFields["Set 2 weight in kg"].tap()
        app.buttons["2.5 kg more"].tap()
        XCTAssert(app.textFields["Set 2 weight in kg"].isHittable) // the keyboard doesn't cover the row being typed in
        shot("2 keyboard")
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
        shot("3 after a restart")
        app.buttons["Save 2 sets"].tap()
        let row = button(containing: "102.5×5 · +1 warm-up")
        XCTAssert(row.waitForExistence(timeout: 10))
        shot("4 open session")

        // Change it, then finish
        row.tap()
        XCTAssert(app.buttons["Save changes"].waitForExistence(timeout: 5))
        app.buttons["Add set"].tap()
        app.buttons["Save changes"].tap()
        XCTAssert(button(containing: "102.5×5 ×2").waitForExistence(timeout: 10))
        app.buttons["Finish session"].tap()
        XCTAssert(app.buttons["Start session"].waitForExistence(timeout: 10))

        // Repeat an older session: its lifts are a plan. Then delete it
        app.buttons["Repeat Pull day"].tap()
        XCTAssert(app.buttons["Log Deadlift"].waitForExistence(timeout: 10))
        shot("5 plan")
        app.buttons["More"].tap()
        app.buttons["Delete session"].tap()
        app.alerts.buttons["Delete"].tap()
        XCTAssert(app.buttons["Repeat Pull day"].waitForExistence(timeout: 10))
    }

    @MainActor private func button(startingWith text: String) -> XCUIElement {
        app.buttons.containing(NSPredicate(format: "label BEGINSWITH %@", text)).firstMatch
    }

    @MainActor private func button(containing text: String) -> XCUIElement {
        app.buttons.containing(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    @MainActor
    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
