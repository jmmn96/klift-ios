import Network
import XCTest

/// Taps through the app against a Klift server on this Mac (README.md: UI test). Skipped without one.
final class KliftTests: XCTestCase {
    /// In English, whatever the Mac and the simulator are set to. The runner formats dates too: run with `-testLanguage en -testRegion GB` (README).
    @MainActor private lazy var app: XCUIApplication = {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_GB"]
        return app
    }()
    private var isStarted = false

    @MainActor
    private func launch(showing first: XCUIElement? = nil) throws {
        guard let server = ProcessInfo.processInfo.environment["KLIFT_LOCAL_SERVER"] else { throw XCTSkip("no local server") }
        continueAfterFailure = false
        app.launchEnvironment["KLIFT_LOCAL_SERVER"] = server
        // The list, and no question about it, unless a test says otherwise (klift ADR 0072)
        if app.launchEnvironment["KLIFT_SESSION_LOOK"] == nil { app.launchEnvironment["KLIFT_SESSION_LOOK"] = "list" }
        // A new name for every test finds nothing of the test before it
        if app.launchEnvironment["KLIFT_LOCAL_USER"] == nil { app.launchEnvironment["KLIFT_LOCAL_USER"] = ProcessInfo.processInfo.environment["KLIFT_LOCAL_USER"] }
        app.launch()
        if !isStarted { // iOS may have started it already, for a lift on the lock screen of the test before: then it doesn't get these settings
            app.terminate()
            app.launch()
            isStarted = true
        }
        XCTAssert((first ?? app.tabBars.buttons["Today"]).waitForExistence(timeout: 20))
    }

