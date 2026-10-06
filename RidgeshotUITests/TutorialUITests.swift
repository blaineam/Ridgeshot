import XCTest

/// First-run coachmarks over the live range.
final class TutorialUITests: RidgeshotUITestCase {

    func testWalkThroughEveryCoachmarkAndItStaysDismissed() {
        launch(route: "game-solo", tutorialSeen: false)
        let title = text("tutorial.title")
        let primary = button("tutorial.primary")
        waitForLabel(title, "Welcome to Ridgeshot", timeout: sceneTimeout)
        XCTAssertEqual(primary.label, "Let's go")

        let steps = ["Press and hold to settle", "Steady on glass", "Pick your holdover",
                     "Read the wind", "Lift to break the trigger"]
        for step in steps {
            primary.tap()
            waitForLabel(title, step)
        }
        XCTAssertEqual(primary.label, "Got it")
        primary.tap()
        waitForAbsence(title)
        waitForLabel(text("game.aimIndicator"), "Press and hold to aim")

        // Completing the walkthrough is remembered.
        relaunchKeepingDefaults(route: "game-solo")
        waitForRange()
        XCTAssertFalse(text("tutorial.title").exists)
    }

    func testCoachmarksAdvanceWithTheShooter() {
        launch(route: "game-solo", tutorialSeen: false)
        waitForLabel(text("tutorial.title"), "Welcome to Ridgeshot", timeout: sceneTimeout)
        button("tutorial.primary").tap()
        waitForLabel(text("tutorial.title"), "Press and hold to settle")

        // Shouldering the rifle (raising → holding) walks the card forward
        // to the holdover step without touching Continue.
        fireShot()
        waitForLabel(text("tutorial.title"), "Pick your holdover", timeout: sceneTimeout)
    }

    func testSkipDismisses() {
        launch(route: "game-solo", tutorialSeen: false)
        waitFor(button("tutorial.skip"), timeout: sceneTimeout).tap()
        waitForAbsence(text("tutorial.title"))
        waitForLabel(text("game.aimIndicator"), "Press and hold to aim")
    }
}
