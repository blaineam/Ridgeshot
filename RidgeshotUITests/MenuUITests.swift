import XCTest

/// Main menu: target / format pickers (incl. the age gate), footer, and the
/// play buttons' routing.
final class MenuUITests: RidgeshotUITestCase {

    func testMenuShowsNonAnimalModesForMinorWithDefaultsSelected() {
        launch(age: "minor")
        waitForMenu()
        XCTAssertEqual(text("menu.title").label, "RIDGESHOT")
        for mode in ["olympic", "steelOnly", "bottleBlast"] {
            XCTAssertTrue(button("menu.targetMode.\(mode)").exists, "missing \(mode) chip")
        }
        XCTAssertFalse(button("menu.targetMode.animalsOnly").exists, "3D Animals must be hidden for minors")
        XCTAssertTrue(button("menu.targetMode.olympic").isSelected)
        XCTAssertTrue(button("menu.format.classic").isSelected)
        XCTAssertFalse(button("menu.format.quickfire").isSelected)
        for id in ["menu.passAndPlay", "menu.online", "menu.leaderboard", "menu.settings"] {
            XCTAssertTrue(button(id).isHittable, "\(id) not hittable")
        }
    }

    func testAdultSeesAnimalsChip() {
        launch(age: "adult")
        waitFor(button("menu.targetMode.animalsOnly"))
        XCTAssertTrue(button("menu.targetMode.olympic").isSelected)
    }

    func testSelectingFormatAndTargetMovesSelectionAndTargetPersists() {
        launch(age: "minor")
        waitForMenu()
        button("menu.format.quickfire").tap()
        waitUntilSelected(button("menu.format.quickfire"))
        XCTAssertFalse(button("menu.format.classic").isSelected)

        button("menu.targetMode.steelOnly").tap()
        waitUntilSelected(button("menu.targetMode.steelOnly"))
        XCTAssertFalse(button("menu.targetMode.olympic").isSelected)

        // Target pick is a saved preference; the format is per-visit state.
        relaunchKeepingDefaults(age: "minor")
        waitForMenu()
        XCTAssertTrue(button("menu.targetMode.steelOnly").isSelected)
        XCTAssertTrue(button("menu.format.classic").isSelected)
    }

    func testFooterReflectsTutorialState() {
        launch(tutorialSeen: false)
        waitFor(text("menu.footer"))
        XCTAssertEqual(text("menu.footer").label, "First time? Pick Pass-and-play — we'll walk you through.")
        app.terminate()

        launch(tutorialSeen: true)
        waitFor(text("menu.footer"))
        XCTAssertEqual(text("menu.footer").label, "Send a turn through iMessage to play with a friend.")
    }

    func testSoloButtonStartsSoloRoundInChosenFormat() {
        launch()
        waitForMenu()
        button("menu.format.quickfire").tap()
        button("menu.solo").tap()
        waitForRange()
        XCTAssertEqual(text("hud.end").label, "END 1/3")
        XCTAssertEqual(text("hud.shot").label, "Shot 1/3")
        XCTAssertEqual(text("hud.p1.score").label, "0")
        XCTAssertEqual(text("hud.p1.name").label, "You")
    }

    func testPassAndPlayStartsTwoPlayerClassicMatch() {
        launch()
        waitForMenu()
        button("menu.passAndPlay").tap()
        waitForRange()
        XCTAssertEqual(text("hud.end").label, "END 1/6")
        XCTAssertEqual(text("hud.shot").label, "Shot 1/5")
        XCTAssertEqual(text("hud.p1.name").label, "You")
        XCTAssertEqual(text("hud.p2.name").label, "Challenger")
        XCTAssertTrue(text("hud.station.distance").label.hasSuffix(" yd"))
    }
}