    @MainActor
    func testEveryTab() throws {
        try launch()
        sleep(4) // the pictures of the lifts are made once, on the first launch
        shot("a train")
        // The week comes first: days trained and muscle groups. Then the one before it
        button(containing: "trained this week").tap()
        XCTAssert(app.staticTexts["This week, 21 Dec – 27 Dec"].exists || app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH 'This week'")).firstMatch.waitForExistence(timeout: 5))
        app.buttons["Earlier week"].tap()
        XCTAssert(app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH 'Last week'")).firstMatch.waitForExistence(timeout: 5))
        XCTAssert(any(containing: "Days trained, last week").waitForExistence(timeout: 5)) // next to the week before it
        shot("6 week")
        app.swipeUp()
        app.swipeUp()
        shot("7 week below")
        app.navigationBars.buttons.firstMatch.tap()
        // Then the suggestion, because nothing is planned, and the muscles used in the last 7 days
        XCTAssert(button(startingWith: "Start Pull day").isHittable)
        scrollTo(button(containing: "Last 7 days"))
        XCTAssert(app.buttons["Muscles used"].exists)
        shot("a2 muscles used")
        button(containing: "Last 7 days").tap()
        // The body, then every worked muscle, most first. One opens in place and shows its lifts and WODs
        XCTAssert(any(containing: "muscles worked").waitForExistence(timeout: 5))
        shot("s1 muscles")
        app.buttons["Quads"].firstMatch.tap()
        XCTAssert(any(containing: "Fran").waitForExistence(timeout: 5))
        XCTAssert(any(containing: "Back squat").exists)
        shot("s2 what worked it")
        let more = button(startingWith: "Weeks and exercises for quads")
        scrollTo(more)
        more.tap()
        XCTAssert(app.staticTexts["Sets a week"].waitForExistence(timeout: 5))
        shot("s muscle")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssert(any(containing: "muscles worked").waitForExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()

        openTab("Library")
        let search = app.searchFields.firstMatch
        XCTAssert(search.waitForExistence(timeout: 5))
        XCTAssert(app.staticTexts["Recent"].exists)
        shot("b library")
        search.tap()
        search.typeText("back squat")
        button(startingWith: "Back squat").tap()
        XCTAssert(app.staticTexts["Last time"].waitForExistence(timeout: 5))
        sleep(3) // the drawing comes from the web app
        shot("c exercise")
        app.navigationBars.buttons.firstMatch.tap()
        app.searchFields.firstMatch.tap()
        app.searchFields.firstMatch.typeText("\u{8}\u{8}\u{8}\u{8}\u{8}\u{8}\u{8}\u{8}\u{8}\u{8}pull-up")
        button(startingWith: "Pull-up, ").tap()
        XCTAssert(app.staticTexts["Last time"].waitForExistence(timeout: 5))
        sleep(2)
        shot("2 no drawing")

        openTab("Calendar")
        XCTAssert(app.staticTexts[Date.now.formatted(.dateTime.month(.wide))].waitForExistence(timeout: 5))
        shot("d calendar")

        openTab("Progress")
        XCTAssert(app.staticTexts["155 kg total"].waitForExistence(timeout: 5) || any(containing: "kg total").exists)
        shot("e progress")

        scrollTo(button(containing: "in 4 weeks"))
        button(containing: "in 4 weeks").tap()
        let field = app.textFields["Weight in kg"]
        XCTAssert(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("86.4")
        app.buttons["Save"].tap()
        XCTAssert(app.staticTexts.containing(NSPredicate(format: "label CONTAINS '86.4 kg'")).firstMatch.waitForExistence(timeout: 10))
        shot("g bodyweight")
        app.navigationBars.buttons.firstMatch.tap()
        scrollTo(button(containing: "in the last 7 days"))
        button(containing: "in the last 7 days").tap()
        XCTAssert(app.buttons["Quads"].firstMatch.waitForExistence(timeout: 5))
        app.buttons["Quads"].firstMatch.tap()
        shot("h muscles")
        app.navigationBars.buttons.firstMatch.tap()

        openTab("Today")
        openSettings()
        XCTAssert(app.buttons["Export and import"].waitForExistence(timeout: 5) || app.swipeUpUntil(app.buttons["Export and import"]))
        shot("i settings")
        app.buttons["Export and import"].tap()
        XCTAssert(app.buttons["Export lifts"].waitForExistence(timeout: 5))
        shot("z csv")
    }

    /// Apple's own check for text that is hard to read, on the first view of every tab and on a session (klift ADR 0037). Run it in both
    /// looks. "Failed" means too faint at any size, and fails this test. "Not high enough unless font size is larger" is often the system's own grey
    /// for secondary text (about 3.4:1 on white): those are kept in the attachment.
    /// "Suggest a routine": taps only, the routine shows at once, and it is saved only in the editor
    @MainActor
    func testMakeARoutine() throws {
        try launch()
        openTab("Library")
        app.segmentedControls.buttons["Routines"].tap()
        button(startingWith: "Suggest a routine").tap()
        XCTAssert(app.buttons["Glutes"].waitForExistence(timeout: 5))
        let start = button(startingWith: "Start now")
        XCTAssertFalse(start.exists) // nothing chosen yet
        shot("m maker")
        app.buttons["Glutes"].tap()
        XCTAssert(start.waitForExistence(timeout: 5))
        XCTAssert(start.label.contains("exercises"))
        app.swipeUp() // below the screen on an iPhone SE
        XCTAssert(any(containing: "Hip thrust").waitForExistence(timeout: 5))
        shot("n glutes")
        app.swipeDown()
        app.buttons["Glutes"].tap()
        app.buttons["Arms"].tap()
        app.switches["One arm or leg at a time"].switches.firstMatch.tap()
        app.swipeUp()
        app.swipeUp()
        XCTAssert(any(containing: "each side").waitForExistence(timeout: 5))
        shot("o one arm")
        app.buttons["Edit"].tap()
        XCTAssert(app.navigationBars["New routine"].waitForExistence(timeout: 5)) // the editor, with everything filled in
        XCTAssertEqual(app.textFields["Name, such as Snatch day"].value as? String, "Arms")
        shot("p editor")
        app.navigationBars.buttons["Save"].tap()
        XCTAssert(button(startingWith: "Start routine Arms").waitForExistence(timeout: 10))
        shot("q saved")

        // Start now: saved and started in one tap
        button(startingWith: "Suggest a routine").tap()
        XCTAssert(app.buttons["Legs"].waitForExistence(timeout: 5))
        app.buttons["Legs"].tap()
        XCTAssert(start.waitForExistence(timeout: 5))
        start.tap()
        XCTAssert(app.navigationBars["Suggest a routine"].waitForNonExistence(timeout: 10))
        XCTAssert(app.buttons["Set 1 done"].firstMatch.waitForExistence(timeout: 10)) // the sets are there at once (klift ADR 0069)
        shot("w started")
        openTab("Library")
        app.segmentedControls.buttons["Routines"].tap()
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Start routine Legs'")).count, 1)
        shot("x in the list")
    }

    /// Few reps with much weight, for people who run: not for someone new, not together with Legs, and with the weight of a session of 5 (#104)
    @MainActor
    func testHeavyLegs() throws {
        try launch()
        openTab("Library")
        app.segmentedControls.buttons["Routines"].tap()
        button(startingWith: "Suggest a routine").tap()
        let heavy = app.buttons["Heavy legs"], legs = app.buttons["Legs"], start = button(startingWith: "Start now")
        XCTAssert(legs.waitForExistence(timeout: 5))
        legs.tap()
        heavy.tap()
        XCTAssert(heavy.isSelected && !legs.isSelected)
        shot("1 for someone new") // the test log has few days
        XCTAssert(app.swipeUpUntil(any(containing: "Start with Legs")))
        XCTAssertFalse(start.exists)
        scrollTo(app.switches["New to lifting"])
        app.switches["New to lifting"].switches.firstMatch.tap()
        XCTAssert(start.waitForExistence(timeout: 5))
        app.swipeUp()
        XCTAssert(any(containing: "3 × 5").waitForExistence(timeout: 5))
        shot("2 heavy legs")
        app.swipeUp()
        shot("3 the note")
        start.tap()
        XCTAssert(app.navigationBars["Suggest a routine"].waitForNonExistence(timeout: 10))
        XCTAssert(any(containing: "Back squat").waitForExistence(timeout: 10))
        XCTAssert(app.textFields.matching(NSPredicate(format: "value == '102.5'")).firstMatch.waitForExistence(timeout: 5)) // 100 kg × 5 last time
        shot("4 started")
    }

    /// Legs and an easy run on one day: the legs come first. A long run stays first (#103)
    @MainActor
    func testLegsBeforeAnEasyRun() async throws {
        let log = try await send("GET", "bootstrap"), exercises = try XCTUnwrap(log["exercises"] as? [[String: Any]])
        let squat = try XCTUnwrap(exercises.first { $0["name"] as? String == "Back squat" }?["id"])
        let routine = try await send("POST", "routines", ["name": "Squat day", "items": [["exercise_id": squat, "sets": [["sets": 5, "reps": 5]]]]])
        let id = try XCTUnwrap(routine["id"] as? String), weekday = (Calendar.current.component(.weekday, from: .now) + 5) % 7 + 1
        try await send("PUT", "profile", ["level": "journal"])
        try await send("PUT", "gym-week", ["days": [["weekday": weekday, "routine_id": id, "starts_on": day(0)]]])
        try await send("POST", "planned", ["planned_on": day(0), "kind": "run", "run_kind": "easy", "distance_m": 5_000, "title": "Easy run 5 km"])
        try launch(showing: app.buttons["Start Squat day"])
        shot("1 legs first")
        XCTAssertFalse(app.buttons["Log this run"].exists)
        XCTAssert(app.swipeUpUntil(any(containing: "Easy run 5 km"))) // still there, below
        shot("2 the run below")
        app.terminate()
        try await send("POST", "planned", ["planned_on": day(0), "kind": "run", "run_kind": "long", "distance_m": 12_000, "title": "Long run 12 km"])
        try launch(showing: app.buttons["Log this run"])
        shot("3 a long run first")
    }

    /// On Today too, and other exercises for the same muscles (klift #136)
    @MainActor
    func testOtherExercises() throws {
        app.launchArguments += ["-makerOneSided", "NO"] // the switch stays on this phone, and another test turns it on
        try launch()
        let make = app.buttons["Suggest a routine"]
        XCTAssert(button(startingWith: "Start ").waitForExistence(timeout: 5))
        sleep(3) // the drawings and the log
        shot("0 today")
        scrollTo(make) // under the session; "Swap" next to the main button has it too
        make.tap()
        XCTAssert(app.buttons["Arms"].waitForExistence(timeout: 5))
        app.buttons["Arms"].tap()
        app.swipeUp()
        let other = button(startingWith: "Other exercises")
        XCTAssert(other.waitForExistence(timeout: 5))
        if other.frame.minY < app.navigationBars["Suggest a routine"].frame.maxY { app.swipeDown(velocity: .slow) } // it went under the title
        let first = app.staticTexts["Barbell curl"]
        XCTAssert(first.waitForExistence(timeout: 5) || any(containing: "Barbell curl").exists)
        XCTAssert(other.label.contains("1 of"))
        shot("9 first")
        other.tap()
        XCTAssert(other.label.contains("2 of"))
        XCTAssertFalse(any(containing: "Barbell curl").exists)
        shot("8 second")
        button(startingWith: "Start now").tap()
        XCTAssert(app.navigationBars["Suggest a routine"].waitForNonExistence(timeout: 10))
        openTab("Today")
        XCTAssertFalse(make.exists) // not while a session is open
    }

    /// A plank is counted in seconds, and so is an exercise of your own when you say so (klift #143)
    @MainActor
    func testSeconds() async throws {
        _ = try await startOnServer("Core")
        try launch(showing: app.buttons["Finish session"])
        button(startingWith: "Add lift").tap()
        find("plank")
        button(startingWith: "Plank").tap()
        let hold = app.textFields["Set 1 seconds"]
        XCTAssert(hold.waitForExistence(timeout: 5))
        fill("Set 1 seconds", "45", isFilled: !(hold.value as? String ?? "").isEmpty && hold.value as? String != hold.placeholderValue)
        app.buttons["Done"].firstMatch.tap() // the keyboard
        shot("3 plank")
        sleep(1)
        app.terminate()
        app.launch()
        XCTAssert(hold.waitForExistence(timeout: 20)) // not sent yet, and nothing is lost
        XCTAssertEqual(hold.value as? String, "45")
        shot("6 a lift that is kept")
        openTab("Library")
        app.navigationBars.buttons["New"].tap()
        app.buttons["New exercise"].tap()
        let name = app.textFields["Name"]
        XCTAssert(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Wall sit")
        app.switches["Counted in seconds"].switches.firstMatch.tap()
        shot("4 new exercise")
        app.buttons["Create"].tap()
        XCTAssert(app.navigationBars["New exercise"].waitForNonExistence(timeout: 10))
        find("wall sit")
        button(startingWith: "Wall sit").tap()
        XCTAssert(any(containing: "Longest").waitForExistence(timeout: 5))
        XCTAssertFalse(any(containing: "1RM").exists)
        shot("5 details")
    }

    /// From the summary after finishing, and from a past session (#69)
    @MainActor
    func testSaveASession() async throws {
        _ = try await startOnServer("Evening")
        try launch(showing: app.buttons["Finish session"])
        app.buttons["Finish session"].tap()
        XCTAssert(app.staticTexts["Evening done"].waitForExistence(timeout: 5))
        XCTAssert(app.buttons["Done"].isHittable)
        shot("0 summary")
        app.buttons["Save as routine"].tap()
        XCTAssert(app.navigationBars["New routine"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.textFields["Name, such as Snatch day"].value as? String, "Evening")
        shot("9 editor")
        app.navigationBars.buttons["Save"].tap()
        XCTAssert(app.navigationBars["New routine"].waitForNonExistence(timeout: 10))
        openTab("Library")
        app.segmentedControls.buttons["Routines"].tap()
        XCTAssert(app.buttons["Start routine Evening"].waitForExistence(timeout: 5))
        // The same session doesn't offer it again
        openTab("Today")
        scrollTo(app.buttons["Look back"])
        app.buttons["Look back"].tap()
        XCTAssert(app.buttons["Repeat today"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Save as routine"].exists)
        shot("8 past session")
    }

    /// Where people look for it: in the menu of Today's card, and in Library (#90)
    @MainActor
    func testSaveAPastSession() throws {
        try launch()
        XCTAssert(button(startingWith: "Start Pull day").waitForExistence(timeout: 5))
        XCTAssert(button(startingWith: "Start Pull day").isHittable)
        shot("0 today")
        app.buttons["Start something else"].tap()
        XCTAssert(app.buttons["Save as routine"].waitForExistence(timeout: 5))
        shot("4 menu")
        app.buttons["Save as routine"].tap()
        XCTAssert(app.navigationBars["New routine"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.textFields["Name, such as Snatch day"].value as? String, "Pull day")
        app.navigationBars.buttons["Save"].tap()
        XCTAssert(app.navigationBars["New routine"].waitForNonExistence(timeout: 10))
        // Now it is a routine: the card doesn't offer it again
        XCTAssert(button(startingWith: "Start Pull day").waitForExistence(timeout: 5))
        app.buttons["Start something else"].tap()
        XCTAssert(app.buttons["Empty session"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Save as routine"].exists)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.4)).tap() // closes the menu: left of it, as it reaches up to the status bar
        XCTAssert(app.buttons["Empty session"].waitForNonExistence(timeout: 5))
        sleep(1)

        openTab("Library")
        app.segmentedControls.buttons["Routines"].tap()
        XCTAssert(app.buttons["Start routine Pull day"].waitForExistence(timeout: 5))
        shot("1 routines")
        app.buttons["From a past session"].tap()
        XCTAssert(app.navigationBars["From a past session"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Pull day'")).allElementsBoundByIndex.filter(\.isHittable).count, 1) // the one with Fran: the other is a routine now
        shot("2 past sessions")
        button(startingWith: "Snatch + squat").tap()
        XCTAssert(app.navigationBars["New routine"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.textFields["Name, such as Snatch day"].value as? String, "Snatch + squat")
        shot("3 editor")
        app.navigationBars.buttons["Save"].tap()
        XCTAssert(app.buttons["Start routine Snatch + squat"].waitForExistence(timeout: 10))
    }

    /// An exercise by the muscle it works: typed or chosen, in the Library and when adding one (klift #123)
    @MainActor
    func testFindByMuscle() throws {
        try launch()
        openTab("Library")
        find("hamstrings")
        XCTAssert(app.staticTexts["Mainly hamstrings"].waitForExistence(timeout: 5))
        shot("r typed")
        app.segmentedControls.buttons["WODs"].tap()
        app.segmentedControls.buttons["Exercises"].tap() // the search is gone
        app.navigationBars.buttons["Filter"].tap()
        button(startingWith: "Muscle").tap()
        app.buttons["Arms"].tap() // the parts of the body come first: a single muscle needs a scroll on an iPhone SE
        XCTAssert(app.staticTexts["Mainly arms"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Recent"].exists)
        shot("t chosen")
        app.segmentedControls.buttons["Routines"].tap()
        button(startingWith: "New routine").tap()
        app.buttons["Add lift"].tap()
        let menu = app.navigationBars["Pick an exercise"].buttons["Muscle"]
        XCTAssert(menu.waitForExistence(timeout: 5))
        menu.tap()
        app.buttons["Back"].firstMatch.tap()
        XCTAssert(app.staticTexts["Mainly back"].waitForExistence(timeout: 5))
        shot("u picker")
        button(startingWith: "Lat pulldown").tap()
        XCTAssert(app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH 'Lat pulldown'")).firstMatch.waitForExistence(timeout: 5)) // in the routine
    }

    @MainActor
    func testContrast() async throws {
        try await seedRuns(plans: false) // with runs there is a fifth tab
        try launch()
        sleep(4) // the pictures of the lifts are made once, on the first launch
        var failed: [String] = [], faint: [String] = [], hidden: [String] = [], unknown: [String] = []
        func check(_ screen: String) throws {
            // iOS fades rows out as they slide under the see-through tab bar, from about 60 points above it
            let bar = app.tabBars.firstMatch, end = bar.exists && bar.isHittable ? bar.frame.minY - 64 : app.frame.maxY // half a line below the edge can't be read either way
            // The same at the top, on a screen that was scrolled. Not for what belongs to the bar itself
            // Settings is a sheet with a bar of its own, and rows fade under it as they do under the tab bar
            let settings = app.navigationBars["Settings"], isSheet = settings.exists
            let top = isSheet ? settings : app.navigationBars.firstMatch
            func slidesUnderTheTop(_ element: XCUIElement?) -> Bool {
                guard let element, element.frame.minY < top.frame.maxY + (isSheet ? 44 : 0) else { return false }
                return !top.descendants(matching: .any).matching(NSPredicate(format: "label == %@", element.label)).firstMatch.exists
            }
            try app.performAccessibilityAudit(for: .contrast) { issue in
                let frame = issue.element?.frame ?? .zero
                let line = "\(screen): “\(issue.element?.label.prefix(60) ?? "no element")” \(issue.compactDescription), y \(Int(frame.minY))–\(Int(frame.maxY)), bar at \(end)"
                // The title over a dark screen: the check sees the light bar it belongs to. The pixels are what you read
                if let element = issue.element, self.app.navigationBars.firstMatch.frame.contains(frame), self.pixelContrast(element) >= 4.5 { return true }
                if issue.element == nil { unknown.append(line) } // the check sometimes can't say what it saw: nothing to look at
                else if frame.maxY > end || slidesUnderTheTop(issue.element) { hidden.append(line) } else if issue.detailedDescription.contains("unless font size is larger") { faint.append(line) } else { failed.append(line) }
                return true // collected, so that one run shows every problem on every screen
            }
        }
        try check("Today")
        for tab in ["Calendar", "Run", "Progress", "Library"] {
            openTab(tab)
            sleep(1)
            try check(tab)
        }
        openTab("Run")
        app.segmentedControls.buttons["Races"].tap()
        XCTAssert(any(containing: "Choose a city").waitForExistence(timeout: 10))
        scrollTo(button(startingWith: "City")) // under the way to your race
        button(startingWith: "City").tap()
        app.buttons["London"].tap()
        sleep(1)
        try check("Races")
        app.swipeUp()
        app.swipeUp()
        sleep(1)
        try check("Races, below")
        openTab("Progress")
        button(startingWith: "Back squat").tap()
        XCTAssert(app.staticTexts["Work per week"].waitForExistence(timeout: 10))
        try check("One lift")
        app.swipeUp()
        sleep(1)
        try check("One lift, below")
        app.navigationBars.buttons.firstMatch.tap()
        openTab("Today")
        openSettings()
        try check("Settings, top") // before it is scrolled: what would fade under its bar later is checked here
        XCTAssert(app.buttons["Export and import"].waitForExistence(timeout: 5) || app.swipeUpUntil(app.buttons["Export and import"]))
        try check("Settings")
        app.buttons["Done"].firstMatch.tap()
        openTab("Today")
        startEmptySession("Contrast")
        XCTAssert(app.buttons["Add lift"].waitForExistence(timeout: 10))
        sleep(1) // the title changes colour while the screen slides in
        try check("Session")
        let report = XCTAttachment(string: (["Too faint:"] + failed + ["", "Only for larger text:"] + faint + ["", "Under a bar:"] + hidden + ["", "Without an element:"] + unknown).joined(separator: "\n"))
        (report.name, report.lifetime) = ("contrast", .keepAlways)
        add(report)
        print("CONTRAST \(failed.count) failed, \(faint.count) only for larger text, \(hidden.count) under a bar, \(unknown.count) without an element")
        XCTAssert(failed.isEmpty, failed.joined(separator: "\n"))
    }

    /// Between the darkest and the lightest pixel of an element, as WCAG counts it.
    @MainActor
    private func pixelContrast(_ element: XCUIElement) -> Double {
        guard let image = element.screenshot().image.cgImage else { return 0 }
        var pixels = [UInt8](repeating: 0, count: image.width * image.height * 4)
        guard let context = CGContext(data: &pixels, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return 0 }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let light = stride(from: 0, to: pixels.count, by: 4).map { i in
            zip(pixels[i..<i + 3], [0.2126, 0.7152, 0.0722]).reduce(0.0) { sum, part in
                let value = Double(part.0) / 255
                return sum + part.1 * (value <= 0.03928 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4))
            }
        }
        return ((light.max() ?? 0) + 0.05) / ((light.min() ?? 0) + 0.05)
    }

    /// What is planned comes first; an open session has its own screen, a card and a bar; finishing it shows a summary (klift ADR 0037).
    @MainActor
    func testASession() async throws {
        let today = Date.now.formatted(.iso8601.year().month().day())
        try await send("PUT", "profile", ["level": "journal"])
        try await send("POST", "planned", ["planned_on": today, "kind": "run", "run_kind": "easy", "distance_m": 8_000])
        try launch()
        // A run counts as much as a gym session: no suggestion on a planned day
        XCTAssert(app.buttons["Log this run"].waitForExistence(timeout: 5))
        // Without scrolling. With the largest text sizes you may have to: `KLIFT_LARGE_TEXT` is for looking at those
        let isLarge = ProcessInfo.processInfo.environment["KLIFT_LARGE_TEXT"] != nil
        XCTAssert(app.buttons["Log this run"].isHittable || isLarge)
        XCTAssertFalse(button(startingWith: "Start Pull day").exists)
        shot("1 planned run")
        scrollTo(app.buttons["Start something else"])
        app.buttons["Start something else"].tap()
        app.buttons["Skip"].tap()
        XCTAssert(button(startingWith: "Start Pull day").waitForExistence(timeout: 10))
        if isLarge { scrollTo(button(startingWith: "Start Pull day")) }
        XCTAssert(button(startingWith: "Start Pull day").isHittable)
        shot("2 suggestion")

        // The plan of the session: every lift with its sets, in one list (klift ADR 0069)
        button(startingWith: "Start Pull day").tap()
        XCTAssert(tick("Deadlift", 1).waitForExistence(timeout: 10))
        XCTAssert(app.staticTexts["0 of 4 sets done"].waitForExistence(timeout: 10) || app.otherElements["0 of 4 sets done"].exists)
        XCTAssert(app.staticTexts["+2.5 kg from last time"].exists) // the next step is there already (klift ADR 0058)
        shot("3 open session")
        // The name shows how it is done, and nothing ticked or typed is lost (#131)
        scrollTo(tick("Deadlift", 1))
        tick("Deadlift", 1).tap()
        skipRest()
        fill("Set 3 weight in kg", "150", isFilled: true)
        let name = app.buttons["Deadlift"]
        scrollTo(name)
        name.tap()
        XCTAssert(app.navigationBars["Deadlift"].waitForExistence(timeout: 5))
        shot("3a how it is done")
        app.navigationBars["Deadlift"].buttons["Done"].tap()
        XCTAssert(app.navigationBars["Deadlift"].waitForNonExistence(timeout: 5))
        XCTAssert(tick("Deadlift", 1).isSelected)
        XCTAssertEqual(app.textFields["Set 3 weight in kg"].firstMatch.value as? String, "150")
        for set in 2...3 {
            scrollTo(tick("Deadlift", set))
            tick("Deadlift", set).tap()
            XCTAssert(tick("Deadlift", set).isSelected)
            skipRest()
        }
        XCTAssert(any(containing: "New best").waitForExistence(timeout: 5)) // the lights are at the set: no sheet
        shot("4 one lift done")

        // Elsewhere a bar leads back, and Today has a card
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssert(app.buttons["Continue Pull day"].waitForExistence(timeout: 5))
        shot("5 card")
        openTab("Progress")
        XCTAssert(button(startingWith: "Back to Pull day").waitForExistence(timeout: 5))
        shot("6 bar")
        button(startingWith: "Back to Pull day").tap()

        // Not every set is done: it asks
        app.buttons["Finish"].tap()
        XCTAssert(app.buttons["Finish anyway"].waitForExistence(timeout: 5))
        app.buttons["Finish anyway"].tap()
        XCTAssert(any(containing: "New record: Deadlift").waitForExistence(timeout: 10))
        XCTAssert(app.buttons["Share Deadlift"].exists)
        shot("7 summary")
        closeSummary()
        // Trained, and nothing left: no suggestion
        XCTAssert(app.staticTexts["Pull day done"].waitForExistence(timeout: 5))
        XCTAssertFalse(button(startingWith: "Start Pull day").exists)
        shot("8 done")
    }

    @MainActor
    private func closeSummary() {
        XCTAssert(app.buttons["Done"].waitForExistence(timeout: 10))
        app.buttons["Done"].tap()
        XCTAssert(app.tabBars.buttons["Today"].waitForExistence(timeout: 10))
    }

    // MARK: The gym week (klift ADR 0056)

    private func dayName(_ ahead: Int) -> String { Calendar.current.date(byAdding: .day, value: ahead, to: .now)!.formatted(.dateTime.weekday(.wide).day().month(.wide)) }
    /// As it is in a list: "Mon 28 Dec", with the year when it is another one.
    private func listed(_ ahead: Int) -> String {
        let date = Calendar.current.date(byAdding: .day, value: ahead, to: .now)!, style = Date.FormatStyle.dateTime.weekday(.abbreviated).day().month(.abbreviated)
        return date.formatted(day(ahead).prefix(4) == day(0).prefix(4) ? style : style.year())
    }
    private func weekday(_ ahead: Int) -> Int { (Calendar.current.component(.weekday, from: Calendar.current.date(byAdding: .day, value: ahead, to: .now)!) + 5) % 7 + 1 }

    /// A routine for a weekday shows in every week, and one date can be different.
    @MainActor
    func testGymWeek() async throws {
        let log = try await send("GET", "bootstrap"), exercises = try XCTUnwrap(log["exercises"] as? [[String: Any]])
        for (name, lift) in [("Heavy legs", "Back squat"), ("Push day", "Bench press")] {
            let id = try XCTUnwrap(exercises.first { $0["name"] as? String == lift }?["id"])
            try await send("POST", "routines", ["name": name, "items": [["exercise_id": id, "sets": [["reps": 5], ["reps": 5]]]]])
        }
        try launch()
        openTab("Calendar")
        scrollTo(app.buttons["Plan gym week"])
        app.buttons["Plan gym week"].tap()
        XCTAssert(app.navigationBars["Gym week"].waitForExistence(timeout: 5))
        let name = Calendar.current.date(byAdding: .day, value: 2, to: .now)!.formatted(.dateTime.weekday(.wide))
        let row = app.buttons[name]
        XCTAssertEqual(row.value as? String, "No gym")
        row.tap()
        app.buttons["Heavy legs"].tap()
        XCTAssert(app.buttons["Save gym week"].waitForExistence(timeout: 5))
        XCTAssertEqual(row.value as? String, "Heavy legs")
        shot("1 my gym week")
        app.buttons["Save gym week"].tap()
        XCTAssert(app.buttons["Save gym week"].waitForNonExistence(timeout: 10))
        app.navigationBars.buttons.firstMatch.tap()

        // The next one, and the one a week later
        XCTAssert(any(containing: "\(listed(2)): Heavy legs").waitForExistence(timeout: 5) || app.swipeUpUntil(any(containing: "\(listed(2)): Heavy legs")))
        XCTAssert(any(containing: "\(listed(9)): Heavy legs").exists || app.swipeUpUntil(any(containing: "\(listed(9)): Heavy legs")))
        shot("2 coming up")
        openTab("Today")
        scrollTo(any(containing: "Heavy legs"))
        shot("3 on today")

        // Another routine on one date
        openTab("Calendar")
        func open(_ ahead: Int) {
            scrollUpTo(app.buttons["Earlier month"])
            let cell = button(startingWith: dayName(ahead))
            if !cell.exists { app.buttons["Later month"].tap() }
            XCTAssert(cell.waitForExistence(timeout: 5))
            cell.tap()
        }
        open(2)
        let change = app.buttons["Another routine for this day"]
        XCTAssert(change.waitForExistence(timeout: 5))
        shot("4 one day")
        change.tap()
        XCTAssert(any(containing: "Only for this date").waitForExistence(timeout: 5))
        button(startingWith: "Routine").tap()
        app.buttons["Push day"].tap()
        shot("5 another routine")
        app.navigationBars.buttons["Save"].tap()
        XCTAssert(any(containing: "Push day").waitForExistence(timeout: 10))

        // And skipped, and brought back
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'Push day' AND label BEGINSWITH 'Options'")).firstMatch.tap()
        app.buttons["Skip this time"].tap()
        let back = app.buttons["Bring back Push day"]
        XCTAssert(back.waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["Nothing planned"].exists)
        shot("6 skipped")
        back.tap()
        XCTAssert(change.waitForExistence(timeout: 10))
        let planned = try await send("GET", "bootstrap")["planned"] as? [[String: Any]] ?? []
        XCTAssertEqual(planned.map { $0["weekly_on"] as? String }, [day(2)]) // one row for one date, and none for the other weeks
    }

    /// Klift makes a routine for each gym day. Nothing is saved before you say so.
    @MainActor
    func testKliftMakesAGymWeek() async throws {
        try launch()
        openTab("Calendar")
        scrollTo(app.buttons["Plan gym week"])
        app.buttons["Plan gym week"].tap()
        let make = app.buttons["Suggest routines"]
        scrollTo(make)
        make.tap()
        XCTAssert(app.navigationBars["Suggest routines"].waitForExistence(timeout: 5))
        let accept = button(startingWith: "Save gym week")
        XCTAssertFalse(accept.exists)
        // The page behind it has the same names
        for name in ["Monday", "Tuesday", "Thursday", "Friday"] { try XCTUnwrap(app.buttons.matching(identifier: name).allElementsBoundByIndex.first(where: \.isHittable)).tap() }
        XCTAssert(accept.waitForExistence(timeout: 5))
        XCTAssert(accept.label.contains("4 routines"))
        shot("7 days")
        let other = app.buttons["Other exercises for Monday"]
        XCTAssert(other.exists || app.swipeUpUntil(other))
        scrollTo(other)
        shot("8 proposal")
        other.tap()
        XCTAssert(any(containing: "2 of").waitForExistence(timeout: 5))
        let none = try await send("GET", "bootstrap")["routines"] as? [Any]
        XCTAssertEqual(none?.count, 0)
        accept.tap()
        XCTAssert(app.navigationBars["Suggest routines"].waitForNonExistence(timeout: 10))
        XCTAssertEqual(app.buttons["Monday"].value as? String, "Upper body A")
        XCTAssertEqual(app.buttons["Friday"].value as? String, "Lower body B")
        XCTAssertEqual(app.buttons["Sunday"].value as? String, "No gym")
        shot("9 saved")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssert(any(containing: "Lower body").waitForExistence(timeout: 5))
        let ahead = (1...7).first { weekday($0) == 1 }!
        XCTAssert(any(containing: "\(listed(ahead)): Upper body A").exists || app.swipeUpUntil(any(containing: "\(listed(ahead)): Upper body A")))
    }

    // MARK: The Run tab (klift ADR 0053)

    private func day(_ ahead: Int) -> String { Calendar.current.date(byAdding: .day, value: ahead, to: .now)!.formatted(.iso8601.year().month().day()) }

    /// Runs of the last weeks, three races of which one is years old, and a plan.
    @MainActor
    private func seedRuns(plans: Bool = true) async throws {
        try await send("PUT", "profile", ["level": "journal"])
        for (ago, metres, seconds, kind, title) in [(2, 8_200, 2_710, "easy", ""), (4, 6_000, 1_790, "tempo", ""), (8, 16_100, 5_800, "long", ""), (12, 7_500, 2_500, "easy", ""), (17, 14_000, 5_000, "long", ""),
                                                    (24, 9_000, 3_000, "easy", ""), (33, 12_000, 4_100, "long", ""), (47, 10_000, 2_890, "race", "Leeds 10K"), (61, 11_000, 3_900, "long", ""),
                                                    (230, 21_250, 6_730, "race", "Reading Half"), (1_400, 21_097, 7_105, "race", "Great Scottish Run")] {
            try await send("POST", "runs", ["performed_on": day(-ago), "distance_m": metres, "duration_s": seconds, "kind": kind, "title": title])
        }
        for (ahead, metres, kind) in !plans ? [] : [(1, 8_000, "easy"), (2, 17_000, "long"), (5, 7_000, "tempo"), (9, 18_000, "long"), (16, 19_000, "long")] {
            try await send("POST", "planned", ["planned_on": day(ahead), "kind": "run", "run_kind": kind, "distance_m": metres])
        }
    }

    /// A suggested route for today's run: it is still there after a restart, and the logged run brings it along (klift ADR 0078). Run seed.py first.
    /// The position and the streets are fakes. With a server that asks to agree to the notice, it agrees on the way.
    @MainActor
    func testRoute() async throws {
        app.launchEnvironment["KLIFT_ROUTES"] = "fake"
        _ = try await send("PUT", "profile", ["level": "journal"])
        _ = try await send("POST", "planned", ["planned_on": day(0), "kind": "run", "run_kind": "easy", "distance_m": 5_000])
        try launch()
        openTab("Run")
        let suggest = app.buttons["Suggest a route"], see = app.buttons["See the route"], use = app.buttons["Use this route"], another = app.buttons["Another route"]
        scrollTo(suggest)
        suggest.tap()
        XCTAssert(app.staticTexts["Starts and ends where you are"].waitForExistence(timeout: 20))
        sleep(3) // the map
        shot("route 1 suggestion")
        another.tap()
        XCTAssert(app.staticTexts["Starts and ends where you are"].waitForExistence(timeout: 20))
        use.tap()
        let agree = app.buttons["Agree"]
        if agree.waitForExistence(timeout: 3) {
            XCTAssertFalse(agree.isEnabled)
            shot("route 2 agree")
            for start in ["I am 16", "I agree"] {
                let toggle = app.switches.matching(NSPredicate(format: "label BEGINSWITH %@", start)).firstMatch
                scrollTo(toggle)
                toggle.switches.firstMatch.tap()
            }
            scrollTo(agree)
            agree.tap()
        }
        XCTAssert(see.waitForExistence(timeout: 10))

        app.terminate()
        try launch()
        openTab("Run")
        scrollTo(see)
        see.tap()
        XCTAssert(app.buttons["Take it off"].waitForExistence(timeout: 20))
        sleep(3)
        shot("route 3 kept")
        app.buttons["Other ways"].tap()
        app.buttons["Draw it"].tap()
        let map = app.otherElements["Map to draw on"].firstMatch
        XCTAssert(app.navigationBars["Draw a route"].waitForExistence(timeout: 5))
        sleep(2)
        let window = app.windows.firstMatch
        for place in [CGVector(dx: 0.3, dy: 0.3), CGVector(dx: 0.7, dy: 0.35), CGVector(dx: 0.6, dy: 0.5)] {
            window.coordinate(withNormalizedOffset: place).tap()
            sleep(1)
        }
        XCTAssert(app.buttons["Use this route"].isEnabled, "no points drawn on \(map)")
        sleep(2)
        shot("route 4 drawing")
        app.navigationBars["Draw a route"].buttons["Close"].tap()
        app.navigationBars["Route"].buttons["Close"].tap()

        let log = app.buttons["Log this run"].firstMatch
        scrollTo(log)
        log.tap()
        let minutes = app.textFields["Time, Minutes"]
        XCTAssert(minutes.waitForExistence(timeout: 5))
        minutes.tap()
        minutes.typeText("30")
        scrollTo(app.buttons["Take it off"])
        sleep(3)
        shot("route 5 editor")
        app.navigationBars.buttons["Save"].tap()
        XCTAssert(app.navigationBars["Log a run"].waitForNonExistence(timeout: 10))
        let saved = try await send("GET", "bootstrap")
        let runs = try XCTUnwrap(saved["runs"] as? [[String: Any]])
        XCTAssertEqual(runs.first { $0["performed_on"] as? String == day(0) }?["has_route"] as? Bool, true)
    }

    /// Km a week, what is planned, what was run and what it adds up to. The tab is only there for who runs with Klift.
    @MainActor
    func testRunTab() async throws {
        try launch()
        XCTAssertFalse(app.tabBars.buttons["Run"].exists) // "Weights only"
        app.terminate()
        try await seedRuns()
        try launch()
        openTab("Run")
        XCTAssert(any(containing: "km this week").waitForExistence(timeout: 5))
        shot("1 runs")
        XCTAssert(app.tabBars.buttons.count == 5)
        scrollTo(button(startingWith: "All 5 planned runs"))
        shot("2 coming up")
        button(startingWith: "All 5 planned runs").tap()
        XCTAssert(app.navigationBars["Planned runs"].waitForExistence(timeout: 5))
        shot("3 planned runs")
        app.navigationBars.buttons.firstMatch.tap()
        scrollTo(button(startingWith: "All distances")) // six easy and long runs of the last six weeks (klift ADR 0074)
        shot("3a race prediction")
        button(startingWith: "All distances").tap()
        XCTAssert(app.navigationBars["Race prediction"].waitForExistence(timeout: 5) && any(containing: "Half marathon").waitForExistence(timeout: 5))
        shot("3b all distances")
        app.navigationBars.buttons.firstMatch.tap()
        scrollTo(button(startingWith: "All 10 runs"))
        button(startingWith: "All 10 runs").tap()
        XCTAssert(app.navigationBars["All runs"].waitForExistence(timeout: 5))
        XCTAssert(any(containing: "Leeds 10K").waitForExistence(timeout: 5) || app.swipeUpUntil(any(containing: "Leeds 10K")))
        shot("4 all runs")
        app.navigationBars.buttons.firstMatch.tap()
        scrollTo(any(containing: "Longest run"))
        shot("5 statistics")
    }

    /// Hold a run of the week and drag it to another day, or move it with "…". Next week, so that it works on a Sunday too (klift-ios #83).
    @MainActor
    func testMoveRuns() async throws {
        let monday = Calendar(identifier: .iso8601).dateInterval(of: .weekOfYear, for: .now)!.end.addingTimeInterval(12 * 3_600) // noon: `.iso8601` writes the day in UTC, and midnight here is the day before
        func day(_ n: Int) -> String { Calendar.current.date(byAdding: .day, value: n, to: monday)!.formatted(.iso8601.year().month().day()) }
        try await seedRuns(plans: false)
        for (n, metres, kind) in [(0, 8_000, "easy"), (3, 7_000, "tempo"), (5, 17_000, "long")] {
            try await send("POST", "planned", ["planned_on": day(n), "kind": "run", "run_kind": kind, "distance_m": metres])
        }
        try launch()
        openTab("Run")
        XCTAssert(app.buttons["Later week"].waitForExistence(timeout: 5))
        shot("a this week")
        app.buttons["Later week"].tap()
        XCTAssert(app.staticTexts["Next week"].waitForExistence(timeout: 5))
        let easy = any(containing: "Easy run 8 km, planned"), long = any(containing: "Long run 17 km, planned")
        XCTAssert(easy.waitForExistence(timeout: 5) && long.exists)
        shot("b next week")
        let from = easy.frame, column = (long.frame.midX - from.midX) / 5
        let start = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: from.midX, dy: from.midY))
        start.press(forDuration: 0.6, thenDragTo: start.withOffset(CGVector(dx: column * 2, dy: 10)), withVelocity: .slow, thenHoldForDuration: 0.3)
        XCTAssert(button(startingWith: "Undo").waitForExistence(timeout: 10))
        shot("c dragged")
        XCTAssertEqual(easy.frame.midX, from.midX + column * 2, accuracy: 4)
        app.buttons["Undo"].tap()
        XCTAssert(app.buttons["Undo"].waitForNonExistence(timeout: 10))
        for _ in 0..<20 where abs(easy.frame.midX - from.midX) > 4 { usleep(250_000) }
        XCTAssertEqual(easy.frame.midX, from.midX, accuracy: 4)
        // A finger that moves at once scrolls the page
        start.press(forDuration: 0.01, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -200)))
        XCTAssertLessThan(easy.frame.midY, from.midY - 50)
        shot("d further down")
        scrollTo(any(containing: "Km a week"))
        app.swipeUp()
        shot("e km a week")
        // The same with the menu
        openTab("Today")
        let options = app.buttons["Options for Easy run 8 km"]
        scrollTo(options)
        options.tap()
        app.buttons["Move to another day"].firstMatch.tap()
        XCTAssert(app.buttons["Another day…"].waitForExistence(timeout: 5))
        shot("f menu")
        app.buttons["Today"].firstMatch.tap()
        XCTAssert(app.buttons["Undo"].waitForExistence(timeout: 10))
        shot("g moved")
        scrollUpTo(app.buttons["Log this run"])
        XCTAssert(app.buttons["Log this run"].exists)
    }

    /// Today's run goes to tomorrow, and lifting takes its place from the note, with stretching on (klift-ios #127).
    @MainActor
    func testAddLiftingDay() async throws {
        app.launchEnvironment["KLIFT_LOCAL_USER"] = "lifting-\(UUID().uuidString)" // nothing lifted: no suggestion takes the card
        try await send("PUT", "profile", ["level": "journal"])
        try await send("POST", "planned", ["planned_on": day(0), "kind": "run", "run_kind": "easy", "distance_m": 5_000])
        let weekday = (Calendar(identifier: .gregorian).component(.weekday, from: .now) + 5) % 7 + 1
        try await send("PUT", "stretching/plan", ["goal": "toe_touch", "days": [weekday], "started_on": day(0)])
        try launch()
        let today = app.buttons["Add lifting today"]
        scrollTo(today)
        shot("a today with a run")
        openTab("Calendar")
        let options = app.buttons["Options for Easy run 5 km"]
        scrollTo(options)
        options.tap()
        app.buttons["Move to another day"].firstMatch.tap()
        XCTAssert(button(startingWith: "Tomorrow").waitForExistence(timeout: 5))
        button(startingWith: "Tomorrow").tap()
        let add = app.buttons["Add lifting"].firstMatch
        XCTAssert(add.waitForExistence(timeout: 10))
        shot("b moved")
        add.tap()
        XCTAssert(app.navigationBars["Add lifting"].waitForExistence(timeout: 5))
        XCTAssert(app.staticTexts["Also that day: Stretching"].exists)
        shot("c add lifting")
        button(startingWith: "Decide on the day").tap()
        XCTAssert(app.navigationBars["Add lifting"].waitForNonExistence(timeout: 10))
        XCTAssert(app.buttons["Options for Gym"].firstMatch.waitForExistence(timeout: 10))
        shot("d in the calendar")
        openTab("Today")
        XCTAssertFalse(app.buttons["Add lifting today"].exists) // it is there now
        shot("e today")
    }

    /// A city, a day with a race, the race in the plan, and the scoreboard
    @MainActor
    func testRaces() async throws {
        try await seedRuns()
        let list = try await send("GET", "races"), races = try XCTUnwrap(list["races"] as? [[String: Any]])
        let soon = races.filter { $0["city"] as? String == "london" && ($0["held_on"] as? String ?? "") > day(0) }
        guard let race = soon.first, let name = race["name"] as? String, let on = race["held_on"] as? String, let distances = race["distances_m"] as? [Int] else { throw XCTSkip("the list has no coming race in London: go through app/races.py") }
        try launch()
        openTab("Run")
        app.segmentedControls.buttons["Races"].tap()
        XCTAssert(any(containing: "Choose a city").waitForExistence(timeout: 10))
        shot("1 no city")
        scrollTo(button(startingWith: "City")) // under the way to your race
        button(startingWith: "City").tap()
        app.buttons["London"].tap()
        let month = try Date(on, strategy: .iso8601.year().month().day()), next = button(startingWith: "Next: ")
        if !Calendar.current.isDate(month, equalTo: .now, toGranularity: .month) {
            XCTAssert(next.waitForExistence(timeout: 5) || app.swipeUpUntil(next))
            shot("2 empty month")
            next.tap()
        }
        let row = button(startingWith: name)
        XCTAssert(row.waitForExistence(timeout: 5) || app.swipeUpUntil(row))
        shot("3 month")
        row.tap()
        let add = app.buttons["Add to plan"]
        XCTAssert(add.waitForExistence(timeout: 5))
        sleep(1)
        XCTAssert(add.isHittable || ProcessInfo.processInfo.environment["KLIFT_LARGE_TEXT"] != nil) // in view without scrolling, on an iPhone SE too
        if !add.isHittable { scrollTo(add) }
        XCTAssert(app.links["Organiser's site"].exists || app.buttons["Organiser's site"].exists)
        shot("4 the day")
        add.tap()
        if distances.count > 1 { app.buttons["10 km"].firstMatch.tap() }
        XCTAssert(any(containing: "In your plan").waitForExistence(timeout: 10))
        XCTAssertFalse(add.exists) // once is enough
        shot("5 in the plan")
        let planned = try await send("GET", "bootstrap")["planned"] as? [[String: Any]] ?? []
        XCTAssertEqual(planned.filter { $0["run_kind"] as? String == "race" && $0["title"] as? String == name && $0["planned_on"] as? String == on }.count, 1)
        app.swipeDown(velocity: .fast)
        XCTAssert(any(containing: "to go").waitForExistence(timeout: 5))
        shot("6 next race")

        // The scoreboard: the best real time for each distance, and a race from years ago too
        scrollTo(any(containing: "Best times"))
        scrollTo(button(startingWith: "Great Scottish Run"))
        XCTAssert(any(containing: "1:52:10").exists) // 21.25 km on the watch is still a half marathon, and faster than the older one
        shot("7 scoreboard")
        scrollTo(app.buttons["Log a race"])
        app.buttons["Log a race"].tap()
        let field = app.textFields["Name of the race, such as Reading Half"]
        XCTAssert(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("Parkrun special")
        app.textFields["8.2"].tap()
        app.textFields["8.2"].typeText("5")
        app.textFields["min"].tap()
        app.textFields["min"].typeText("24")
        shot("8 log a race")
        app.navigationBars.buttons["Save"].tap()
        XCTAssert(button(startingWith: "Parkrun special").waitForExistence(timeout: 10) || app.swipeUpUntil(button(startingWith: "Parkrun special")) || app.swipeDownUntil(button(startingWith: "Parkrun special")))
        shot("9 on the board")
    }

    /// Races to complete (klift ADR 0057): a race from the log, one you add, one in the plan, and one that isn't it after all.
    @MainActor
    func testRaceLists() async throws {
        try await seedRuns()
        try await send("POST", "runs", ["performed_on": "2026-10-04", "distance_m": 21_097, "duration_s": 6_600, "kind": "race", "title": "Cardiff Half Marathon", "race_key": "cardiff-half"])
        try launch()
        openTab("Run")
        app.segmentedControls.buttons["Races"].tap()
        let lists = button(startingWith: "Race lists")
        XCTAssert(lists.waitForExistence(timeout: 10))
        XCTAssert(lists.label.contains("SuperHalfs Originals: 1 of 6"))
        shot("1 races")
        scrollTo(lists)
        lists.tap()
        let originals = button(startingWith: "SuperHalfs Originals")
        XCTAssert(originals.waitForExistence(timeout: 5))
        XCTAssert(button(startingWith: "European Marathon Classics").exists)
        shot("2 lists")
        originals.tap()
        XCTAssert(app.staticTexts["Done, fastest first"].waitForExistence(timeout: 5))
        XCTAssert(button(startingWith: "Cardiff Half Marathon").label.contains("1:50:00"))
        shot("3 superhalfs")

        // One that is in the log already
        let valencia = button(startingWith: "Medio Maratón Valencia")
        XCTAssert(valencia.exists || app.swipeUpUntil(valencia))
        scrollTo(valencia)
        valencia.tap()
        let choose = app.buttons["Choose a race you ran"]
        XCTAssert(choose.waitForExistence(timeout: 5))
        shot("4 a race")
        choose.tap()
        button(startingWith: "Reading Half").tap()
        XCTAssert(choose.waitForExistence(timeout: 10))
        XCTAssert(any(containing: "1:52:10").waitForExistence(timeout: 5))
        shot("5 chosen")
        if any(containing: "Add to plan").exists {
            button(startingWith: "Add to plan").tap()
            XCTAssert(any(containing: "In your plan on").waitForExistence(timeout: 10))
        }
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssert(any(containing: "of 6").waitForExistence(timeout: 5))
        XCTAssertFalse(any(containing: "Klift doesn't know").exists)
        shot("6 two")

        // It was another race: off the list, and still in the log
        scrollUpTo(valencia)
        valencia.tap()
        button(startingWith: "Options for your race").tap()
        app.buttons["Not this race"].tap()
        XCTAssert(any(containing: "Not in your log yet").waitForExistence(timeout: 10))
        let runs = try await send("GET", "bootstrap")["runs"] as? [[String: Any]] ?? []
        XCTAssertEqual(runs.first { $0["title"] as? String == "Reading Half" }?["race_key"] as? String, "")

        // And one from another year
        button(startingWith: "I ran it").tap()
        XCTAssert(app.textFields["min"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.textFields["Name of the race, such as Reading Half"].value as? String, "Medio Maratón Valencia")
        app.textFields["min"].tap()
        app.textFields["min"].typeText("105")
        shot("7 log it")
        app.navigationBars.buttons["Save"].tap()
        XCTAssert(any(containing: "1:45:00").waitForExistence(timeout: 10))
        app.navigationBars.buttons.firstMatch.tap()
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssert(any(containing: "2 of 6").waitForExistence(timeout: 5))
        shot("8 lists again")
    }

    /// A race whose entries close within a week: the reminder, the banner on Today, and a race that is full (klift ADR 0054)
    @MainActor
    func testRaceReminder() async throws {
        try await seedRuns(plans: false)
        let list = try await send("GET", "races"), races = try XCTUnwrap(list["races"] as? [[String: Any]]), cities = try XCTUnwrap(list["cities"] as? [[String: Any]])
        func text(_ race: [String: Any], _ key: String) -> String { race[key] as? String ?? "" }
        let open = races.filter { text($0, "entries") == "open" && text($0, "held_on") > day(0) }
        guard let soon = open.first(where: { text($0, "closes_on") >= day(0) && text($0, "closes_on") <= day(7) }), let full = races.first(where: { text($0, "entries") == "full" && text($0, "held_on") > day(0) })
        else { throw XCTSkip("no race closes within a week: go through app/races.py") }
        var shown = 0 // the month: it stays when the city changes
        func choose(_ race: [String: Any]) throws {
            scrollUpTo(button(startingWith: "City"))
            button(startingWith: "City").tap()
            app.buttons[text(try XCTUnwrap(cities.first { text($0, "id") == text(race, "city") }), "name")].tap()
            // the rows are below the screen on an iPhone SE, so count the months
            let first = Calendar.current.dateInterval(of: .month, for: .now)!.start, on = try Date(text(race, "held_on"), strategy: .iso8601.year().month().day())
            let month = Calendar.current.dateComponents([.month], from: first, to: on).month ?? 0
            for _ in 0..<abs(month - shown) { app.buttons[month > shown ? "Later month" : "Earlier month"].tap() }
            shown = month
            let row = button(startingWith: text(race, "name"))
            scrollTo(row)
            row.tap()
        }
        try launch()
        XCTAssertFalse(any(containing: "Entries close").exists)
        openTab("Run")
        app.segmentedControls.buttons["Races"].tap()
        XCTAssert(any(containing: "Choose a city").waitForExistence(timeout: 10))
        try choose(full)
        XCTAssert(any(containing: "Full. Some races").waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Remind me before entries close"].exists)
        sleep(1)
        shot("1 full")
        try choose(soon)
        let remind = app.buttons["Remind me before entries close"]
        XCTAssert(remind.waitForExistence(timeout: 5))
        scrollTo(remind)
        shot("2 open")
        remind.tap()
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"] // asked once
        if allow.waitForExistence(timeout: 4) { allow.tap() }
        XCTAssert(any(containing: "On Today until entries close").waitForExistence(timeout: 5))
        XCTAssertFalse(remind.exists)
        shot("3 reminder on")

        openTab("Today")
        let banner = button(containing: text(soon, "name")), close = button(startingWith: "Close the reminder for")
        XCTAssert(banner.waitForExistence(timeout: 5))
        shot("4 banner")
        XCTAssert(banner.isHittable && close.isHittable) // seen without scrolling
        if ProcessInfo.processInfo.environment["KLIFT_LARGE_TEXT"] == nil { // the banner doesn't push Start under the tab bar, on an iPhone SE too. `isHittable` doesn't see that
            XCTAssertLessThanOrEqual(button(startingWith: "Start ").firstMatch.frame.maxY, app.tabBars.firstMatch.frame.minY)
        }
        // It is kept on the phone, and the race opens from it
        app.terminate()
        try launch()
        XCTAssert(banner.waitForExistence(timeout: 10))
        scrollTo(banner)
        banner.tap()
        XCTAssert(any(containing: "On Today until entries close").waitForExistence(timeout: 10))
        shot("5 opened from the banner")
        openTab("Today")
        scrollTo(close)
        close.tap()
        XCTAssert(close.waitForNonExistence(timeout: 5))
        shot("6 closed")
        // One further ahead gets a notification, and no banner yet
        if let ahead = open.first(where: { text($0, "closes_on") > day(9) }) {
            openTab("Run")
            try choose(ahead)
            scrollTo(remind)
            remind.tap()
            XCTAssert(any(containing: "Klift reminds you on").waitForExistence(timeout: 5))
            shot("7 further ahead")
            openTab("Today")
            sleep(1)
            XCTAssertFalse(close.exists)
        }
    }

    /// Straight to the test server, for what is set up before the app opens.
    @MainActor
    @discardableResult
    private func send(_ method: String, _ path: String, _ body: [String: Any]? = nil) async throws -> [String: Any] {
        guard let server = ProcessInfo.processInfo.environment["KLIFT_LOCAL_SERVER"].flatMap(URL.init(string:)) else { throw XCTSkip("no local server") }
        var request = URLRequest(url: server.appending(path: "api/v1/" + path))
        request.httpMethod = method
        request.httpBody = try body.map { try JSONSerialization.data(withJSONObject: $0) }
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let (data, answer) = try await URLSession.shared.data(for: request)
        XCTAssertLessThan((answer as? HTTPURLResponse)?.statusCode ?? 500, 300)
        return try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
    }

    /// An open session that started 40 minutes ago, with one lift that was just saved.
    @MainActor
    private func startOnServer(_ name: String) async throws -> (id: String, saved: Date) {
        let log = try await send("GET", "bootstrap"), exercises = try XCTUnwrap(log["exercises"] as? [[String: Any]])
        let deadlift = try XCTUnwrap(exercises.first { $0["name"] as? String == "Deadlift" }?["id"])
        let start = Date.now.addingTimeInterval(-40 * 60)
        let session = try await send("POST", "sessions", ["performed_on": Date.now.formatted(.iso8601.year().month().day()), "title": name, "started_at": start.formatted(.iso8601)])
        let id = try XCTUnwrap(session["id"] as? String)
        let lift = try await send("POST", "entries", ["session_id": id, "exercise_id": deadlift, "sets": [["weight_kg": 140, "reps": 5]]])
        return (id, try XCTUnwrap(time(lift["created_at"])))
    }

    private func time(_ value: Any?) -> Date? { (value as? String).flatMap { try? Date($0, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: $0.contains("."))) } }

    /// Your colour and name stay on this phone, for one person (klift ADR 0067).
    @MainActor
    func testYourColour() throws {
        func open(as user: String) {
            app.terminate()
            app.launchEnvironment["KLIFT_LOCAL_USER"] = user
            app.launch()
            XCTAssert(app.navigationBars.buttons["Settings"].waitForExistence(timeout: 20))
            openSettings()
            XCTAssert(app.buttons["Pink"].waitForExistence(timeout: 5))
        }
        app.launchEnvironment["KLIFT_LOCAL_USER"] = "cat"
        try launch()
        open(as: "cat")
        app.buttons["Pink"].tap()
        let name = app.textFields["Your name"]
        name.tap()
        name.typeText("Cat\n")
        XCTAssert(app.buttons["Pink"].isSelected && !app.buttons["Blue"].isSelected)
        XCTAssert(app.buttons["Platform"].isSelected) // the icon
        shot("1 you")
        app.navigationBars["Settings"].buttons["Done"].tap()
        sleep(1)
        shot("2 today in your colour")
        open(as: "cat")
        XCTAssert(app.buttons["Pink"].isSelected)
        XCTAssertEqual(name.value as? String, "Cat")
        open(as: "dan")
        XCTAssert(app.buttons["Blue"].isSelected)
        XCTAssertNotEqual(name.value as? String, "Cat")
    }

    /// The first time in Klift (klift ADR 0067). It needs a server without a log: `seed.py` can't take away the answer about what you train.
    @MainActor
    func testFirstDay() async throws {
        guard ProcessInfo.processInfo.environment["KLIFT_LOCAL_SERVER"] != nil else { throw XCTSkip("no local server") }
        let log = try await send("GET", "bootstrap")
        guard log["profile"] is NSNull, (log["sessions"] as? [Any])?.isEmpty == true, (log["routines"] as? [Any])?.isEmpty == true else { throw XCTSkip("this server has a log") }
        app.launchEnvironment["KLIFT_LOCAL_USER"] = "new"
        try launch(showing: any(containing: "What do you train?"))
        XCTAssert(app.buttons["Lifting: Sets, plates, records"].isSelected)
        button(startingWith: "Running").tap()
        shot("1 what you train")
        app.buttons["Next"].tap()
        XCTAssert(any(containing: "What can you squat?").waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Next"].isEnabled) // an empty bar is no answer
        app.buttons["Add a pair of 25 kg plates"].tap()
        app.buttons["2.5 kg more"].tap()
        app.buttons["One rep more"].tap()
        shot("2 a set you did")
        app.buttons["Next"].tap()
        app.buttons["Green"].tap()
        let name = app.textFields["Your name"]
        name.tap()
        name.typeText("Alex\n")
        shot("3 your colour")
        app.buttons["Go to today"].tap()
        XCTAssert(app.tabBars.buttons["Run"].waitForExistence(timeout: 15)) // the tab of who runs
        shot("4 today")
        let saved = try await send("GET", "bootstrap"), sets = ((saved["entries"] as? [[String: Any]])?.first?["sets"] as? [[String: Any]])?.first
        XCTAssertEqual((saved["sessions"] as? [Any])?.count, 1)
        XCTAssertEqual(sets?["weight_kg"] as? Double, 72.5)
        XCTAssertEqual(sets?["reps"] as? Int, 6)
        XCTAssertEqual((saved["profile"] as? [String: Any])?["level"] as? String, "journal")
        app.terminate()
        try launch() // it doesn't ask again
        XCTAssertFalse(any(containing: "What do you train?").exists)
    }

    /// The month to look back on, from the Calendar (klift ADR 0067).
    @MainActor
    func testMonth() async throws {
        _ = try await startOnServer("Evening") // a day in this month, whatever day it is
        try launch(showing: app.buttons["Finish session"])
        openTab("Calendar")
        let month = Date.now.formatted(.dateTime.month(.wide)), look = button(startingWith: "Look back on \(month)")
        scrollTo(look)
        look.tap()
        XCTAssert(app.staticTexts["Your \(month)"].waitForExistence(timeout: 5))
        XCTAssert(any(containing: "trained so far").exists)
        XCTAssert(app.buttons["Share Your \(month)"].waitForExistence(timeout: 5))
        XCTAssert(app.buttons["Share Your \(month)"].isEnabled && app.buttons["Share Your \(month)"].isHittable)
        shot("1 the month")
    }

    /// The end of a session on the server, once it has one.
    @MainActor
    private func savedEnd(of session: String) async throws -> Date? {
        for _ in 0..<20 {
            if let end = time(try await send("GET", "sessions/" + session)["ended_at"]) { return end }
            try await Task.sleep(for: .seconds(1))
        }
        return nil
    }

    /// Finishing and deleting work without a connection, survive closing the app, and arrive later (klift ADR 0042).
    @MainActor
    func testFinishWithoutAConnection() async throws {
        let (id, _) = try await startOnServer("Evening"), nowhere = "http://localhost:9"
        try launch(showing: app.buttons["Finish session"]) // the app opens on the open session
        sleep(3) // the copy is written a moment after the log came in
        let server = app.launchEnvironment["KLIFT_LOCAL_SERVER"]
        func open(_ address: String?) {
            app.terminate()
            app.launchEnvironment["KLIFT_LOCAL_SERVER"] = address
            app.launch()
        }
        open(nowhere)
        XCTAssert(app.buttons["Finish session"].waitForExistence(timeout: 10))
        app.buttons["Finish session"].tap()
        let tapped = Date.now
        XCTAssert(app.staticTexts["Evening done"].waitForExistence(timeout: 2))
        XCTAssert(app.staticTexts["Not saved yet. Klift keeps trying."].waitForExistence(timeout: 5))
        shot("1 summary, not saved yet")
        closeSummary()
        let note = app.staticTexts["Evening is finished on this iPhone, but not saved yet. Klift keeps trying."]
        XCTAssert(note.waitForExistence(timeout: 5))
        XCTAssert(app.staticTexts["Evening done"].exists)
        shot("2 today, not saved yet")
        let before = try await send("GET", "sessions/" + id)
        XCTAssert(before["ended_at"] is NSNull)

        open(nowhere) // still finished after closing the app
        XCTAssert(note.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["Continue Evening"].exists)
        open(server)
        let end = try await savedEnd(of: id)
        XCTAssertEqual(try XCTUnwrap(end).timeIntervalSince(tapped), 0, accuracy: 5) // when it was tapped, not when it arrived
        XCTAssert(note.waitForNonExistence(timeout: 10))
        XCTAssert(app.staticTexts["Evening done"].exists)
        sleep(2)

        open(nowhere)
        XCTAssert(app.buttons["Look back"].waitForExistence(timeout: 10))
        app.buttons["Look back"].tap()
        app.navigationBars.buttons["More"].tap()
        app.buttons["Delete session"].tap()
        XCTAssert(app.staticTexts["This also deletes 1 lift. It can't be undone."].waitForExistence(timeout: 5))
        app.alerts.buttons["Delete"].tap()
        XCTAssert(app.staticTexts["Evening is deleted on this iPhone, but not saved yet. Klift keeps trying."].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Evening done"].exists)
        shot("3 deleted, not saved yet")
        open(server)
        XCTAssert(app.tabBars.buttons["Today"].waitForExistence(timeout: 10))
        var ids: [String] = [id]
        for _ in 0..<20 where ids.contains(id) {
            try await Task.sleep(for: .seconds(1))
            ids = (try await send("GET", "bootstrap")["sessions"] as? [[String: Any]] ?? []).compactMap { $0["id"] as? String }
        }
        XCTAssertFalse(ids.contains(id))
        XCTAssertEqual(ids.count, 5) // only that one
    }

    /// What waits on the phone opens again for the same person. Someone else gets none of it, and nothing of it is sent for them.
    @MainActor
    func testAnotherPerson() async throws {
        let (id, _) = try await startOnServer("Evening")
        app.launchEnvironment["KLIFT_LOCAL_USER"] = "ana"
        try launch(showing: app.buttons["Finish session"])
        sleep(3) // the copy is written a moment after the log came in
        let server = app.launchEnvironment["KLIFT_LOCAL_SERVER"]
        func open(_ address: String?, as user: String) {
            app.terminate()
            app.launchEnvironment["KLIFT_LOCAL_SERVER"] = address
            app.launchEnvironment["KLIFT_LOCAL_USER"] = user
            app.launch()
        }
        app.buttons["Add lift"].tap()
        find("back squat")
        button(startingWith: "Back squat").tap()
        XCTAssert(tick("Back squat", 1).waitForExistence(timeout: 5))
        scrollTo(tick("Back squat", 1))
        tick("Back squat", 1).tap()
        sleep(1)
        open(server, as: "ana")
        XCTAssert(tick("Back squat", 1).waitForExistence(timeout: 10) && tick("Back squat", 1).isSelected) // Ana's set is still ticked
        shot("1 the same person")
        open(server, as: "ben")
        XCTAssert(app.buttons["Finish session"].waitForExistence(timeout: 10))
        XCTAssertFalse(tick("Back squat", 1).exists || app.buttons["Skip the rest"].exists)
        shot("2 someone else")

        // Ben finishes without a connection, and Ana opens the app: his finish is not sent as hers
        sleep(3)
        open("http://localhost:9", as: "ben")
        XCTAssert(app.buttons["Finish session"].waitForExistence(timeout: 10))
        app.buttons["Finish session"].tap()
        XCTAssert(app.staticTexts["Evening done"].waitForExistence(timeout: 5))
        open(server, as: "ana")
        XCTAssert(app.buttons["Finish session"].waitForExistence(timeout: 10))
        sleep(4)
        let session = try await send("GET", "sessions/" + id)
        XCTAssert(session["ended_at"] is NSNull)
    }

    /// Apple Health is asked about once, and waits for the same person after a sign-out. Someone else is asked again (#112).
    @MainActor
    func testAppleHealthIsRemembered() async throws {
        try await send("PUT", "profile", ["level": "runs", "runs_per_week": 3])
        let me = "health-\(UUID().uuidString)" // a new person: nothing is answered on this phone
        app.launchEnvironment["KLIFT_LOCAL_USER"] = me
        try launch()
        let ask = app.staticTexts["Use Apple Health?"]
        func open(as user: String) {
            app.terminate()
            app.launchEnvironment["KLIFT_LOCAL_USER"] = user
            app.launch()
            XCTAssert(app.tabBars.buttons["Today"].waitForExistence(timeout: 20))
            XCTAssert(app.navigationBars.buttons["Settings"].waitForExistence(timeout: 20))
        }
        func signOut() throws {
            scrollTo(app.buttons["Sign out"])
            app.buttons["Sign out"].tap()
            sleep(1)
            shot("sign out")
            try XCTUnwrap(app.buttons.matching(identifier: "Sign out").allElementsBoundByIndex.last { $0.isHittable }).tap() // the question lies over the list
            XCTAssert(app.tabBars.buttons["Today"].waitForNonExistence(timeout: 15))
        }
        XCTAssert(ask.waitForExistence(timeout: 10))
        scrollTo(app.buttons["Turn on"])
        shot("1 asked")
        app.buttons["Turn on"].tap()
        // The question of iOS, only the first time on a phone. Another process shows it
        let sheet = XCUIApplication(bundleIdentifier: "com.apple.HealthPrivacyService"), all = sheet.cells["UIA.Health.AuthSheet.AllCategoryButton"]
        if all.waitForExistence(timeout: 8) {
            all.tap()
            shot("2 iOS asks")
            // iOS 27 asks on a second page how much of it
            func element(_ labels: [String]) -> XCUIElement { sheet.descendants(matching: .any).matching(NSPredicate(format: "label IN %@", labels)).firstMatch }
            let go = element(["Continue", "Allow"]), everything = element(["All Recorded Data and Future Data"])
            for _ in 0..<4 where !(go.exists && go.isHittable) { sheet.swipeUp() }
            go.tap()
            if everything.waitForExistence(timeout: 4) {
                everything.tap()
                element(["Allow"]).tap()
            }
        }
        XCTAssert(ask.waitForNonExistence(timeout: 15))

        openSettings()
        let runs = app.switches["Read runs from Apple Health"], others = app.switches["Read other workouts from Apple Health"], night = app.switches["Use sleep in the check-in"]
        scrollTo(night)
        XCTAssertEqual([runs.value as? String, others.value as? String, night.value as? String], ["1", "1", "1"])
        try signOut()

        open(as: me)
        XCTAssertFalse(ask.exists)
        openSettings()
        scrollTo(night)
        XCTAssertEqual([runs.value as? String, others.value as? String, night.value as? String], ["1", "1", "1"])
        shot("3 the same person")
        try signOut()

        open(as: "someone-else")
        XCTAssert(ask.waitForExistence(timeout: 10))
        openSettings()
        scrollTo(night)
        XCTAssertEqual([runs.value as? String, others.value as? String, night.value as? String], ["0", "0", "0"])
        shot("4 someone else")
        app.navigationBars["Settings"].buttons["Done"].tap()
        // What was kept went with that: the first person is asked again
        open(as: me)
        XCTAssert(ask.waitForExistence(timeout: 10))
        scrollTo(app.buttons["Not now"])
        app.buttons["Not now"].tap()
        XCTAssert(ask.waitForNonExistence(timeout: 5))
    }

    /// Sign out works while something waits for a server that says nothing.
    @MainActor
    func testSignOutWhileWaiting() async throws {
        let silent = try NWListener(using: .tcp)
        silent.newConnectionHandler = { $0.start(queue: .global()) } // takes the call, and never answers
        silent.start(queue: .global())
        defer { silent.cancel() }
        for _ in 0..<50 where silent.port == nil || silent.port == .any { try await Task.sleep(for: .seconds(0.1)) }
        let port = try XCTUnwrap(silent.port)
        try launch()
        sleep(3) // the copy is written a moment after the log came in
        app.terminate()
        app.launchEnvironment["KLIFT_LOCAL_SERVER"] = "http://localhost:\(port)"
        app.launch()
        let start = button(startingWith: "Start Pull day")
        XCTAssert(start.waitForExistence(timeout: 10))
        scrollTo(start)
        start.tap() // it waits for the fresh log
        sleep(1)
        XCTAssertFalse(start.isEnabled)
        openSettings()
        XCTAssert(app.buttons["Export and import"].waitForExistence(timeout: 5) || app.swipeUpUntil(app.buttons["Export and import"]))
        scrollTo(app.buttons["Sign out"])
        app.buttons["Sign out"].tap()
        sleep(1)
        try XCTUnwrap(app.buttons.matching(identifier: "Sign out").allElementsBoundByIndex.first { $0.isHittable }).tap() // the question lies over the list
        XCTAssert(app.buttons["Sign in"].waitForExistence(timeout: 8))
        XCTAssert(app.buttons["Sign in"].isEnabled)
        sleep(3) // nothing comes back
        XCTAssert(app.buttons["Sign in"].exists)
        XCTAssertFalse(app.tabBars.firstMatch.exists)
        shot("1 signed out")
    }

    /// Settings, "Delete account" (klift ADR 0062). A local server has no sign-in to delete, so this only sees that nothing is deleted then.
    /// The sign-in itself is tried by hand, with a throwaway user.
    @MainActor
    func testDeleteAccountNeedsASignIn() async throws {
        try launch()
        openSettings()
        scrollTo(app.buttons["Delete account"])
        shot("1 settings")
        app.buttons["Delete account"].tap()
        let word = app.textFields["Type DELETE to confirm"], delete = app.buttons["Sign in and delete"]
        XCTAssert(app.navigationBars["Delete account"].waitForExistence(timeout: 5))
        XCTAssertFalse(delete.isEnabled)
        scrollTo(word)
        word.tap()
        word.typeText("DELETE")
        scrollTo(delete)
        delete.tap()
        let problem = any(containing: "can't read")
        XCTAssert(problem.waitForExistence(timeout: 15))
        XCTAssert(problem.isHittable) // next to the button
        shot("2 not deleted")
        let log = try await send("GET", "bootstrap")
        XCTAssertFalse((log["entries"] as? [Any] ?? []).isEmpty)
    }

    /// Everything in one file, then everything gone, on the server and on the phone (klift ADR 0041).
    @MainActor
    func testDeleteEverything() async throws {
        func open() {
            openSettings()
            scrollTo(app.buttons["Delete all data"])
            app.buttons["Delete all data"].tap()
        }
        func delete() {
            let word = app.textFields["Type DELETE to confirm"], delete = app.buttons["Delete everything"]
            scrollTo(word)
            word.tap()
            word.typeText("DELET")
            XCTAssertFalse(delete.isEnabled)
            word.typeText("E")
            XCTAssert(delete.isEnabled)
            scrollTo(delete)
            delete.tap()
        }
        try launch()
        sleep(3) // the copy is written a moment after the log came in
        openSettings()
        scrollTo(app.buttons["Export and import"])
        shot("1 settings")
        app.buttons["Export and import"].tap()
        XCTAssert(app.buttons["Export everything"].waitForExistence(timeout: 5))
        app.buttons["Export everything"].tap()
        let name = app.textFields["DOCPicker.filenameTextField"] // the system asks where to save it
        XCTAssert(name.waitForExistence(timeout: 15))
        XCTAssert((name.value as? String ?? "").hasPrefix("klift-20"))
        shot("2 export")
        app.buttons.matching(NSPredicate(format: "identifier == 'DOCPicker.actionButton' OR label == 'Save'")).firstMatch.tap() // iOS 26 gives it no identifier
        XCTAssert(name.waitForNonExistence(timeout: 10))

        // Without a server nothing is deleted, and you stay signed in
        let server = app.launchEnvironment["KLIFT_LOCAL_SERVER"]
        app.terminate()
        app.launchEnvironment["KLIFT_LOCAL_SERVER"] = "http://localhost:9"
        app.launch()
        XCTAssert(app.tabBars.buttons["Today"].waitForExistence(timeout: 10))
        open()
        XCTAssert(app.navigationBars["Delete all data"].waitForExistence(timeout: 5))
        sleep(1)
        shot("3 delete")
        delete()
        XCTAssert(any(containing: "Klift can't be reached").waitForExistence(timeout: 10))
        XCTAssert(any(containing: "Klift can't be reached").isHittable) // next to the button
        shot("4 not deleted")

        app.terminate()
        app.launchEnvironment["KLIFT_LOCAL_SERVER"] = server
        app.launch()
        XCTAssert(app.tabBars.buttons["Today"].waitForExistence(timeout: 20))
        let before = try await send("GET", "bootstrap")
        XCTAssertFalse((before["entries"] as? [Any] ?? []).isEmpty)
        open()
        delete()
        XCTAssert(app.buttons["Sign in"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.navigationBars["Delete all data"].exists)
        shot("5 signed out")
        let after = try await send("GET", "bootstrap")
        for list in ["entries", "results", "sessions", "routines"] { XCTAssertEqual((after[list] as? [Any])?.count, 0, list) }

        // Nothing of it is on the phone: without a server there is no copy to show
        app.terminate()
        app.launchEnvironment["KLIFT_LOCAL_SERVER"] = "http://localhost:9"
        app.launch()
        XCTAssert(app.staticTexts["Couldn't load your log"].waitForExistence(timeout: 15))
    }

    /// A CSV with text for an AI and for a database is refused, and an ordinary one goes in (klift ADR 0060). The files have to be in "On My iPhone" first: README.md.
    @MainActor
    func testImportAFileWithInstructions() async throws {
        func choose(_ name: String, with button: String) throws {
            scrollTo(app.buttons[button])
            app.buttons[button].tap()
            let file = any(containing: name)
            if !file.waitForExistence(timeout: 8), app.buttons["Browse"].exists { app.buttons["Browse"].tap() }
            guard file.waitForExistence(timeout: 5) else { throw XCTSkip("\(name).csv is not on this simulator") }
            file.tap()
        }
        try launch()
        let before = try await send("GET", "bootstrap")
        openSettings()
        scrollTo(app.buttons["Export and import"])
        app.buttons["Export and import"].tap()
        XCTAssert(app.buttons["Export lifts"].waitForExistence(timeout: 5))
        try choose("klift-instructions", with: "Choose a CSV file")
        XCTAssert(any(containing: "Klift won't import this file").waitForExistence(timeout: 20))
        scrollTo(any(containing: "If the file is your own"))
        shot("1 refused")
        for row in ["Row 2: Hidden text", "Row 3: ", "Row 4: "] { XCTAssert(any(containing: row).exists, row) }
        XCTAssertFalse(app.buttons["Import"].exists)

        try choose("klift-lifts", with: "Choose another file")
        XCTAssert(app.buttons["Import"].waitForExistence(timeout: 20))
        XCTAssertFalse(any(containing: "Klift won't import this file").exists)
        scrollTo(app.buttons["Import"])
        XCTAssert(app.staticTexts["1 hidden character taken out of the file"].exists)
        shot("2 an ordinary file")
        app.buttons["Import"].tap()
        XCTAssert(app.buttons["Undo this import"].waitForExistence(timeout: 20))
        let after = try await send("GET", "bootstrap"), entries = after["entries"] as? [[String: Any]] ?? []
        XCTAssertEqual(entries.count, (before["entries"] as? [Any] ?? []).count + 1)
        XCTAssert(entries.contains { $0["notes"] as? String == "felt good" })
    }

    /// The record of a lift, how it moved, and the work it got (klift ADR 0044).
    @MainActor
    func testProgress() async throws {
        // Older than ten weeks: 90 kg for 5 reps. The seed has 100 kg for 5 now
        let log = try await send("GET", "bootstrap"), exercises = try XCTUnwrap(log["exercises"] as? [[String: Any]])
        let squat = try XCTUnwrap(exercises.first { $0["name"] as? String == "Back squat" }?["id"])
        func add(_ daysAgo: Int, _ sets: [[String: Any]]) async throws {
            let day = (Calendar.current.date(byAdding: .day, value: -daysAgo, to: .now) ?? .now).formatted(.iso8601.year().month().day())
            let session = try await send("POST", "sessions", ["performed_on": day, "title": "Squats"])
            try await send("POST", "entries", ["session_id": try XCTUnwrap(session["id"]), "exercise_id": squat, "sets": sets])
        }
        try await add(75, [["weight_kg": 90, "reps": 5]])
        try await add(50, Array(repeating: ["weight_kg": 80, "reps": 5], count: 5)) // 2,000 kg, in the older five weeks
        try await send("PUT", "profile", ["level": "journal"])
        for (days, km) in [(1, 6), (8, 9), (15, 12)] {
            let day = (Calendar.current.date(byAdding: .day, value: -days, to: .now) ?? .now).formatted(.iso8601.year().month().day())
            try await send("POST", "runs", ["performed_on": day, "distance_m": km * 1000, "duration_s": km * 330, "kind": "easy"])
        }
        try launch()
        openTab("Progress")
        let row = button(startingWith: "Back squat")
        XCTAssert(row.waitForExistence(timeout: 5))
        XCTAssert(row.label.contains("+10 kg in 10 weeks"), row.label)
        shot("1 progress")
        scrollTo(app.staticTexts["Running, km a week"])
        app.swipeUp()
        shot("2 progress below")
        scrollUpTo(row)
        row.tap()
        XCTAssert(any(containing: "Record, ").waitForExistence(timeout: 5))
        XCTAssert(app.staticTexts["100, kg × 5"].exists || any(containing: "kg × 5").exists)
        shot("3 lift")
        // Lately 90 × 5, twice 95 × 5 and three times 100 × 5, without the warm-ups
        let more = any(containing: "% more than before")
        scrollTo(more)
        XCTAssert(more.label.contains("Last 5 weeks 2,900 kg, the 5 before 2,000 kg"), more.label)
        shot("4 lift below")
        scrollTo(app.buttons["Percentages"])
        app.buttons["Percentages"].tap()
        XCTAssert(app.textFields["Weight"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()
        scrollTo(app.buttons["Best weight by reps"])
        app.buttons["Best weight by reps"].tap()
        XCTAssert(app.staticTexts["5 reps"].waitForExistence(timeout: 5) || any(containing: "5 reps").exists)
        shot("5 best by reps")
    }

    /// A lift in what worked a muscle opens its exercise. A WOD has no page (#130)
    @MainActor
    func testExerciseFromAMuscle() async throws {
        let log = try await send("GET", "bootstrap"), exercises = try XCTUnwrap(log["exercises"] as? [[String: Any]])
        let clamshell = try XCTUnwrap(exercises.first { $0["name"] as? String == "Clamshell" }?["id"])
        let today = Date.now.formatted(.iso8601.year().month().day()), start = Date.now.addingTimeInterval(-3600)
        let session = try await send("POST", "sessions", ["performed_on": today, "title": "Hips", "started_at": start.formatted(.iso8601), "ended_at": Date.now.formatted(.iso8601)])
        try await send("POST", "entries", ["session_id": try XCTUnwrap(session["id"]), "exercise_id": clamshell, "sets": Array(repeating: ["weight_kg": 0, "reps": 15], count: 3)])
        try launch()
        openTab("Progress")
        scrollTo(button(containing: "in the last 7 days"))
        button(containing: "in the last 7 days").tap()
        XCTAssert(app.buttons["Quads"].firstMatch.waitForExistence(timeout: 5))
        app.buttons["Quads"].firstMatch.tap()
        XCTAssert(any(containing: "Fran").waitForExistence(timeout: 5))
        XCTAssertFalse(button(startingWith: "Fran").exists) // a WOD has no page
        shot("1 a WOD is no button")
        let glutes = button(startingWith: "Glutes, ") // the row of the list: the body map has a "Glutes" too
        scrollTo(glutes)
        glutes.tap()
        let row = app.buttons["Clamshell, Primary, 3"]
        scrollTo(row)
        shot("2 glutes open")
        row.tap()
        XCTAssert(app.navigationBars["Clamshell"].waitForExistence(timeout: 5))
        XCTAssert(app.staticTexts["Last time"].waitForExistence(timeout: 5))
        sleep(3) // the drawing comes from the web app
        shot("3 exercise")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssert(row.waitForExistence(timeout: 5)) // Glutes is still open
        let more = button(startingWith: "Weeks and exercises for glutes")
        scrollTo(more)
        more.tap()
        XCTAssert(app.staticTexts["Sets a week"].waitForExistence(timeout: 5))
        let worked = app.buttons["Clamshell, 3"] // "Exercises for it" shows a best, not the sets
        scrollTo(worked)
        shot("4 muscle")
        worked.tap()
        XCTAssert(app.navigationBars["Clamshell"].waitForExistence(timeout: 5))
        XCTAssert(app.staticTexts["Last time"].waitForExistence(timeout: 5))
        shot("5 from the muscle")
    }

    /// Exercises, routines and WODs, to find, to make and to start.
    @MainActor
    func testLibrary() throws {
        try launch()
        openTab("Library")
        XCTAssert(app.staticTexts["Recent"].waitForExistence(timeout: 5))
        shot("1 exercises")
        app.navigationBars.buttons["New"].tap()
        app.buttons["New exercise"].tap()
        let name = app.textFields["Name"]
        XCTAssert(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Sled push")
        app.buttons["Create"].tap()
        XCTAssert(app.navigationBars["New exercise"].waitForNonExistence(timeout: 10))
        find("sled")
        XCTAssert(button(startingWith: "Sled push").waitForExistence(timeout: 5))
        app.buttons["WODs"].tap()
        XCTAssert(button(startingWith: "Angie").waitForExistence(timeout: 5)) // the search is gone with the shelf
        shot("2 wods")
        scrollTo(button(startingWith: "Fran"))
        XCTAssert(button(startingWith: "Fran").label.contains("4:32"))
        button(startingWith: "Fran").tap()
        XCTAssert(app.textFields["Minutes"].waitForExistence(timeout: 5))
        shot("3 log a wod")
    }

    /// The muscles of a typed WOD come from its text, and what is changed by hand wins (klift ADR 0059).
    @MainActor
    func testReadAWod() async throws {
        try launch()
        openTab("Library")
        app.navigationBars.buttons["New"].tap()
        app.buttons["Log a class WOD"].tap()
        let title = app.textFields["Title"]
        XCTAssert(title.waitForExistence(timeout: 5))
        title.tap()
        title.typeText("Reader test")
        // by its placeholder: a field that grows isn't always a text field to XCTest
        let workout = app.descendants(matching: .any).matching(NSPredicate(format: "placeholderValue == 'Workout as written'")).firstMatch
        workout.tap()
        workout.typeText("3 rounds: 10 thrusters, 15 pull-ups") // one line: Return is awkward in this field
        let row = button(startingWith: "Muscles, ")
        scrollTo(row)
        let footer = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Apple's model on this iPhone")).firstMatch
        guard app.swipeUpUntil(footer) else { throw XCTSkip("no Apple Intelligence on this simulator") }
        let read = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Read:'")).firstMatch
        XCTAssert(read.waitForExistence(timeout: 30))
        XCTAssert(read.label.contains("Thruster"), read.label)
        shot("1 read")

        scrollTo(row)
        row.tap()
        let quads = button(startingWith: "Quads")
        scrollTo(quads)
        XCTAssert(quads.label.contains("Primary"), quads.label)
        let chest = button(startingWith: "Chest") // not the quads: the server is asked about those
        scrollTo(chest)
        let before = chest.label
        chest.tap()
        XCTAssertNotEqual(chest.label, before)
        app.navigationBars["Muscles"].buttons.firstMatch.tap()
        let fill = app.buttons["Fill in from the workout"]
        scrollTo(fill) // only there once chosen by hand
        fill.tap()
        XCTAssert(read.waitForExistence(timeout: 30))

        let minutes = app.textFields["Minutes"]
        scrollTo(minutes)
        minutes.tap()
        minutes.typeText("7")
        app.buttons["Save"].tap()
        XCTAssert(app.navigationBars["Log a WOD"].waitForNonExistence(timeout: 20))
        let log = try await send("GET", "bootstrap")
        let results = try XCTUnwrap(log["results"] as? [[String: Any]])
        let saved = results.filter { $0["title"] as? String == "Reader test" }
        XCTAssert(saved.contains { ($0["primary_muscles"] as? [String])?.contains("quads") == true }, "\(saved)")
    }

    /// What you change goes on the screen at once, without anything else that redraws it (klift-ios #44).
    @MainActor
    func testSkipInTheCalendar() async throws {
        try await send("PUT", "profile", ["level": "journal"])
        try await send("POST", "planned", ["planned_on": Date.now.formatted(.iso8601.year().month().day()), "kind": "run", "run_kind": "long", "distance_m": 15_000])
        try launch()
        openTab("Calendar")
        let options = button(startingWith: "Options for Long run")
        scrollTo(options)
        options.tap()
        app.buttons["Skip"].tap()
        XCTAssert(options.waitForNonExistence(timeout: 5))
        XCTAssert(app.staticTexts["Nothing planned"].waitForExistence(timeout: 5))
        shot("1 skipped")
    }

    /// A day in the week on Today opens in the Calendar, whatever that was showing (klift-ios #43).
    @MainActor
    func testTapADay() async throws {
        let today = Date.now, monday = Calendar(identifier: .iso8601).dateInterval(of: .weekOfYear, for: today)?.start ?? today
        let other = Calendar.current.date(byAdding: .day, value: Calendar.current.isDate(today, inSameDayAs: monday) ? 1 : 0, to: monday) ?? today // a day of this week that is not today
        func name(_ date: Date) -> String { date.formatted(.dateTime.weekday(.wide).day().month(.wide)) }
        try await send("PUT", "profile", ["level": "journal"])
        try await send("POST", "planned", ["planned_on": today.formatted(.iso8601.year().month().day()), "kind": "run", "run_kind": "long", "distance_m": 15_000])
        try launch()
        button(startingWith: "\(name(today)), today, planned: Long run").tap()
        XCTAssert(app.navigationBars["Calendar"].waitForExistence(timeout: 5))
        XCTAssert(button(startingWith: "\(name(today)), today").isSelected)
        let plan = button(startingWith: "Options for Long run")
        XCTAssert(plan.waitForExistence(timeout: 5) && plan.isHittable)
        shot("1 day from today")

        // Another month, and a screen deeper: the next tap still ends on the day
        app.swipeDown() // with large text the month has moved up for the day, under the bar at the top
        app.buttons["Earlier month"].tap()
        openTheWeek()
        XCTAssert(app.navigationBars["Your week"].waitForExistence(timeout: 5))
        openTab("Today")
        button(startingWith: name(other)).tap()
        XCTAssert(app.navigationBars["Calendar"].waitForExistence(timeout: 5))
        XCTAssert(button(startingWith: name(other)).isSelected)
        XCTAssertFalse(button(startingWith: "\(name(today)), today").isSelected)
        XCTAssert(plan.waitForNonExistence(timeout: 5)) // only that day
        shot("2 another day")

        openTab("Today")
        button(containing: "trained this week").tap()
        XCTAssert(app.staticTexts["Day by day"].waitForExistence(timeout: 5))
        shot("3 week")
        scrollTo(any(containing: "Days trained, this week"))
        scrollUpTo(app.buttons["Earlier week"])
        app.buttons["Earlier week"].tap()
        XCTAssert(app.staticTexts["What you did"].waitForExistence(timeout: 5))
        scrollTo(any(containing: "Working sets, last week"))
        shot("4 last week")
        app.swipeUp()
        shot("5 last week below")
    }

    /// Nothing new for three hours: Klift asks, and never saves the time in between (klift ADR 0042).
    @MainActor
    func testForgottenSession() async throws {
        let (id, saved) = try await startOnServer("Evening")
        let finish = button(startingWith: "Finish at "), ask = app.staticTexts["Still training?"]
        app.launchEnvironment["KLIFT_HOURS_LATER"] = "5"
        try launch(showing: finish)
        XCTAssert(ask.exists)
        XCTAssertFalse(app.buttons["Finish session"].exists)
        shot("1 forgotten session")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssert(finish.waitForExistence(timeout: 5) && finish.isHittable)
        shot("2 forgotten card")
        openTab("Progress")
        XCTAssert(app.buttons["Back to Evening"].waitForExistence(timeout: 5))
        shot("3 forgotten bar")
        openTab("Today")

        app.buttons["Carry on"].tap()
        XCTAssert(app.buttons["Continue Evening"].waitForExistence(timeout: 5))
        app.terminate()
        app.launchEnvironment["KLIFT_HOURS_LATER"] = "7"
        try launch(showing: app.buttons["Finish session"]) // two hours after going on: no question
        XCTAssertFalse(ask.exists)
        app.terminate()
        app.launchEnvironment["KLIFT_HOURS_LATER"] = "20"
        try launch(showing: finish)
        finish.tap()
        XCTAssert(app.staticTexts["Evening done"].waitForExistence(timeout: 2))
        shot("4 forgotten summary")
        let end = try await savedEnd(of: id)
        XCTAssertEqual(try XCTUnwrap(end).timeIntervalSince(saved), 0, accuracy: 1) // the last lift, not 20 hours later
    }

    /// One place for what you did and what you plan (klift ADR 0037).
    @MainActor
    func testCalendar() async throws {
        func day(_ ago: Int) -> Date { Calendar.current.date(byAdding: .day, value: -ago, to: .now) ?? .now }
        func name(_ date: Date) -> String { date.formatted(.dateTime.weekday(.wide).day().month(.wide)) }
        try await send("PUT", "profile", ["level": "journal"])
        try await send("POST", "planned", ["planned_on": day(-1).formatted(.iso8601.year().month().day()), "kind": "run", "run_kind": "long", "distance_m": 15_000])
        try launch()
        openTab("Calendar")
        XCTAssert(app.staticTexts[Date.now.formatted(.dateTime.month(.wide))].waitForExistence(timeout: 5))
        XCTAssert(button(startingWith: "\(name(day(0))), today").exists)
        XCTAssert(app.staticTexts["Coming up"].exists)
        shot("1 calendar")
        app.swipeUp(velocity: .slow)
        shot("6 weeks")
        scrollUpTo(app.buttons["Earlier month"])

        // A day you trained: what it was, and from there the session
        let trained = button(startingWith: name(day(3)))
        if !trained.exists { app.buttons["Earlier month"].tap() }
        XCTAssert(trained.waitForExistence(timeout: 5))
        XCTAssert(trained.label.contains("done: Snatch + squat"))
        trained.tap()
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Snatch + squat' AND label CONTAINS 'Snatch 70 kg'")).firstMatch
        XCTAssert(row.waitForExistence(timeout: 5))
        XCTAssert(row.isHittable) // right under the month, without scrolling
        XCTAssertFalse(app.staticTexts["Coming up"].exists) // only that day
        shot("2 one day")
        scrollTo(row)
        row.tap()
        XCTAssert(app.staticTexts["Lifts"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssert(trained.waitForExistence(timeout: 5))
        trained.tap() // again: the whole month

        // Older months, and a week of one of them
        for _ in 0..<2 where !button(containing: "done: Test day").exists {
            scrollUpTo(app.buttons["Earlier month"])
            app.buttons["Earlier month"].tap()
            sleep(1)
        }
        XCTAssert(button(containing: "done: Test day").exists)
        shot("3 earlier month")
        scrollTo(button(startingWith: "Test day"))
        openTheWeek()
        XCTAssert(app.navigationBars["Your week"].waitForExistence(timeout: 5))
        XCTAssert(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'weeks ago'")).firstMatch.exists)
        shot("4 week")
        app.navigationBars.buttons.firstMatch.tap()

        // A search looks through everything, with the sets
        scrollUpTo(app.searchFields.firstMatch)
        find("deadlift")
        XCTAssert(button(containing: "Pull day").waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Earlier month"].exists)
        shot("5 search")
    }

    /// Picks what someone does on a day. The menu stays open for more than one.
    @MainActor
    private func choose(_ activities: [String], on day: String) {
        scrollTo(app.buttons[day])
        app.buttons[day].tap()
        for activity in activities {
            XCTAssert(app.buttons[activity].waitForExistence(timeout: 5))
            app.buttons[activity].tap()
        }
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.07)).tap() // next to the menu: it closes
        XCTAssert(app.buttons[activities[0]].waitForNonExistence(timeout: 5))
    }

    /// A WOD day has two ways in: the WOD on its own, or a session for a class that starts with strength (#121).
    @MainActor
    func testWodDay() async throws {
        try await send("PUT", "profile", ["level": "journal"])
        try await send("POST", "planned", ["planned_on": day(0), "kind": "crossfit"])
        try launch(showing: app.buttons["Log session"])
        // Both on one row, and in view without scrolling
        let wod = app.buttons["Log WOD"], session = app.buttons["Log session"]
        XCTAssert(wod.waitForExistence(timeout: 5))
        XCTAssert(wod.isHittable)
        XCTAssert(session.isHittable)
        XCTAssertEqual(wod.frame.midY, session.frame.midY, accuracy: 2)
        XCTAssertLessThanOrEqual(wod.frame.maxY, app.tabBars.firstMatch.frame.minY)
        XCTAssertLessThanOrEqual(session.frame.maxY, app.tabBars.firstMatch.frame.minY)
        shot("1 wod planned")

        // The WOD on its own, as before
        wod.tap()
        let form = app.navigationBars["Log a WOD"]
        XCTAssert(form.waitForExistence(timeout: 5))
        form.buttons["Cancel"].tap()
        XCTAssert(form.waitForNonExistence(timeout: 5))

        // A session, named after the plan
        session.tap()
        XCTAssert(app.buttons["Add lift"].waitForExistence(timeout: 10))
        XCTAssert(app.buttons["Add WOD"].exists)
        XCTAssert(app.navigationBars["WOD"].exists)
        shot("2 session")

        // Strength first
        app.buttons["Add lift"].tap()
        find("back squat")
        button(startingWith: "Back squat").tap()
        for set in 1...2 {
            XCTAssert(tick("Back squat", set).waitForExistence(timeout: 5))
            scrollTo(tick("Back squat", set))
            tick("Back squat", set).tap()
            skipRest()
        }
        shot("3 strength done")

        // Then the WOD, in the same session
        scrollTo(app.buttons["Add WOD"])
        app.buttons["Add WOD"].tap()
        XCTAssert(app.textFields["Title"].waitForExistence(timeout: 5))
        app.textFields["Title"].tap()
        app.textFields["Title"].typeText("Class")
        app.textFields["Minutes"].tap()
        app.textFields["Minutes"].typeText("12")
        form.buttons["Save"].tap()
        XCTAssert(form.waitForNonExistence(timeout: 20))
        XCTAssert(app.swipeUpUntil(button(containing: "12:00")))

        // The plan is done, so neither is offered again
        app.buttons["Finish"].tap()
        XCTAssert(app.buttons["Finish anyway"].waitForExistence(timeout: 5))
        app.buttons["Finish anyway"].tap()
        closeSummary()
        XCTAssert(app.staticTexts["WOD done"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Log WOD"].exists)
        XCTAssertFalse(app.buttons["Log session"].exists)
        shot("4 done")
        sleep(3) // the lift is sent behind the screens

        let log = try await send("GET", "bootstrap")
        let sessions = (log["sessions"] as? [[String: Any]] ?? []).filter { $0["title"] as? String == "WOD" && $0["performed_on"] as? String == day(0) }
        XCTAssertEqual(sessions.count, 1)
        let id = try XCTUnwrap(sessions.first?["id"] as? String)
        let lifts = (log["entries"] as? [[String: Any]] ?? []).filter { $0["session_id"] as? String == id }
        let results = (log["results"] as? [[String: Any]] ?? []).filter { $0["session_id"] as? String == id }
        XCTAssertEqual(lifts.count, 1)
        XCTAssertEqual(results.count, 1)
        XCTAssertEqual(results.first?["title"] as? String, "Class")
    }

    /// Pilates, yoga and others: in the week, in the schedule and in the log (klift ADR 0046).
    @MainActor
    func testActivities() async throws {
        let today = Date.now.formatted(.iso8601.year().month().day())
        try await send("PUT", "profile", ["level": "journal", "other_days": []])
        try await send("POST", "planned", ["planned_on": today, "kind": "other", "title": "Yoga"])
        try launch()
        // Planned for today: logging it is one tap, and the plan is done with it
        XCTAssert(app.buttons["Log Yoga"].waitForExistence(timeout: 5))
        shot("1 planned yoga")
        app.buttons["Log Yoga"].tap()
        XCTAssert(app.navigationBars["Log an activity"].waitForExistence(timeout: 5))
        app.textFields["Time, Minutes"].tap()
        app.textFields["Time, Minutes"].typeText("50")
        shot("2 log yoga")
        app.navigationBars["Log an activity"].buttons["Save"].tap()
        XCTAssert(app.staticTexts["Yoga done"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["Log Yoga"].exists)
        shot("3 today")

        // In the Calendar, with something that has its own name
        openTab("Calendar")
        app.navigationBars.buttons["Add"].tap()
        app.buttons["Log an activity"].tap()
        XCTAssert(app.buttons.containing(NSPredicate(format: "label BEGINSWITH 'Activity'")).firstMatch.waitForExistence(timeout: 5))
        app.buttons.containing(NSPredicate(format: "label BEGINSWITH 'Activity'")).firstMatch.tap()
        app.buttons["Something else"].tap()
        app.navigationBars["Log an activity"].buttons["Save"].tap()
        XCTAssert(app.staticTexts["Give it a name"].waitForExistence(timeout: 5))
        app.textFields["Name, such as Climbing"].tap()
        app.textFields["Name, such as Climbing"].typeText("Climbing")
        app.navigationBars["Log an activity"].buttons["Save"].tap()
        XCTAssert(app.navigationBars["Log an activity"].waitForNonExistence(timeout: 10))
        button(containing: "today, done: ").tap()
        let climbing = button(startingWith: "Climbing")
        XCTAssert(climbing.waitForExistence(timeout: 5) && button(startingWith: "Yoga").exists)
        shot("4 calendar")
        scrollTo(climbing)
        climbing.tap()
        scrollTo(app.buttons["Delete activity"].firstMatch)
        app.buttons["Delete activity"].firstMatch.tap()
        sleep(1) // it asks first, with a button of the same name on top
        try XCTUnwrap(app.buttons.matching(NSPredicate(format: "label == 'Delete activity'")).allElementsBoundByIndex.last { $0.isHittable }).tap()
        XCTAssert(climbing.waitForNonExistence(timeout: 10))

        // Which day, for the run plan: more than one a day, and a question Klift can't answer itself
        openTab("Today")
        openSettings()
        scrollTo(button(startingWith: "Training"))
        button(startingWith: "Training").tap()
        button(startingWith: "Klift plans your runs").tap()
        choose(["Lifting", "Yoga"], on: "Tuesday")
        choose(["Functional fitness"], on: "Saturday")
        choose(["Cycling"], on: "Sunday")
        XCTAssertEqual(app.buttons["Tuesday"].value as? String, "Lifting and Yoga")
        let legs = app.switches["Tired legs after cycling?"]
        scrollTo(legs)
        legs.switches.firstMatch.tap()
        shot("5 which day")
        app.navigationBars["Training"].buttons["Save"].tap()
        XCTAssert(app.navigationBars["Training"].waitForNonExistence(timeout: 10))
        let profile = try await send("GET", "profile"), days = try XCTUnwrap(profile["other_days"] as? [[String: Any]])
        XCTAssertEqual(days.map { "\($0["day"] ?? "") \($0["kind"] ?? "") \($0["tired_legs"] ?? "")" }, ["2 yoga 0", "6 hyrox 1", "7 cycling 1"])
        XCTAssertEqual(profile["gym_days"] as? [Int], [2])
    }

    /// From the first questions to an accepted plan and a logged run (klift ADR 0033).
    @MainActor
    func testRunsAndPlan() throws {
        try launch()
        let isNew = app.buttons["Set up"].waitForExistence(timeout: 3)
        if isNew {
            XCTAssert(app.buttons["Not now"].exists)
            shot("A help card")
            app.buttons["Set up"].tap()
        } else {
            openSettings()
            scrollTo(button(startingWith: "Training"))
            button(startingWith: "Training").tap()
        }
        XCTAssert(button(startingWith: "Weights only").waitForExistence(timeout: 5))
        XCTAssert(!app.steppers.firstMatch.exists) // only a run plan needs the other questions
        button(startingWith: "Klift plans your runs").tap()
        for day in ["Monday", "Wednesday", "Friday"] { choose(["WOD"], on: day) }
        fill("Km a week now", "3")
        fill("Longest run now, km", "3")
        shot("B questions")
        pickGoal("10 km")
        scrollTo(app.switches["There is a race date"])
        app.switches["There is a race date"].switches.firstMatch.tap()
        XCTAssert(app.datePickers.firstMatch.waitForExistence(timeout: 5))
        shot("C goal")
        app.navigationBars["Training"].buttons["Save"].tap()
        if !isNew {
            app.buttons["Done"].firstMatch.tap()
            scrollTo(button(startingWith: "See the runs"))
            button(startingWith: "See the runs").tap()
        }
        // The race is far beyond the training: the app says so, and it can still be accepted
        XCTAssert(app.staticTexts["This race is far for this plan"].waitForExistence(timeout: 15))
        XCTAssert(button(startingWith: "Accept ").exists)
        shot("D race too far")
        app.buttons["Change goal or date"].tap()
        XCTAssert(app.buttons["Monday"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["Monday"].value as? String, "WOD")
        fill("Km a week now", "24", isFilled: true)
        fill("Longest run now, km", "120", isFilled: true)
        app.navigationBars["Training"].buttons["Save"].tap()
        XCTAssert(app.alerts["Not saved"].waitForExistence(timeout: 5))
        app.alerts.buttons["OK"].tap()
        fill("Longest run now, km", "12", isFilled: true)
        pickGoal("Half marathon")
        app.navigationBars["Training"].buttons["Save"].tap()
        XCTAssert(app.staticTexts["This race is far for this plan"].waitForNonExistence(timeout: 15))
        XCTAssert(button(startingWith: "Long run").waitForExistence(timeout: 15))
        shot("E plan")
        // Change one run: Klift's name for it no longer fits
        app.swipeUp(velocity: .slow) // the first one can be behind the bar with Accept
        try XCTUnwrap(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Long run'")).allElementsBoundByIndex.first { $0.isHittable && $0.frame.maxY < button(startingWith: "Accept ").frame.minY }).tap()
        XCTAssert(app.navigationBars["Change run"].waitForExistence(timeout: 5))
        fill("Distance in km", "9", isFilled: true)
        app.navigationBars["Change run"].buttons["Save"].tap()
        XCTAssert(button(startingWith: "Long run 9 km").waitForExistence(timeout: 5))
        button(startingWith: "Accept ").tap()
        // It is on the schedule, and it is not training
        XCTAssert(app.staticTexts["Still planned"].waitForExistence(timeout: 15) || app.buttons["Later week"].exists)
        app.buttons["Later week"].tap()
        XCTAssert(app.staticTexts["Next week"].waitForExistence(timeout: 5))
        XCTAssert(any(containing: "Planned").exists && any(containing: "km still to run").exists)
        shot("F next week")
        app.navigationBars.buttons.firstMatch.tap()
        sleep(1)
        shot("G train with schedule")
    }

    /// A goal that is too fast for the runs in the log: the app says so and suggests a time (klift ADR 0035).
    @MainActor
    func testPaces() async throws {
        guard let server = ProcessInfo.processInfo.environment["KLIFT_LOCAL_SERVER"].flatMap(URL.init(string:)) else { throw XCTSkip("no local server") }
        func send(_ method: String, _ path: String, _ body: [String: Any]) async throws {
            var request = URLRequest(url: server.appending(path: "api/v1/" + path))
            request.httpMethod = method
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            let (_, answer) = try await URLSession.shared.data(for: request)
            XCTAssertLessThan((answer as? HTTPURLResponse)?.statusCode ?? 500, 300)
        }
        func day(_ days: Int) -> String { Calendar.current.date(byAdding: .day, value: days, to: .now)!.formatted(.iso8601.year().month().day()) }
        for ago in [2, 5, 9, 12, 16, 23] { try await send("POST", "runs", ["performed_on": day(-ago), "distance_m": 10_000, "duration_s": 3_670]) } // easy, 6:07 /km
        try await send("PUT", "profile", ["level": "runs", "crossfit_days": [1, 3, 5], "runs_per_week": 3, "goal": "half", "goal_on": day(80), "goal_time_s": 5_400])
        try launch()
        scrollTo(button(startingWith: "See the runs"))
        button(startingWith: "See the runs").tap()
        XCTAssert(app.staticTexts["Your goal looks fast for now"].waitForExistence(timeout: 15))
        shot("S goal too fast")
        button(startingWith: "Use 1:5").tap()
        XCTAssert(app.staticTexts["Your goal looks fast for now"].waitForNonExistence(timeout: 15))
        XCTAssert(app.staticTexts["From your goal time."].waitForExistence(timeout: 10))
        XCTAssert(app.staticTexts.containing(NSPredicate(format: "label CONTAINS '/km'")).firstMatch.exists)
        shot("T paces")
        app.swipeUp(velocity: .slow)
        shot("U plan with paces")
        scrollTo(app.buttons["Change answers"])
        app.buttons["Change answers"].tap()
        XCTAssert(app.navigationBars["Training"].waitForExistence(timeout: 5))
        scrollTo(app.textFields.matching(NSPredicate(format: "label CONTAINS 'Goal minutes'")).firstMatch)
        shot("V goal time")
        // The same goal as a pace, and then another one
        scrollTo(app.buttons["Goal pace"])
        app.buttons["Goal pace"].tap()
        let time = app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH 'That is a time of 1:5'")).firstMatch
        XCTAssert(time.waitForExistence(timeout: 2) || app.swipeUpUntil(time)) // it can be just below the screen
        fill("Pace seconds", "20", isFilled: true)
        XCTAssert(app.staticTexts["That is a time of 1:52:31."].waitForExistence(timeout: 5))
        shot("X goal pace")
        app.navigationBars["Training"].buttons["Save"].tap()
        XCTAssert(app.navigationBars["Training"].waitForNonExistence(timeout: 10))
        let from = app.staticTexts["Starts from"] // above a long list of runs, and not a button: seeing it is enough
        for _ in 0..<8 where !(from.exists && from.frame.minY > 100) { app.swipeDown() }
        XCTAssert(from.exists)
        shot("Y how it is made")
        button(startingWith: "Accept ").tap()
        XCTAssert(app.buttons["Later week"].waitForExistence(timeout: 15))
        app.buttons["Later week"].tap()
        XCTAssert(app.staticTexts.containing(NSPredicate(format: "label CONTAINS '/km'")).firstMatch.waitForExistence(timeout: 5) || button(containing: "/km").exists)
        shot("W week with paces")
    }

    /// Sore after a heavy day: today's hard run becomes an easy one, and only after you accept it (klift ADR 0038).
    /// On iOS 26 a screen that belongs to a row is made again when a menu on it opens: the menu closes and what you typed is gone.
    @MainActor
    func testChangeAPlan() async throws {
        let tomorrow = Date.now.addingTimeInterval(86_400).formatted(.iso8601.year().month().day())
        try await send("PUT", "profile", ["level": "runs", "runs_per_week": 3])
        try await send("POST", "planned", ["planned_on": tomorrow, "kind": "run", "run_kind": "long", "title": "Long run 9 km", "distance_m": 9_000, "source": "self"])
        try launch()
        scrollTo(app.buttons["Options for Long run 9 km"])
        app.buttons["Options for Long run 9 km"].tap()
        app.buttons["Change"].firstMatch.tap()
        XCTAssert(app.navigationBars["Change plan"].waitForExistence(timeout: 5))
        fill("Distance in km", "8", isFilled: true)
        button(startingWith: "Kind").coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssert(app.buttons["Easy run"].waitForExistence(timeout: 5))
        app.buttons["Easy run"].firstMatch.tap()
        XCTAssert(button(startingWith: "Kind, Easy run").waitForExistence(timeout: 5))
        XCTAssertEqual(app.textFields.matching(NSPredicate(format: "label CONTAINS 'Distance in km'")).firstMatch.value as? String, "8")
        shot("P plan")
        app.navigationBars["Change plan"].buttons["Save"].tap()
        XCTAssert(app.navigationBars["Change plan"].waitForNonExistence(timeout: 10))
    }

    /// A routine that isn't saved yet, from the plan itself: Klift makes one, you change what it made, or you write one (#109).
    @MainActor
    func testPlanANewRoutine() async throws {
        try await send("PUT", "profile", ["level": "runs", "runs_per_week": 3])
        try await send("POST", "planned", ["planned_on": day(1), "kind": "run", "run_kind": "intervals", "title": "8 × 400 m", "notes": "Fast but even.", "distance_m": 8_000, "source": "klift"])
        try launch()
        let editor = app.navigationBars["Change plan"], maker = app.navigationBars["Suggest a routine"], routine = app.navigationBars["New routine"]
        func choose(_ muscle: String) throws { try XCTUnwrap(app.buttons.matching(identifier: muscle).allElementsBoundByIndex.first(where: \.isHittable)).tap() } // Today, behind it, has them too
        scrollTo(app.buttons["Options for 8 × 400 m"])
        app.buttons["Options for 8 × 400 m"].tap()
        app.buttons["Change"].firstMatch.tap()
        XCTAssert(editor.waitForExistence(timeout: 5))
        app.segmentedControls.buttons["Gym"].tap()
        let suggest = app.buttons["Suggest a routine"].firstMatch
        XCTAssert(suggest.waitForExistence(timeout: 5))
        XCTAssertFalse(app.textFields.matching(NSPredicate(format: "value == '8 × 400 m'")).firstMatch.exists) // Klift's text for the run is gone
        let notes = app.descendants(matching: .any).matching(NSPredicate(format: "placeholderValue == 'Notes'")).firstMatch
        XCTAssert(notes.waitForExistence(timeout: 5))
        notes.tap()
        notes.typeText("Bring the belt")
        shot("1 gym day")

        // Klift's routine, as it is
        suggest.tap()
        XCTAssert(maker.waitForExistence(timeout: 5))
        try choose("Glutes")
        let use = button(startingWith: "Use this routine")
        XCTAssert(use.waitForExistence(timeout: 5))
        XCTAssertFalse(button(startingWith: "Start now").exists)
        shot("2 maker")
        use.tap()
        XCTAssert(maker.waitForNonExistence(timeout: 10))
        XCTAssert(button(startingWith: "Routine, Glutes").waitForExistence(timeout: 5))
        XCTAssert(app.textFields.matching(NSPredicate(format: "value == 'Glutes'")).firstMatch.exists) // the name of the day
        XCTAssert(app.textFields.matching(NSPredicate(format: "value == 'Bring the belt'")).firstMatch.exists) // what you typed is still there
        shot("3 chosen")

        // Another one, changed first
        suggest.tap()
        XCTAssert(maker.waitForExistence(timeout: 5))
        try choose("Arms")
        XCTAssert(use.waitForExistence(timeout: 5))
        app.buttons["Edit"].tap()
        XCTAssert(routine.waitForExistence(timeout: 5))
        shot("4 changed first")
        routine.buttons["Save"].tap()
        XCTAssert(routine.waitForNonExistence(timeout: 10))
        XCTAssert(button(startingWith: "Routine, Arms").waitForExistence(timeout: 5))

        // Your own: Cancel changes nothing, Save chooses it
        app.buttons["New routine"].firstMatch.tap()
        XCTAssert(routine.waitForExistence(timeout: 5))
        routine.buttons["Cancel"].tap()
        XCTAssert(routine.waitForNonExistence(timeout: 5))
        XCTAssert(button(startingWith: "Routine, Arms").exists)
        app.buttons["New routine"].firstMatch.tap()
        let name = app.textFields["Name, such as Snatch day"]
        XCTAssert(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Squat day")
        app.buttons["Add lift"].tap()
        find("back squat")
        button(startingWith: "Back squat").tap()
        XCTAssert(routine.waitForExistence(timeout: 5))
        routine.buttons["Save"].tap()
        XCTAssert(routine.waitForNonExistence(timeout: 10))
        XCTAssert(button(startingWith: "Routine, Squat day").waitForExistence(timeout: 5))
        shot("5 your own")
        editor.buttons["Save"].tap()
        XCTAssert(editor.waitForNonExistence(timeout: 10))
        XCTAssert(any(containing: "Squat day").waitForExistence(timeout: 5))
        shot("6 planned")

        let log = try await send("GET", "bootstrap"), routines = log["routines"] as? [[String: Any]] ?? []
        for name in ["Glutes", "Arms", "Squat day"] { XCTAssertEqual(routines.filter { $0["name"] as? String == name }.count, 1, name) }
        let plan = try XCTUnwrap((log["planned"] as? [[String: Any]])?.first { $0["planned_on"] as? String == day(1) })
        XCTAssertEqual(plan["kind"] as? String, "gym")
        XCTAssertEqual(plan["title"] as? String, "Squat day")
        XCTAssertEqual(plan["notes"] as? String, "Bring the belt")
        XCTAssertEqual(plan["source"] as? String, "self") // or the next run plan would delete it
        XCTAssertEqual(plan["routine_id"] as? String, routines.first { $0["name"] as? String == "Squat day" }?["id"] as? String)
    }

    @MainActor
    func testCheckIn() async throws {
        let today = Date.now.formatted(.iso8601.year().month().day())
        try await send("PUT", "profile", ["level": "runs", "crossfit_days": [1, 2, 3, 4, 5, 6, 7], "runs_per_week": 3]) // no free day to move it to
        try await send("POST", "planned", ["planned_on": today, "kind": "run", "run_kind": "tempo", "title": "Tempo 4.5 km", "distance_m": 7_000, "source": "klift", "steps": [
            ["block": 1, "kind": "warmup", "distance_m": 2_500, "pace_fast_s": 350, "pace_slow_s": 380], ["block": 2, "kind": "work", "distance_m": 4_500, "pace_fast_s": 300, "pace_slow_s": 310],
        ]])
        try launch()
        scrollTo(app.buttons["How are you today?"])
        app.buttons["How are you today?"].tap()
        XCTAssert(app.navigationBars["How are you today?"].waitForExistence(timeout: 5))
        shot("1 check-in")
        XCTAssert(app.buttons["Keep it"].isHittable) // the answer is there without scrolling
        button(startingWith: "Sleep, gym and time").tap()
        XCTAssert(app.navigationBars["Sleep, gym and time"].waitForExistence(timeout: 5))
        shot("2 the rest")
        if app.buttons["Fill in the answers"].exists { // only with Apple Intelligence on the Mac
            let words = app.textViews.firstMatch.exists ? app.textViews.firstMatch : app.textFields.firstMatch
            words.tap()
            words.typeText("my legs are very sore from squats")
            app.buttons["Fill in the answers"].tap()
            XCTAssert(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'Is that right?' OR label CONTAINS 'Tap your answers'")).firstMatch.waitForExistence(timeout: 30))
        }
        app.navigationBars["Sleep, gym and time"].buttons.firstMatch.tap()
        XCTAssert(app.buttons["Very"].waitForExistence(timeout: 5))
        app.buttons["Very"].tap()
        if app.buttons["Pain"].isSelected { app.buttons["Pain"].tap() } // the model is careful: very sore can be pain to it
        let easier = app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH 'Easy run of 7 km instead'")).firstMatch
        XCTAssert(easier.waitForExistence(timeout: 5))
        shot("3 advice")
        // It says what it did, and can take it back
        app.buttons["Change it"].tap()
        XCTAssert(app.staticTexts["Today: easy run of 7 km"].waitForExistence(timeout: 10))
        shot("5 done")
        app.buttons["Undo"].tap()
        XCTAssert(app.buttons["Change it"].waitForExistence(timeout: 10))
        app.buttons["Change it"].tap()
        XCTAssert(app.staticTexts["Today: easy run of 7 km"].waitForExistence(timeout: 10))
        app.buttons["Done"].tap()
        XCTAssert(app.navigationBars["How are you today?"].waitForNonExistence(timeout: 10))
        // The first card has the changed run
        scrollUpTo(app.buttons["Log this run"])
        XCTAssert(any(containing: "Easy run").waitForExistence(timeout: 5))
        XCTAssert(any(containing: "7 km").exists)
        XCTAssertFalse(app.buttons["How are you today?"].exists) // answered (#111)
        shot("4 changed")
        // Also after the app was closed. "…" can still open it
        app.terminate()
        app.launch()
        XCTAssert(app.buttons["Log this run"].waitForExistence(timeout: 20))
        XCTAssertFalse(app.buttons["How are you today?"].exists)
        app.buttons["Start something else"].tap()
        XCTAssert(app.buttons["Check in again"].waitForExistence(timeout: 5))
        shot("6 check in again")
        app.buttons["Check in again"].tap()
        XCTAssert(app.navigationBars["How are you today?"].waitForExistence(timeout: 5))
    }

    /// Today's run goes to tomorrow: the screen stays to say so, and Today shows it under what is coming up (klift-ios #83).
    @MainActor
    func testMoveFromTheCheckIn() async throws {
        if Calendar.current.component(.weekday, from: .now) == 1 { throw XCTSkip("a run moves within its week") }
        try await send("PUT", "profile", ["level": "runs", "runs_per_week": 3])
        try await send("POST", "planned", ["planned_on": day(0), "kind": "run", "run_kind": "easy", "distance_m": 8_000])
        try launch()
        scrollTo(app.buttons["How are you today?"])
        app.buttons["How are you today?"].tap()
        XCTAssert(app.buttons["Pain"].waitForExistence(timeout: 5))
        app.buttons["Pain"].tap()
        XCTAssert(app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH 'Rest today'")).firstMatch.waitForExistence(timeout: 5))
        app.buttons["Something else"].tap()
        XCTAssert(app.buttons["Move it to tomorrow"].waitForExistence(timeout: 5))
        shot("1 something else")
        app.buttons["Move it to tomorrow"].tap()
        XCTAssert(app.staticTexts["Moved to tomorrow"].waitForExistence(timeout: 10))
        shot("2 moved")
        app.buttons["Done"].tap()
        XCTAssert(app.navigationBars["How are you today?"].waitForNonExistence(timeout: 10))
        scrollTo(app.buttons["Options for Easy run 8 km"])
        shot("3 today")
    }

    /// A shorter run today, and the hard run of tomorrow gets easy with it. Undo brings both back (klift-ios #153).
    @MainActor
    func testTheNextRunsFollowTheCheckIn() async throws {
        try await send("PUT", "profile", ["level": "runs", "crossfit_days": [1, 2, 3, 4, 5, 6, 7], "runs_per_week": 3]) // no free day to move it to
        try await send("POST", "planned", ["planned_on": day(0), "kind": "run", "run_kind": "easy", "distance_m": 8_000, "source": "klift"])
        try await send("POST", "planned", ["planned_on": day(1), "kind": "run", "run_kind": "tempo", "title": "Tempo 4.5 km", "distance_m": 7_000, "source": "klift", "steps": [
            ["block": 1, "kind": "warmup", "distance_m": 2_500, "pace_fast_s": 350, "pace_slow_s": 380], ["block": 2, "kind": "work", "distance_m": 4_500, "pace_fast_s": 300, "pace_slow_s": 310],
        ]])
        func tomorrow() async throws -> String? { (try await send("GET", "bootstrap")["planned"] as? [[String: Any]])?.first { $0["planned_on"] as? String == day(1) }?["run_kind"] as? String }
        try launch()
        scrollTo(app.buttons["How are you today?"])
        app.buttons["How are you today?"].tap()
        XCTAssert(app.buttons["Very"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.switches["Change the next runs too"].exists) // nothing changes yet
        app.buttons["Very"].tap()
        XCTAssert(app.buttons["Change it"].waitForExistence(timeout: 5))
        XCTAssert(app.buttons["Change it"].isHittable)
        scrollTo(app.switches["Change the next runs too"])
        scrollTo(any(containing: "Tomorrow: easy run of 7 km instead"))
        shot("1 what follows")
        scrollUpTo(app.buttons["Change it"])
        app.buttons["Change it"].tap()
        XCTAssert(app.buttons["Undo"].waitForExistence(timeout: 10))
        XCTAssert(any(containing: "Tomorrow: easy run of 7 km instead").exists)
        shot("2 done")
        var kind = try await tomorrow()
        XCTAssertEqual(kind, "easy")
        app.buttons["Undo"].tap()
        XCTAssert(app.buttons["Change it"].waitForExistence(timeout: 10))
        kind = try await tomorrow()
        XCTAssertEqual(kind, "tempo")
    }

    /// A run by hand: it counts as a trained day, can be found, changed and deleted.
    @MainActor
    func testLogARun() throws {
        try launch()
        if app.buttons["Set up"].waitForExistence(timeout: 3) { app.buttons["Set up"].tap() } else {
            openSettings()
            scrollTo(button(startingWith: "Training"))
            button(startingWith: "Training").tap()
        }
        XCTAssert(button(startingWith: "Weights and runs").waitForExistence(timeout: 5))
        button(startingWith: "Weights and runs").tap()
        app.navigationBars["Training"].buttons["Save"].tap()
        XCTAssert(app.navigationBars["Training"].waitForNonExistence(timeout: 10))
        if app.navigationBars["Settings"].exists {
            scrollTo(app.switches["Read runs from Apple Health"])
            shot("L settings")
            app.navigationBars["Settings"].buttons["Done"].tap()
        }
        XCTAssert(app.buttons["Set up"].waitForNonExistence(timeout: 5))
        XCTAssert(!button(startingWith: "See the runs").exists) // this level plans its own week
        scrollTo(app.buttons["Plan or log"])
        app.buttons["Plan or log"].tap()
        app.buttons["Log a run"].tap()
        app.navigationBars["Log a run"].buttons["Save"].tap()
        XCTAssert(app.staticTexts["Enter the distance in km"].waitForExistence(timeout: 5))
        fill("Distance in km", "8.2")
        fill("Minutes", "45")
        fill("Seconds", "6")
        shot("H run")
        app.navigationBars["Log a run"].buttons["Save"].tap()
        XCTAssert(app.navigationBars["Log a run"].waitForNonExistence(timeout: 10))
        openTab("Calendar")
        scrollTo(button(startingWith: "Easy run"))
        XCTAssert(button(containing: "5:30 /km").exists)
        shot("I history")
        openTab("Today")
        scrollUpTo(button(containing: "trained this week"))
        shot("J week card")
        openTab("Calendar")
        scrollTo(button(startingWith: "Easy run"))
        button(startingWith: "Easy run").tap()
        scrollTo(app.buttons["Delete run"])
        app.buttons["Delete run"].tap()
        sleep(1)
        app.buttons.matching(NSPredicate(format: "label == 'Delete run'")).allElementsBoundByIndex.last { $0.isHittable }?.tap()
        XCTAssert(button(startingWith: "Easy run").waitForNonExistence(timeout: 10))
    }

    @MainActor
    private func fill(_ field: String, _ text: String, isFilled: Bool = false) {
        let element = app.textFields.matching(NSPredicate(format: "label CONTAINS %@", field)).firstMatch
        scrollTo(element)
        // Make room before the keyboard opens: scrolling with it open leaves XCTest with the old place of the field
        if !app.keyboards.firstMatch.exists, element.frame.maxY > app.frame.maxY * 0.55 {
            app.swipeUp(velocity: .slow)
            scrollTo(element)
        }
        let number = element.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5))
        for _ in 0..<3 { // a tap on a list that still moves only stops it
            // On the number itself: only the right half of a row takes the cursor, and its middle is just outside it on iOS 27
            number.tap()
            if element.wait(for: \.hasFocusForTyping, toEqual: true, timeout: 2) { break }
        }
        if isFilled { number.doubleTap() } // selects what is there
        element.typeText(text)
    }

    @MainActor
    private func pickGoal(_ goal: String) {
        let picker = button(startingWith: "Goal")
        scrollTo(picker)
        picker.tap()
        XCTAssert(app.buttons[goal].waitForExistence(timeout: 5))
        app.buttons[goal].firstMatch.tap()
    }

    @MainActor
    private func scrollUpTo(_ element: XCUIElement) {
        for _ in 0..<8 where !(element.exists && element.isHittable) { app.swipeDown() }
        XCTAssert(element.isHittable)
    }

    /// The suggestion is the main button; an empty session is in the menu.
    @MainActor
    private func startEmptySession(_ name: String) {
        scrollTo(app.buttons["Start something else"])
        app.buttons["Start something else"].tap()
        app.buttons["Empty session"].tap()
        XCTAssert(app.alerts.textFields.firstMatch.waitForExistence(timeout: 5))
        if !name.isEmpty { app.alerts.textFields.firstMatch.typeText(name) }
        app.alerts.buttons["Start"].tap()
        XCTAssert(app.buttons["Add lift"].waitForExistence(timeout: 10))
    }

    /// The tick of a set in the open session: `number` counts the warm-ups too.
    @MainActor
    private func tick(_ lift: String, _ number: Int) -> XCUIElement { app.buttons["\(lift) \(number)"] }

    /// A new record of a WOD, or of a lift of a session that is over, shows after its editor has closed. In the open session it is at the set (klift ADR 0069).
    @MainActor
    private func dismissRecord(_ gain: String) {
        let record = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'New record' AND label CONTAINS %@", gain)).firstMatch
        XCTAssert(record.waitForExistence(timeout: 10))
        XCTAssert(button(startingWith: "Share ").exists)
        sleep(1)
        shot("y record")
        app.buttons["Done"].firstMatch.tap()
        XCTAssert(record.waitForNonExistence(timeout: 5))
    }

    @MainActor
    private func skipRest() {
        let skip = app.buttons["Skip the rest"].firstMatch
        XCTAssert(skip.waitForExistence(timeout: 5))
        skip.tap()
        XCTAssert(skip.waitForNonExistence(timeout: 5))
    }

    /// The entries of the sessions with that title, as the server has them.
    @MainActor
    private func savedLifts(in title: String) async throws -> [[String: Any]] {
        let log = try await send("GET", "bootstrap")
        let ids = (log["sessions"] as? [[String: Any]] ?? []).filter { $0["title"] as? String == title }.compactMap { $0["id"] as? String }
        return (log["entries"] as? [[String: Any]] ?? []).filter { ids.contains($0["session_id"] as? String ?? "") }
    }

    /// The next lift takes ticks while the one before it is still on its way, and nothing is stored twice (klift ADR 0069).
    @MainActor
    func testNextLiftWhileTheServerIsSlow() async throws {
        try launch()
        let server = try XCTUnwrap(app.launchEnvironment["KLIFT_LOCAL_SERVER"])
        let slow = try SlowServer(before: XCTUnwrap(URL(string: server)), seconds: 40)
        defer { slow.stop() }
        let port = try await slow.start()
        sleep(3) // the copy is written a moment after the log came in
        app.terminate()
        app.launchEnvironment["KLIFT_LOCAL_SERVER"] = "http://localhost:\(port)"
        app.launch()
        let title = "Slow \(Int(Date().timeIntervalSince1970))"
        startEmptySession(title)
        app.buttons["Add lift"].tap()
        find("back squat")
        button(startingWith: "Back squat").tap()
        XCTAssert(tick("Back squat", 1).waitForExistence(timeout: 5))
        for set in 1...3 {
            scrollTo(tick("Back squat", set))
            tick("Back squat", set).tap()
        }
        scrollTo(tick("Back squat", 4))
        let row = tick("Back squat", 4).frame
        tick("Back squat", 4).tap()
        // It is on its way now, and the server takes its time
        let sent = Date()
        // The note that says so comes in after a moment, and moves no row (klift ADR 0069)
        sleep(3)
        XCTAssertEqual(tick("Back squat", 4).frame, row)
        XCTAssert(app.swipeUpUntil(any(containing: "not sent yet")))
        scrollTo(app.buttons["Add lift"])
        app.buttons["Add lift"].tap()
        find("deadlift")
        button(startingWith: "Deadlift").tap()
        XCTAssert(tick("Deadlift", 1).waitForExistence(timeout: 2))
        scrollTo(tick("Deadlift", 1))
        XCTAssert(tick("Deadlift", 1).isEnabled)
        let tapped = Date()
        tick("Deadlift", 1).tap()
        XCTAssert(tick("Deadlift", 1).wait(for: \.isSelected, toEqual: true, timeout: 2))
        print("MEASURED tick while waiting: \(Date().timeIntervalSince(tapped)) s, \(Date().timeIntervalSince(sent)) s after the lift was done")
        XCTAssertLessThan(Date().timeIntervalSince(sent), 40) // or the answer was there, and this showed nothing
        shot("1 the server is slow")

        // Closed before the answer came
        app.terminate()
        app.launchEnvironment["KLIFT_LOCAL_SERVER"] = server
        app.launch()
        XCTAssert(tick("Deadlift", 1).waitForExistence(timeout: 20) || app.swipeUpUntil(tick("Deadlift", 1)))
        XCTAssert(tick("Deadlift", 1).isSelected)
        sleep(5)
        let lifts = try await savedLifts(in: title)
        XCTAssertEqual(lifts.filter { ($0["sets"] as? [Any])?.count == 4 }.count, 1) // the squats, once
        shot("2 after a restart")
    }

    /// You are asked once how you want to log, and both views are the same session (klift ADR 0072).
    @MainActor
    func testChooseView() throws {
        app.launchEnvironment["KLIFT_SESSION_LOOK"] = "ask"
        try launch()
        scrollTo(app.buttons["Start something else"])
        app.buttons["Start something else"].tap()
        app.buttons["Empty session"].tap()
        XCTAssert(app.alerts.textFields.firstMatch.waitForExistence(timeout: 5))
        app.alerts.textFields.firstMatch.typeText("Choose")
        app.alerts.buttons["Start"].tap()
        let question = app.staticTexts["How do you want to log?"]
        XCTAssert(question.waitForExistence(timeout: 10))
        shot("1 the question")
        button(startingWith: "One at a time").tap()
        XCTAssert(question.waitForNonExistence(timeout: 5))

        sleep(1)
        app.buttons["Add lift"].firstMatch.tap()
        find("back squat")
        button(startingWith: "Back squat").tap()
        XCTAssert(app.buttons["Set 1 done"].waitForExistence(timeout: 5))
        let weight = app.textFields["Weight in kg"]
        weight.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5)).tap()
        XCTAssert(weight.wait(for: \.hasFocusForTyping, toEqual: true, timeout: 5))
        weight.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 6) + "70")
        app.buttons["Done"].firstMatch.tap()
        sleep(1)
        app.buttons["Set 1 done"].tap()
        sleep(1)
        skipRest()

        app.buttons["More"].tap()
        app.buttons["Whole list"].tap()
        XCTAssert(tick("Back squat", 1).waitForExistence(timeout: 5))
        XCTAssert(tick("Back squat", 1).isSelected)
        XCTAssertEqual(app.textFields["Set 1 weight in kg"].value as? String, "70")
        shot("2 the list")
        app.buttons["More"].tap()
        app.buttons["One at a time"].tap()
        XCTAssert(app.buttons["Set 2 done"].waitForExistence(timeout: 5))

        app.terminate()
        app.launchEnvironment["KLIFT_SESSION_LOOK"] = "" // what you chose is what counts now
        app.launch()
        XCTAssert(app.buttons["Set 2 done"].waitForExistence(timeout: 20))
        XCTAssertFalse(question.waitForExistence(timeout: 2))
        shot("3 still one at a time")
    }

    /// One set at a time never waits for the server, and nothing is stored twice (klift ADR 0072).
    @MainActor
    func testOneAtATime() async throws {
        app.launchEnvironment["KLIFT_SESSION_LOOK"] = "oneAtATime"
        try launch()
        let server = try XCTUnwrap(app.launchEnvironment["KLIFT_LOCAL_SERVER"])
        let slow = try SlowServer(before: XCTUnwrap(URL(string: server)), seconds: 25)
        defer { slow.stop() }
        let port = try await slow.start()
        sleep(3) // the copy is written a moment after the log came in
        app.terminate()
        app.launchEnvironment["KLIFT_LOCAL_SERVER"] = "http://localhost:\(port)"
        app.launch()
        let title = "One \(Int(Date().timeIntervalSince1970))"
        startEmptySession(title)
        sleep(1)
        app.buttons["Add lift"].firstMatch.tap()
        find("back squat")
        button(startingWith: "Back squat").tap()
        XCTAssert(app.buttons["Set 1 done"].waitForExistence(timeout: 5))
        app.buttons["More"].tap()
        app.buttons["Add lift"].firstMatch.tap()
        find("deadlift")
        button(startingWith: "Deadlift").tap()
        button(startingWith: "Show Back squat").tap() // the mark at the top opens that lift
        XCTAssert(app.buttons["Back squat"].waitForExistence(timeout: 5))

        // The main button stays where it is: a set, its rest, the next set
        let place = app.buttons["Set 1 done"].frame
        for set in 1...4 {
            XCTAssert(app.buttons["Set \(set) done"].waitForExistence(timeout: 2))
            XCTAssertEqual(app.buttons["Set \(set) done"].frame, place)
            sleep(1) // a tap right after the screen changed is not taken
            app.buttons["Set \(set) done"].tap()
            if set < 4 {
                XCTAssert(app.buttons["skip-rest"].waitForExistence(timeout: 2))
                XCTAssertEqual(app.buttons["skip-rest"].frame, place)
                sleep(1)
                app.buttons["skip-rest"].tap()
            }
        }
        // The squats are on their way, and the next lift is there at once
        let next = app.buttons["Next: Deadlift"]
        XCTAssert(next.waitForExistence(timeout: 1))
        shot("1 one lift done")
        sleep(1)
        // The drawing of the next one is seen whole: above the rest bar, not under it
        let drawing = app.descendants(matching: .any).matching(NSPredicate(format: "label ENDSWITH 'a moving drawing of the lift'")).firstMatch
        XCTAssert(drawing.waitForExistence(timeout: 10))
        XCTAssertLessThanOrEqual(drawing.frame.maxY, app.buttons["Skip the rest"].firstMatch.frame.minY)
        next.tap()
        XCTAssert(app.buttons["Set 1 done"].waitForExistence(timeout: 1))
        shot("2 the next one")
        for set in 1...3 {
            XCTAssert(app.buttons["Set \(set) done"].waitForExistence(timeout: 2))
            sleep(1)
            app.buttons["Set \(set) done"].tap()
            if set < 3 {
                XCTAssert(app.buttons["skip-rest"].waitForExistence(timeout: 2))
                sleep(1)
                app.buttons["skip-rest"].tap()
            }
        }
        XCTAssert(app.buttons["Finish session"].waitForExistence(timeout: 2))
        sleep(1)
        app.buttons["Finish session"].tap()
        closeSummary()
        var lifts: [[String: Any]] = []
        for _ in 0..<60 where lifts.count < 2 {
            try await Task.sleep(for: .seconds(1))
            lifts = try await savedLifts(in: title)
        }
        XCTAssertEqual(lifts.compactMap { ($0["sets"] as? [Any])?.count }.sorted(), [3, 4])
    }

    /// The line under the main button leads back to a set or a lift, from every screen of one set at a time (#137).
    @MainActor
    func testStepBack() throws {
        app.launchEnvironment["KLIFT_SESSION_LOOK"] = "oneAtATime"
        try launch()
        startEmptySession("Back \(Int(Date().timeIntervalSince1970))")
        sleep(1)
        app.buttons["Add lift"].firstMatch.tap()
        find("back squat")
        button(startingWith: "Back squat").tap()
        XCTAssert(app.buttons["Set 1 done"].waitForExistence(timeout: 5))
        app.buttons["More"].tap()
        app.buttons["Add lift"].firstMatch.tap()
        find("deadlift")
        button(startingWith: "Deadlift").tap()

        // From the first set of a lift to the lift before it
        XCTAssert(app.buttons["Back to Back squat"].waitForExistence(timeout: 5))
        shot("1 the first set of the second lift")
        app.buttons["Back to Back squat"].tap()
        XCTAssert(app.buttons["Back squat"].waitForExistence(timeout: 5))
        XCTAssertFalse(button(startingWith: "Back to ").exists)
        let place = app.buttons["Set 1 done"].frame
        sleep(1)
        app.buttons["Set 1 done"].tap()

        // From the rest to the set just done, and on again. The rest goes on, and the main button stays
        XCTAssert(app.buttons["Back to Set 1"].waitForExistence(timeout: 5))
        shot("2 the rest")
        app.buttons["Back to Set 1"].tap()
        XCTAssert(app.buttons["Set 1 not done"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["Set 1 not done"].frame, place)
        XCTAssert(app.buttons["Skip the rest"].firstMatch.exists)
        shot("3 back at set 1")
        app.buttons["On to Set 2"].tap()
        XCTAssert(app.buttons["Set 2 done"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["Set 2 done"].frame, place)
        for set in 2...4 {
            XCTAssert(app.buttons["Set \(set) done"].waitForExistence(timeout: 5))
            sleep(1)
            app.buttons["Set \(set) done"].tap()
            if set < 4 {
                XCTAssert(app.buttons["skip-rest"].waitForExistence(timeout: 5))
                sleep(1)
                app.buttons["skip-rest"].tap()
            }
        }

        // A finished lift: a set of it, and from the next lift back to it
        XCTAssert(app.buttons["Next: Deadlift"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["Next: Deadlift"].frame, place)
        button(startingWith: "Change set 4").tap()
        XCTAssert(app.buttons["Set 4 not done"].waitForExistence(timeout: 5))
        XCTAssert(app.buttons["Back to Set 3"].exists && app.buttons["On to Deadlift"].exists)
        shot("4 a set of a finished lift")
        app.buttons["Leave it as it is"].tap()
        XCTAssert(app.buttons["Next: Deadlift"].waitForExistence(timeout: 5))
        sleep(1)
        app.buttons["Next: Deadlift"].tap()
        for set in 1...3 {
            XCTAssert(app.buttons["Set \(set) done"].waitForExistence(timeout: 5))
            sleep(1)
            app.buttons["Set \(set) done"].tap()
            if set < 3 {
                XCTAssert(app.buttons["skip-rest"].waitForExistence(timeout: 5))
                sleep(1)
                app.buttons["skip-rest"].tap()
            }
        }
        XCTAssert(app.buttons["Finish session"].waitForExistence(timeout: 5))
        shot("5 the second lift done")
        app.buttons["Add"].tap()
        XCTAssert(app.buttons["Add WOD"].waitForExistence(timeout: 5))
        shot("6 add")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)).tap() // closes the menu
        XCTAssert(app.buttons["Add WOD"].waitForNonExistence(timeout: 5))
        app.buttons["Back to Back squat"].tap()
        XCTAssert(button(startingWith: "Change set 1").waitForExistence(timeout: 5))
        XCTAssert(app.buttons["Back squat"].exists)
        shot("7 back at the first lift")
    }

    @MainActor
    func testLogALift() async throws {
        try launch()
        let title = "UI \(Int(Date().timeIntervalSince1970))"
        startEmptySession(title)
        app.buttons["Add lift"].tap()
        let search = app.searchFields.firstMatch
        XCTAssert(search.waitForExistence(timeout: 5))
        search.tap()
        shot("0 recent lifts")
        search.typeText("back squat")
        button(startingWith: "Back squat").tap()

        // All its sets, with the next step filled in (klift ADR 0058). One tap brings back last time's numbers
        XCTAssert(tick("Back squat", 1).waitForExistence(timeout: 5))
        XCTAssert(tick("Back squat", 4).exists)
        XCTAssert(app.staticTexts["+2.5 kg from last time"].waitForExistence(timeout: 5))
        shot("1 a lift")
        app.buttons["Same as last time"].tap()
        XCTAssert(app.buttons["Same as last time"].waitForNonExistence(timeout: 5))
        // −/+ above the keyboard carries on to the later sets, and does not count as doing one
        app.textFields["Set 2 weight in kg"].tap()
        app.buttons["2.5 kg more"].tap()
        app.buttons["Done"].firstMatch.tap()
        XCTAssertEqual(app.textFields["Set 4 weight in kg"].value as? String, "102.5")
        sleep(1)

        // Ticking moves no row, and the rest is at the bottom
        let rows = (1...4).map { tick("Back squat", $0).frame }
        tick("Back squat", 1).tap()
        XCTAssert(app.buttons["Skip the rest"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual((1...4).map { tick("Back squat", $0).frame }, rows)
        tick("Back squat", 2).tap()
        XCTAssert(any(containing: "New best").waitForExistence(timeout: 5)) // the lights at the set, which make room below it
        XCTAssertEqual((1...2).map { tick("Back squat", $0).frame }, Array(rows.prefix(2)))
        shot("2 two sets")

        // Closing the app between sets loses nothing
        app.terminate()
        app.launch()
        XCTAssert(tick("Back squat", 2).waitForExistence(timeout: 20))
        XCTAssert(tick("Back squat", 2).isSelected && !tick("Back squat", 3).isSelected)
        for set in 3...4 {
            scrollTo(tick("Back squat", set))
            tick("Back squat", set).tap()
        }
        sleep(5) // the lift is done: it is sent
        let saved = try await savedLifts(in: title)
        XCTAssertEqual(saved.count, 1)
        XCTAssertEqual((saved.first?["sets"] as? [Any])?.count, 4)
        scrollTo(app.buttons["Finish session"])
        app.buttons["Finish session"].tap()
        closeSummary()

        // Change it, now that the session is over
        app.buttons["Look back"].tap()
        let row = button(startingWith: "Back squat, set 2: 102.5 kg times 5")
        XCTAssert(row.waitForExistence(timeout: 10))
        row.tap()
        XCTAssert(app.buttons["Save changes"].waitForExistence(timeout: 5))
        scrollTo(app.buttons["Add set"])
        if app.buttons["Add set"].frame.maxY > app.buttons["Save changes"].frame.minY { app.swipeUp() } // an iPhone SE: it is half under the bar
        app.buttons["Add set"].tap()
        app.buttons["Save changes"].tap()
        XCTAssert(button(startingWith: "Back squat, set 5: 102.5 kg times 5").waitForExistence(timeout: 10))
        app.navigationBars.buttons.firstMatch.tap()

        // Repeat an older session: its lifts are a plan. Then delete it
        scrollTo(app.buttons["Start something else"])
        app.buttons["Start something else"].tap()
        button(startingWith: "Pull day, ").tap()
        XCTAssert(tick("Deadlift", 1).waitForExistence(timeout: 10))
        XCTAssertFalse(tick("Deadlift", 1).isSelected)
        shot("3 plan")
        app.buttons["More"].tap()
        app.buttons["Delete session"].tap()
        app.alerts.buttons["Delete"].tap()
        XCTAssert(app.tabBars.buttons["Today"].waitForExistence(timeout: 10))
    }

    /// After scrolling, the tab bar is one icon, the open tab. A tap on it brings the others back.
    @MainActor
    private func openTab(_ name: String) {
        let tab = app.tabBars.buttons[name], collapsed = app.buttons.matching(NSPredicate(format: "value CONTAINS 'Collapsed'")).firstMatch
        if !tab.exists, !collapsed.exists {
            let isInSession = app.buttons.matching(NSPredicate(format: "label IN {'Finish', 'Finish session', 'Add lift'} OR label BEGINSWITH 'Back to '")).firstMatch.waitForExistence(timeout: 2)
            if isInSession { app.navigationBars.buttons.firstMatch.tap() } // an open session has no tab bar
            // iOS 27 doesn't tell XCTest about the one icon, so tap where it is
            if !tab.waitForExistence(timeout: 2), !collapsed.exists { app.coordinate(withNormalizedOffset: CGVector(dx: 0.13, dy: 0.94)).tap() }
        }
        if !tab.exists, collapsed.exists { collapsed.tap() }
        XCTAssert(tab.waitForExistence(timeout: 5))
        tab.tap()
    }

    /// From the Calendar.
    @MainActor
    private func openTheWeek() {
        let details = button(startingWith: "Details of the week")
        scrollTo(details)
        if details.frame.maxY > app.frame.maxY - 100 { app.swipeUp(velocity: .slow) } // the tab bar lies over it
        details.tap()
    }

    /// Its button is at the top of Today, which stays where you scrolled it to.
    @MainActor
    private func openSettings() {
        let settings = app.navigationBars.buttons["Settings"]
        if !settings.waitForExistence(timeout: 5) { scrollUpTo(settings) }
        settings.tap()
        XCTAssert(app.navigationBars["Settings"].waitForExistence(timeout: 5))
    }

    /// XCUITest calls a row hittable when it is behind the bar at the bottom, and the tap then lands on a button of that bar.
    @MainActor
    private func isUnderTheBottomBar(_ element: XCUIElement) -> Bool {
        let buttons = ["Skip the rest", "Finish session", "Save changes"]
        if buttons.contains(element.label) { return false }
        let tops = buttons.map { app.buttons[$0].firstMatch }.filter { $0.exists && $0.frame.minY > app.frame.midY }.map { $0.frame.minY }
        return tops.min().map { element.frame.midY > $0 - 12 } ?? false
    }

    @MainActor
    private func find(_ text: String) {
        let search = app.searchFields.firstMatch
        XCTAssert(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText(text)
    }

    @MainActor
    private func scrollTo(_ element: XCUIElement) {
        for _ in 0..<8 where !(element.exists && element.isHittable && !isUnderTheBottomBar(element)) { app.swipeUp(velocity: .slow) }
        for _ in 0..<8 where !(element.exists && element.isHittable) { app.swipeDown(velocity: .slow) } // it went past
        XCTAssert(element.isHittable)
    }

    /// A goal, a session with one hold, and how it felt. Then one with everything skipped, which is not saved (klift ADR 0068). Run seed.py first: it takes the goal away.
    @MainActor
    func testStretching() throws {
        try launch()
        openTab("Library")
        app.segmentedControls.buttons["Stretching"].tap()
        XCTAssert(app.staticTexts["Choose a goal"].waitForExistence(timeout: 5) || any(containing: "Choose a goal").exists)
        shot("1 stretching")
        button(startingWith: "Touch your toes").tap()
        let cm = app.textFields["To go, cm"]
        XCTAssert(cm.waitForExistence(timeout: 5))
        fill("To go", "18")
        app.buttons["Done"].tap() // the keyboard
        // Three days with today in it: Monday, Wednesday and Friday are proposed
        let today = Date.now.formatted(.dateTime.weekday(.wide)), proposed = ["Monday", "Wednesday", "Friday"]
        if !proposed.contains(today) {
            for name in [today, "Monday"] {
                let toggle = app.switches[name]
                scrollTo(toggle)
                toggle.switches.firstMatch.tap()
            }
        }
        scrollTo(app.switches[today])
        XCTAssertEqual(app.switches[today].value as? String, "1")
        shot("2 goal")
        app.navigationBars.buttons["Save"].tap()
        XCTAssert(any(containing: "18 cm to go").waitForExistence(timeout: 10))
        shot("3 goal page")
        let start = button(startingWith: "Start, ")
        scrollTo(start)
        start.tap()
        // The whole session as a list first. A tap on a stretch says how
        let begin = app.buttons["Start"], skip = app.buttons["Skip"]
        XCTAssert(begin.waitForExistence(timeout: 5))
        XCTAssert(begin.isHittable)
        XCTAssert(any(containing: "3 stretches · 30 s each · 2 rounds").exists)
        XCTAssertFalse(skip.exists)
        shot("3b list")
        button(startingWith: "Calf stretch").tap()
        XCTAssert(any(containing: "Hands on a wall").waitForExistence(timeout: 5))
        shot("3c how")
        begin.tap()
        XCTAssert(skip.waitForExistence(timeout: 5))
        shot("4 player")
        XCTAssert(app.staticTexts["Right leg back"].waitForExistence(timeout: 60)) // one hold to its end: without any there is nothing to save
        app.terminate() // as when iOS closes it: it waits at the second hold
        try launch(showing: app.buttons["Go on"])
        XCTAssert(app.staticTexts["Right leg back"].exists)
        XCTAssertFalse(app.buttons["Start"].exists) // one under way opens without the list
        shot("4b opened again")
        for _ in 0..<20 where skip.exists { skip.tap() }
        XCTAssert(app.buttons["Good"].waitForExistence(timeout: 5))
        app.buttons["Good"].tap()
        shot("5 done")
        app.buttons["Save"].tap()
        XCTAssert(app.buttons["Good"].waitForNonExistence(timeout: 10))
        XCTAssertFalse(app.navigationBars["Measure"].waitForExistence(timeout: 3)) // measured today
        openTab("Library") // opened again, the app starts on Today
        app.segmentedControls.buttons["Stretching"].tap()
        XCTAssert(any(containing: "18 cm to go").waitForExistence(timeout: 5))
        shot("6 saved")
        scrollTo(button(startingWith: "Shoulders and back"))
        button(startingWith: "Shoulders and back").tap()
        XCTAssert(begin.waitForExistence(timeout: 5))
        app.buttons["Close"].tap() // nothing has started
        XCTAssert(begin.waitForNonExistence(timeout: 5))
        button(startingWith: "Shoulders and back").tap()
        begin.tap()
        XCTAssert(skip.waitForExistence(timeout: 5))
        for _ in 0..<20 where skip.exists { skip.tap() }
        XCTAssert(app.staticTexts["Nothing held"].waitForExistence(timeout: 5))
        shot("6b nothing held")
        app.buttons["Close"].tap()
        XCTAssert(app.buttons["Close"].waitForNonExistence(timeout: 5))
        openTab("Calendar")
        XCTAssert(any(containing: "30 s holds").waitForExistence(timeout: 5) || app.swipeUpUntil(any(containing: "30 s holds")))
        XCTAssert(any(containing: "Stretching").exists)
        shot("7 calendar")
    }

    @MainActor
    func testRoutineAndWods() throws {
        try launch()
        // Write a routine: a lift gets the sets of last time
        openTab("Library")
        app.buttons["Routines"].tap()
        XCTAssert(app.buttons["New routine"].waitForExistence(timeout: 5))
        app.buttons["New routine"].tap()
        let name = app.textFields["Name, such as Snatch day"]
        XCTAssert(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Leg day")
        app.buttons["Add lift"].tap()
        find("back squat")
        button(startingWith: "Back squat").tap()
        XCTAssert(app.textFields["Sets"].firstMatch.waitForExistence(timeout: 5))
        app.buttons["Add WOD"].tap()
        find("fran")
        button(startingWith: "Fran").tap()
        XCTAssert(app.staticTexts["Fran · WOD"].waitForExistence(timeout: 5))
        shot("u routine")

        // Closing the app loses nothing
        app.terminate()
        app.launch()
        XCTAssert(app.staticTexts["Fran · WOD"].waitForExistence(timeout: 20))
        app.buttons["Save"].tap()
        XCTAssert(app.buttons["Save"].waitForNonExistence(timeout: 10))
        openTab("Library") // the app was closed, so it starts on Today again
        app.buttons["Routines"].tap()
        XCTAssert(app.buttons["Start routine Leg day"].waitForExistence(timeout: 5))
        shot("y routines")
        app.buttons["Start routine Leg day"].tap()

        // Its lift with its sets, and the WOD still to do. It leaves the list when it is logged
        XCTAssert(tick("Back squat", 1).waitForExistence(timeout: 10))
        shot("v routine started")
        scrollTo(app.buttons["Log Fran"])
        app.buttons["Log Fran"].tap()
        XCTAssert(app.textFields["Minutes"].waitForExistence(timeout: 5))
        app.buttons["Save"].tap()
        XCTAssert(app.staticTexts["Enter your time"].waitForExistence(timeout: 5))
        app.textFields["Minutes"].tap()
        app.textFields["Minutes"].typeText("4")
        app.textFields["Seconds"].tap()
        app.textFields["Seconds"].typeText("10")
        shot("w wod")
        app.buttons["Save"].tap()
        dismissRecord("0:22 faster")
        XCTAssert(app.swipeUpUntil(button(containing: "4:10")))
        XCTAssertFalse(app.buttons["Log Fran"].exists)
        XCTAssert(tick("Back squat", 4).exists || app.swipeDownUntil(tick("Back squat", 4))) // one warm-up and three sets, as planned

        // A WOD typed in, saved under its own name
        let title = "UI \(Int(Date().timeIntervalSince1970))"
        scrollTo(app.buttons["Add WOD"])
        app.buttons["Add WOD"].tap()
        XCTAssert(app.textFields["Title"].waitForExistence(timeout: 5))
        app.textFields["Title"].tap()
        app.textFields["Title"].typeText(title)
        app.buttons.containing(NSPredicate(format: "label CONTAINS 'Scored by'")).firstMatch.tap()
        app.buttons["Total reps"].tap()
        let named = app.switches["Save as a named WOD"]
        named.switches.firstMatch.exists ? named.switches.firstMatch.tap() : named.tap()
        // Its muscles, if you want: they count on the body map (klift ADR 0048)
        scrollTo(button(startingWith: "Muscles, "))
        button(startingWith: "Muscles, ").tap()
        XCTAssert(button(startingWith: "Chest").waitForExistence(timeout: 5))
        button(startingWith: "Chest").tap()
        shot("w2 muscles of a wod")
        app.navigationBars["Muscles"].buttons.firstMatch.tap()
        XCTAssert(button(startingWith: "Muscles, Chest").waitForExistence(timeout: 5))
        scrollTo(app.textFields["Total reps"])
        app.textFields["Total reps"].tap()
        app.textFields["Total reps"].typeText("250")
        app.buttons["Save"].tap()
        XCTAssert(app.swipeUpUntil(button(containing: "250 reps")))
        button(containing: "250 reps").tap()
        XCTAssert(app.buttons["Change muscles"].waitForExistence(timeout: 5)) // it is a WOD of your own now
        shot("w3 named wod with muscles")
        app.buttons["Cancel"].tap()

        // An exercise Klift doesn't have
        scrollTo(app.buttons["Add lift"])
        app.buttons["Add lift"].tap()
        find("Atlas stone lift")
        app.buttons["Create “Atlas stone lift”"].tap()
        XCTAssert(app.buttons["Create"].waitForExistence(timeout: 5))
        let quads = button(startingWith: "Quads")
        scrollTo(quads)
        quads.tap()
        XCTAssert(button(containing: "Primary").waitForExistence(timeout: 5))
        shot("x new exercise")
        app.buttons["Create"].tap()
        XCTAssert(tick("Atlas stone lift", 1).waitForExistence(timeout: 10))
        XCTAssertFalse(app.navigationBars["New exercise"].exists)

        // The named WOD has a best now.
        openTab("Progress")
        scrollTo(button(containing: ", and WODs"))
        button(containing: ", and WODs").tap()
        XCTAssert(app.buttons["WODs"].waitForExistence(timeout: 5))
        app.buttons["WODs"].tap()
        XCTAssert(button(startingWith: title).waitForExistence(timeout: 5))
        XCTAssert(button(startingWith: "Fran").label.contains("4:10"))
    }

    /// Without a connection the app opens on the copy, and says so. With one again, it goes on.
    @MainActor
    func testWithoutAConnection() throws {
        try launch()
        sleep(3) // the copy is written a moment after the log came in
        let server = app.launchEnvironment["KLIFT_LOCAL_SERVER"]
        app.terminate()
        app.launchEnvironment["KLIFT_LOCAL_SERVER"] = "http://localhost:9" // nothing answers there
        app.launch()
        XCTAssert(app.staticTexts["This is your last saved log. You can log sets; saving needs a connection."].waitForExistence(timeout: 15))
        shot("1 offline")
        openTab("Progress")
        XCTAssert(button(startingWith: "Back squat").waitForExistence(timeout: 5))
        openTab("Today")
        scrollTo(button(startingWith: "Start Pull day"))
        button(startingWith: "Start Pull day").tap()
        sleep(2)
        scrollTo(app.staticTexts["Klift can't be reached. Check your connection and try again."])
        XCTAssertFalse(app.buttons["Add lift"].exists)
        app.terminate()
        app.launchEnvironment["KLIFT_LOCAL_SERVER"] = server
        app.launch()
        XCTAssert(app.tabBars.buttons["Today"].waitForExistence(timeout: 10))
        scrollTo(button(startingWith: "Start Pull day"))
        button(startingWith: "Start Pull day").tap() // it waits for the fresh log
        XCTAssert(app.buttons["Set 1 done"].firstMatch.waitForExistence(timeout: 15))
    }

    @MainActor
    func testRestTimer() async throws {
        try launch()
        let home = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        // A general timer of 30 seconds; iOS asks about notifications the first time
        app.navigationBars.buttons["Timer"].tap()
        XCTAssert(app.buttons["0:30"].waitForExistence(timeout: 5))
        shot("j timer")
        app.buttons["0:30"].tap()
        let allow = home.alerts.buttons["Allow"]
        if allow.waitForExistence(timeout: 5) { allow.tap() }
        let bar = button(startingWith: "Timer: 0:")
        XCTAssert(bar.waitForExistence(timeout: 5))
        shot("k timer bar")
        app.buttons["Skip the rest"].firstMatch.tap()
        XCTAssert(bar.waitForNonExistence(timeout: 5))

        // Ticking a warm-up set starts a rest of one minute, whatever the exercise has
        startEmptySession("")
        app.buttons["Add lift"].tap()
        XCTAssert(button(startingWith: "Back squat").waitForExistence(timeout: 5))
        button(startingWith: "Back squat").tap()
        tick("Back squat", 1).tap()
        let rest = button(startingWith: "Timer: ")
        XCTAssert(rest.waitForExistence(timeout: 5))
        XCTAssert(rest.label.contains("Warm-up"))
        app.buttons["15 seconds more"].firstMatch.tap()
        XCTAssert(button(startingWith: "Timer: 1:").waitForExistence(timeout: 5)) // 15 more than what was left
        shot("l rest in the session")

        // Outside the app: the Dynamic Island, then the lock screen, which shows the next set
        XCUIDevice.shared.press(.home)
        sleep(2)
        shot("m dynamic island")
        let top = home.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.0))
        top.press(forDuration: 0.1, thenDragTo: home.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.8)))
        let done = home.buttons["Set 2 done"].firstMatch
        XCTAssert(done.waitForExistence(timeout: 10))
        shot("n lock screen")

        // iOS often removes the app from memory during a rest. The buttons start it again, in the background
        app.terminate()
        home.buttons["Skip the rest"].firstMatch.tap()
        XCTAssert(home.buttons["Skip the rest"].firstMatch.waitForNonExistence(timeout: 15))
        home.buttons["2.5 kg more"].firstMatch.tap()
        sleep(2)
        shot("t weight changed")
        XCTAssert(home.staticTexts["105 kg × 5"].firstMatch.waitForExistence(timeout: 5))
        done.tap()
        XCTAssert(home.buttons["Set 3 done"].firstMatch.waitForExistence(timeout: 5))
        home.buttons["Set 3 done"].firstMatch.tap()
        XCTAssert(home.buttons["Set 4 done"].firstMatch.waitForExistence(timeout: 5))
        XCTAssert(home.buttons["Skip the rest"].firstMatch.exists) // each tick started a rest
        shot("o next set")
        app.terminate()
        home.buttons["Set 4 done"].firstMatch.tap()
        XCTAssert(home.buttons["Set 4 done"].firstMatch.waitForNonExistence(timeout: 20))

        // The lift is in the session, with the weight changed on the lock screen, and then on the server
        app.activate()
        XCTAssert(tick("Back squat", 4).waitForExistence(timeout: 20))
        XCTAssert(tick("Back squat", 4).isSelected)
        XCTAssertEqual(app.textFields["Set 4 weight in kg"].value as? String, "105")
        shot("q logged on the lock screen")
        var sent = false
        for _ in 0..<20 where !sent {
            try await Task.sleep(for: .seconds(1))
            let entries = try await send("GET", "bootstrap")["entries"] as? [[String: Any]] ?? []
            sent = entries.contains { ($0["sets"] as? [[String: Any]])?.last?["weight_kg"] as? Double == 105 }
        }
        XCTAssert(sent)
    }

    /// The app isn't running when a rest ends: the alert has to come from iOS.
    @MainActor
    func testRestAlert() throws {
        try launch()
        let home = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        app.navigationBars.buttons["Timer"].tap()
        app.buttons["0:30"].tap()
        let allow = home.alerts.buttons["Allow"]
        if allow.waitForExistence(timeout: 3) { allow.tap() }
        XCUIDevice.shared.press(.home)
        let alert = home.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] 'Klift' AND label CONTAINS \"Time's up\"")).firstMatch
        XCTAssert(alert.waitForExistence(timeout: 45), "no notification at the end")
        shot("r alert")
        app.activate()
        XCTAssert(app.buttons["Dismiss the timer"].firstMatch.waitForExistence(timeout: 10))
        app.buttons["Dismiss the timer"].firstMatch.tap()
    }

    @MainActor private func button(startingWith text: String) -> XCUIElement {
        app.buttons.containing(NSPredicate(format: "label BEGINSWITH %@", text)).firstMatch
    }

    @MainActor private func any(containing text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    @MainActor private func button(containing text: String) -> XCUIElement {
        app.buttons.containing(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    /// Spanish (klift ADR 0077): the main screens, with a screenshot of each to look at. Tabs by position, so the walk doesn't depend on their names.
    @MainActor
    func testSpanishScreens() async throws {
        app.launchArguments = ["-AppleLanguages", "(es)", "-AppleLocale", "es_ES"]
        try await send("PUT", "profile", ["level": "journal"])
        try await send("POST", "planned", ["planned_on": Date.now.formatted(.iso8601.year().month().day()), "kind": "run", "run_kind": "easy", "distance_m": 8_000])
        try launch(showing: app.tabBars.buttons["Hoy"])
        sleep(4) // the pictures of the lifts
        shot("es 1 today")
        app.swipeUp()
        shot("es 2 today below")
        app.swipeDown(velocity: .fast)
        app.swipeDown(velocity: .fast) // the bar of tabs comes back whole
        for name in ["Calendario", "Correr", "Progreso", "Biblioteca"] {
            app.tabBars.buttons[name].tap()
            sleep(1)
            shot("es 3 \(name)")
            app.swipeUp()
            shot("es 3 \(name) below")
            app.swipeDown(velocity: .fast)
        }
        app.tabBars.buttons["Hoy"].tap()
        app.navigationBars.buttons["Ajustes"].tap()
        shot("es 4 settings")
        app.buttons["Listo"].tap()
        scrollTo(app.buttons["Empezar otra cosa"])
        app.buttons["Empezar otra cosa"].tap()
        shot("es 5 something else")
        button(startingWith: "Pull day").tap()
        sleep(2)
        shot("es 6 session")
        // A comma, and it is kept as a number
        let weight = app.textFields.element(boundBy: 0)
        weight.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap() // the cursor goes after the number
        weight.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 6) + "82,5")
        shot("es 7 comma")
        XCTAssertEqual(weight.value as? String, "82,5")
        app.terminate()
        app.launchEnvironment["KLIFT_SESSION_LOOK"] = "oneAtATime"
        app.launch()
        sleep(3)
        shot("es 8 one set")
    }

    @MainActor
    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

private extension XCUIElement {
    var hasFocusForTyping: Bool { (value(forKey: "hasKeyboardFocus") as? Bool) ?? false }
}

private extension XCUIApplication {
    /// True once it is there.
    @MainActor func swipeUpUntil(_ element: XCUIElement) -> Bool {
        for _ in 0..<6 where !element.exists { swipeUp() }
        return element.exists
    }
    @MainActor func swipeDownUntil(_ element: XCUIElement) -> Bool {
        for _ in 0..<6 where !element.exists { swipeDown() }
        return element.exists
    }
}

/// Stands between the app and the server, and holds back the answer to a new lift. The server has it at once.
private final class SlowServer: Sendable {
    private let listener: NWListener
    private let server: URL
    private let seconds: Double

    init(before server: URL, seconds: Double) throws {
        (listener, self.server, self.seconds) = (try NWListener(using: .tcp), server, seconds)
    }

    /// The port it listens on.
    func start() async throws -> UInt16 {
        listener.newConnectionHandler = { [self] connection in
            connection.start(queue: .global())
            read(connection, Data())
        }
        listener.start(queue: .global())
        for _ in 0..<50 where listener.port == nil || listener.port == .any { try await Task.sleep(for: .seconds(0.1)) }
        return try XCTUnwrap(listener.port).rawValue
    }

    func stop() { listener.cancel() }

    /// One request per connection: read all of it, pass it on, and give the answer back.
    private func read(_ connection: NWConnection, _ so: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { [self] data, _, isEnd, error in
            let all = so + (data ?? Data())
            if let request = request(all) {
                Task { await answer(request, on: connection) }
            } else if isEnd || error != nil {
                connection.cancel()
            } else {
                read(connection, all)
            }
        }
    }

    /// Nil until the whole request is there.
    private func request(_ data: Data) -> URLRequest? {
        guard let split = data.range(of: Data("\r\n\r\n".utf8)) else { return nil }
        let lines = String(decoding: data[..<split.lowerBound], as: UTF8.self).components(separatedBy: "\r\n")
        let first = lines[0].split(separator: " "), body = Data(data[split.upperBound...])
        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            headers[line[..<colon].lowercased()] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        guard body.count >= Int(headers["content-length"] ?? "") ?? 0, first.count > 1, let url = URL(string: String(first[1]), relativeTo: server) else { return nil }
        var request = URLRequest(url: url.absoluteURL)
        request.httpMethod = String(first[0])
        for (name, value) in headers where !["host", "content-length", "connection", "accept-encoding"].contains(name) { request.setValue(value, forHTTPHeaderField: name) }
        if !body.isEmpty { request.httpBody = body }
        return request
    }

    private func answer(_ request: URLRequest, on connection: NWConnection) async {
        guard let (data, response) = try? await URLSession.shared.data(for: request), let response = response as? HTTPURLResponse else { return connection.cancel() }
        if request.httpMethod == "POST", request.url?.lastPathComponent == "entries" { try? await Task.sleep(for: .seconds(seconds)) }
        let head = "HTTP/1.1 \(response.statusCode) OK\r\nContent-Type: \(response.value(forHTTPHeaderField: "Content-Type") ?? "application/json")\r\nContent-Length: \(data.count)\r\nConnection: close\r\n\r\n"
        connection.send(content: Data(head.utf8) + data, completion: .contentProcessed { _ in connection.cancel() })
    }
}
