import XCTest

/// Settings sheet: units, sound / haptics toggles, bullet-trail picker,
/// replay tutorial, the age-verification row (stubbed requester), and the
/// MillerKit support / about sections.
final class SettingsUITests: RidgeshotUITestCase {

    func testOpenAndDone() {
        launch()
        openSettings()
        XCTAssertTrue(app.navigationBars["Settings"].exists)
        XCTAssertTrue(app.segmentedControls["settings.units"].buttons["Imperial (yd)"].isSelected,
                      "en_US defaults to imperial")
        button("settings.done").tap()
        waitForAbsence(button("settings.done"))
        XCTAssertTrue(button("menu.solo").isHittable)
    }

    func testUnitsSwitchToMetricChangesHUD() {
        launch()
        openSettings()
        let metric = app.segmentedControls["settings.units"].buttons["Metric (m)"]
        metric.tap()
        waitUntilSelected(metric)
        button("settings.done").tap()
        waitForAbsence(button("settings.done"))

        button("menu.solo").tap()
        waitForRange()
        XCTAssertTrue(text("hud.station.distance").label.hasSuffix(" m"),
                      "distance should read in metres, got \(text("hud.station.distance").label)")
        XCTAssertEqual(text("hud.wind.unit").label, "m/s")
    }

    func testTogglesFlipAndSurviveReopeningTheSheet() {
        launch()
        openSettings()
        let ids = ["settings.music", "settings.sfx", "settings.haptics"]
        for id in ids {
            let toggle = app.switches[id]
            waitFor(toggle)
            XCTAssertEqual(switchValue(toggle), "1", "\(id) defaults on")
            flip(toggle)
            let off = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == '0'"), object: toggle)
            XCTAssertEqual(XCTWaiter().wait(for: [off], timeout: uiTimeout), .completed, "\(id) did not turn off")
        }
        button("settings.done").tap()
        waitForAbsence(button("settings.done"))

        openSettings()
        for id in ids {
            XCTAssertEqual(switchValue(app.switches[id]), "0", "\(id) should stay off")
        }
    }

    /// The NavigationLink row (its label reads "Bullet trail, <colour>").
    private var trailRow: XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier == 'settings.bulletTrail' OR label BEGINSWITH 'Bullet trail'")).firstMatch
    }

    func testBulletTrailPickerSelectsGreen() {
        launch()
        openSettings()
        let row = scrollTo(trailRow)
        XCTAssertTrue(row.label.contains("Amber"), "default trail is Amber, row reads \(row.label)")
        row.tap()

        waitFor(button("trail.green"))
        XCTAssertTrue(button("trail.amber").isSelected)
        XCTAssertEqual(app.navigationBars.firstMatch.identifier, "Bullet trail")
        button("trail.green").tap()

        // Picking pops back to Settings with the new value on the row.
        waitFor(button("settings.done"))
        let updated = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label CONTAINS 'Green'"), object: trailRow)
        XCTAssertEqual(XCTWaiter().wait(for: [updated], timeout: uiTimeout), .completed)

        scrollTo(trailRow).tap()
        waitUntilSelected(button("trail.green"))
        XCTAssertFalse(button("trail.amber").isSelected)
    }

    func testReplayTutorialResetsFirstRunFlow() {
        launch(tutorialSeen: true)
        openSettings()
        scrollTo(button("settings.replayTutorial")).tap()
        waitForAbsence(button("settings.done"))
        waitForLabel(text("menu.footer"), "First time? Pick Pass-and-play — we'll walk you through.")

        button("menu.solo").tap()
        waitForLabel(text("tutorial.title"), "Welcome to Ridgeshot", timeout: sceneTimeout)
    }

    func testAgeVerificationRowHiddenWhenUnavailable() {
        launch()
        openSettings()
        scrollTo(button("settings.replayTutorial"))
        XCTAssertFalse(button("settings.ageVerification").exists)
    }

    func testAgeVerificationSuccessUnlocksAnimals() {
        launch(age: "verifiable-adult")
        waitForMenu()
        XCTAssertFalse(button("menu.targetMode.animalsOnly").exists)

        openSettings()
        scrollTo(button("settings.ageVerification")).tap()
        waitForAbsence(button("settings.ageVerification"))
        XCTAssertFalse(app.alerts["Age Verification"].exists, "success needs no alert")
        button("settings.done").tap()
        waitForAbsence(button("settings.done"))

        waitFor(button("menu.targetMode.animalsOnly"))
    }

    func testAgeVerificationNotAdultExplainsAndKeepsAnimalsHidden() {
        launch(age: "verifiable-minor")
        openSettings()
        scrollTo(button("settings.ageVerification")).tap()

        let alert = waitFor(app.alerts["Age Verification"])
        XCTAssertFalse(alert.staticTexts.allElementsBoundByIndex.filter { !$0.label.isEmpty && $0.label != "Age Verification" }.isEmpty,
                       "alert should carry an explanation")
        alert.buttons["OK"].tap()
        waitForAbsence(app.alerts["Age Verification"])

        button("settings.done").tap()
        waitForAbsence(button("settings.done"))
        XCTAssertFalse(button("menu.targetMode.animalsOnly").exists)
    }

    func testAgeVerificationDeclinedExplains() {
        launch(age: "verifiable-declined")
        openSettings()
        scrollTo(button("settings.ageVerification")).tap()
        let alert = waitFor(app.alerts["Age Verification"])
        alert.buttons["OK"].tap()
        waitForAbsence(app.alerts["Age Verification"])
        XCTAssertTrue(button("settings.done").exists, "the sheet stays up after the alert")
    }

    func testSupportAndAboutSectionsPresent() {
        launch()
        openSettings()
        // MillerKit rows open mail / the review sheet / URLs — never tapped.
        scrollTo(app.staticTexts["Version"])
        let feedback = app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] 'Feedback'")).firstMatch
        XCTAssertTrue(feedback.exists)
    }
}
