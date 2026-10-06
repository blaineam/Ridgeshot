import XCTest

/// iPad-only layout contracts: the menu and results read as centred,
/// width-capped columns, and Settings presents as a form sheet rather than
/// a full-width page. Skipped on iPhone.
final class iPadLayoutUITests: RidgeshotUITestCase {

    override func setUpWithError() throws {
        try super.setUpWithError()
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "iPad layout checks")
    }

    func testMenuColumnIsCentredAndCapped() {
        launch()
        waitForMenu()
        let window = app.windows.firstMatch.frame
        for id in ["menu.solo", "menu.passAndPlay", "menu.online", "menu.leaderboard"] {
            let frame = button(id).frame
            XCTAssertLessThanOrEqual(frame.width, 480, "\(id) should be capped to the 480 pt column")
            XCTAssertEqual(frame.midX, window.midX, accuracy: 2, "\(id) should be centred")
        }
    }

    func testSettingsPresentsAsSheetNarrowerThanWindow() {
        launch()
        openSettings()
        let window = app.windows.firstMatch.frame
        let bar = app.navigationBars["Settings"].frame
        XCTAssertLessThan(bar.width, window.width, "Settings should be a sheet, not full width")
        XCTAssertEqual(bar.midX, window.midX, accuracy: 2)
    }

    func testResultsPanelIsCapped() {
        launch(route: "results")
        let rematch = waitFor(button("results.rematch")).frame
        let window = app.windows.firstMatch.frame
        XCTAssertLessThanOrEqual(rematch.width, 560)
        XCTAssertEqual(rematch.midX, window.midX, accuracy: 2)
    }
}
