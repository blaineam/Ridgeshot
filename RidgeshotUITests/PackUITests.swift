import XCTest

/// Optional packs: the free app shows locked ranges and gear that open the
/// pack sheet (never blocking play); hermetic mode runs unlocked. The App
/// Store is not reachable in UI-test mode, so purchases themselves are
/// covered by the PackStore unit tests.
final class PackUITests: RidgeshotUITestCase {

    private let free = ["-RidgeshotUITestFree", "1"]

    private func el(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }

    func testLockedRangeOpensThePackSheetWithTheOptionalNote() {
        launch(extraArgs: free)
        waitForMenu()
        waitFor(button("menu.range.random"))
        button("menu.range.ladder").tap()
        waitFor(text("PackTitle"))
        let note = waitFor(text("PackSupportNote"))
        XCTAssertTrue(note.label.contains("completely optional"))
        XCTAssertTrue(el("PackRestoreButton").exists)
        XCTAssertTrue(el("PackFreePickBanner").exists, "the one free pick is offered")
        XCTAssertTrue(el("PackRow.tracers").exists && el("PackRow.ladder").exists)
        button("PackDoneButton").tap()
        waitForMenu()
    }

    func testLockedRangeNeverStopsAFreeRound() {
        launch(extraArgs: free)
        waitForMenu()
        button("menu.solo").tap()
        waitForRange()
    }

    func testPacksButtonOpensTheSheet() {
        launch(extraArgs: free)
        waitForMenu()
        button("menu.packs").tap()
        waitFor(text("PackTitle"))
    }

    func testLockedTracerOpensThePackSheet() {
        launch(extraArgs: free)
        waitForMenu()
        openSettings()
        let row = app.buttons.matching(NSPredicate(format: "identifier == 'settings.bulletTrail' OR label BEGINSWITH 'Bullet trail'")).firstMatch
        scrollTo(row).tap()
        scrollTo(button("trail.teal")).tap()
        waitFor(text("PackTitle"))
        button("PackDoneButton").tap()
    }

    func testHermeticModeRunsUnlockedAndPlaysARange() {
        launch()
        waitForMenu()
        button("menu.range.ladder").tap()
        XCTAssertFalse(text("PackTitle").waitForExistence(timeout: 2))
        waitUntilSelected(button("menu.range.ladder"))
        button("menu.solo").tap()
        waitForRange()
    }
}
