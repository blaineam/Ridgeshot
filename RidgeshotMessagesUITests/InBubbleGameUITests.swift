import XCTest

/// The in-bubble SceneKit game (InMessageGameView): one shot, handed back
/// through onTurnComplete; or an abort.
final class InBubbleGameUITests: XCTestCase {

    private var app: XCUIApplication!
    /// The SceneKit range mount + bullet flight are slow on a loaded host.
    private let sceneTimeout: TimeInterval = 60

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-UITestLanding", "game", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
    }

    override func tearDown() {
        app?.terminate()
        app = nil
        super.tearDown()
    }

    private func waitForLabel(_ element: XCUIElement, _ label: String, timeout: TimeInterval,
                              file: StaticString = #filePath, line: UInt = #line) {
        let match = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == true AND label == %@", label), object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [match], timeout: timeout), .completed,
                       "Expected \"\(label)\", got \"\(element.exists ? element.label : "<missing>")\"",
                       file: file, line: line)
    }

    func testOneShotCompletesTheTurn() {
        waitForLabel(app.staticTexts["game.aimIndicator"], "Press and hold to aim", timeout: sceneTimeout)
        XCTAssertEqual(app.staticTexts["im.game.hud"].label, "END 1/3 · SHOT 1/3")
        XCTAssertEqual(app.staticTexts["host.lastAction"].label, "none")

        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 1.2)

        // One shot recorded; the turn passes to the opponent.
        waitForLabel(app.staticTexts["host.lastAction"], "turnComplete(shots: 1, shooter: two)",
                     timeout: sceneTimeout)
    }

    func testAbortHandsBackWithoutAShot() {
        let abort = app.buttons["im.game.abort"]
        XCTAssertTrue(abort.waitForExistence(timeout: sceneTimeout))
        abort.tap()
        waitForLabel(app.staticTexts["host.lastAction"], "abort", timeout: 20)
    }
}
