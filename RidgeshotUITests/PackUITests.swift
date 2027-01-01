import XCTest

/// Optional packs: the free app shows locked ranges and gear that open the
/// pack sheet (never blocking play); hermetic mode runs unlocked. The App
/// Store is not reachable in UI-test mode, so purchases themselves are
/// covered by the PackStore unit tests.
final class PackUITests: RidgeshotUITestCase {

    private let free = ["-RidgeshotUITestFree", "1"]

    private func el(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }

    private func pack(_ name: String) -> String { "com.blainemiller.ridgeshot.pack.\(name)" }
    private func any(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }
    /// Scrolls the paywall until the element sits clear of the buy panel.
    private func reveal(_ e: XCUIElement) {
        // Drag inside the sheet: on iPad a swipe on the whole app can miss the form sheet.
        let page = app.scrollViews["SuiteShowcasePage"].firstMatch
        for _ in 0..<14 {
            if e.exists && e.isHittable && !underPanel(e) { return }
            guard page.exists else { app.swipeUp(velocity: .slow); continue }
            page.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45))
                .press(forDuration: 0.05, thenDragTo: page.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08)),
                       withVelocity: .slow, thenHoldForDuration: 0.1)
        }
    }

    /// `isHittable` is also true for a card behind the buy panel, where a tap lands on a buy button.
    private func underPanel(_ e: XCUIElement) -> Bool {
        let panel = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'SuiteOffer.' OR identifier == 'SuiteShowcaseBuy'"))
            .allElementsBoundByIndex.map(\.frame)
        guard let top = panel.map(\.minY).min(), let left = panel.map(\.minX).min() else { return false }
        return e.frame.midX >= left && e.frame.midY >= top - 24
    }

    func testLockedRangeOpensThePackSheetWithTheOptionalNote() {
        launch(extraArgs: free)
        waitForMenu()
        waitFor(button("menu.range.random"))
        button("menu.range.ladder").tap()
        waitFor(any("SuiteShowcaseHeadline"))
        XCTAssertTrue(waitFor(any("SuiteOffer.\(pack("ladder"))")).isSelected, "the tapped range is the one offered")
        XCTAssertTrue(any("SuiteShowcaseRestore").exists)
        XCTAssertTrue(any("SuiteShowcaseFreePick").exists, "the one free pick is offered")
        XCTAssertTrue(any("SuiteShowcaseTerms").exists && any("SuiteShowcasePrivacy").exists)
        reveal(any("SuitePack.\(pack("tracers"))"))
        XCTAssertTrue(any("SuitePack.\(pack("tracers"))").exists)
        reveal(any("SuiteSupportNote"))
        XCTAssertTrue(waitFor(any("SuiteSupportNote")).label.contains("completely optional"))
        button("SuiteShowcaseClose").tap()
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
        waitFor(any("SuiteShowcaseHeadline"))
        reveal(any("SuiteBundle.ultimate"))
        XCTAssertTrue(any("SuiteBundle.playerwon").exists && any("SuiteBundle.ultimate").exists, "both bundles are offered")
    }

    func testLockedTracerOpensThePackSheet() {
        launch(extraArgs: free)
        waitForMenu()
        openSettings()
        let row = app.buttons.matching(NSPredicate(format: "identifier == 'settings.bulletTrail' OR label BEGINSWITH 'Bullet trail'")).firstMatch
        scrollTo(row).tap()
        scrollTo(button("trail.teal")).tap()
        waitFor(any("SuiteShowcaseHeadline"))
        XCTAssertTrue(waitFor(any("SuiteOffer.\(pack("tracers"))")).isSelected, "the tapped gear is the one offered")
        button("SuiteShowcaseClose").tap()
    }

    func testHermeticModeRunsUnlockedAndPlaysARange() {
        launch()
        waitForMenu()
        button("menu.range.ladder").tap()
        XCTAssertFalse(any("SuiteShowcaseHeadline").waitForExistence(timeout: 2))
        waitUntilSelected(button("menu.range.ladder"))
        button("menu.solo").tap()
        waitForRange()
    }
}
