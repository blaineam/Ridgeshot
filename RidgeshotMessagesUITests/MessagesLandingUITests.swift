import XCTest

/// The iMessage extension's UI, hosted by RidgeshotMessagesUIHost (the same
/// MessagesLandingViewController / InMessageGameView sources the extension
/// ships, fed IMessageScreenshotStub matches). The host prints the landing
/// handler's Action — what MessagesViewController would do next — to the
/// `host.lastAction` label.
final class MessagesLandingUITests: XCTestCase {

    private var app: XCUIApplication!
    private let timeout: TimeInterval = 20

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    override func tearDown() {
        app?.terminate()
        app = nil
        super.tearDown()
    }

    private func launch(_ landing: String, adult: Bool = false) {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestLanding", landing,
                               "-UITestAdult", adult ? "YES" : "NO",
                               "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        self.app = app
    }

    private func text(_ id: String) -> XCUIElement { app.staticTexts[id] }
    private func button(_ id: String) -> XCUIElement { app.buttons[id] }

    private func waitForLabel(_ element: XCUIElement, _ label: String, timeout: TimeInterval? = nil,
                              file: StaticString = #filePath, line: UInt = #line) {
        let match = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == true AND label == %@", label), object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [match], timeout: timeout ?? self.timeout), .completed,
                       "Expected \"\(label)\", got \"\(element.exists ? element.label : "<missing>")\"",
                       file: file, line: line)
    }

    private func lastAction(is expected: String, timeout: TimeInterval? = nil,
                            file: StaticString = #filePath, line: UInt = #line) {
        waitForLabel(text("host.lastAction"), expected, timeout: timeout, file: file, line: line)
    }

    // MARK: - Composer

    func testNewChallengeComposerSendsChosenFormatAndTargets() {
        launch("new")
        waitForLabel(text("im.status"), "CHOOSE A FORMAT")
        XCTAssertTrue(button("im.format.classic").isSelected)
        XCTAssertTrue(button("im.target.olympic").isSelected)
        XCTAssertFalse(button("im.target.animalsOnly").exists, "no 3D Animals without verification")

        button("im.format.quickfire").tap()
        button("im.target.bottleBlast").tap()
        XCTAssertTrue(button("im.format.quickfire").isSelected)
        XCTAssertFalse(button("im.format.classic").isSelected)
        XCTAssertTrue(button("im.target.bottleBlast").isSelected)

        button("im.sendChallenge").tap()
        lastAction(is: "createMatch(quickfire, bottleBlast)")
    }

    func testVerifiedAdultCanChallengeWithAnimals() {
        launch("new", adult: true)
        let animals = button("im.target.animalsOnly")
        XCTAssertTrue(animals.waitForExistence(timeout: timeout))
        animals.tap()
        button("im.sendChallenge").tap()
        lastAction(is: "createMatch(classic, animalsOnly)")
    }

    // MARK: - Match in progress

    func testTakeTurnWhenItIsTheViewersTurn() {
        launch("take-turn")
        waitForLabel(text("im.status"), "MATCH IN PROGRESS")
        XCTAssertEqual(text("im.score.local").label, "13")
        XCTAssertEqual(text("im.score.opponent").label, "21")
        XCTAssertEqual(text("im.endInfo").label, "End 4/6 • Classic")
        XCTAssertFalse(text("im.waiting").exists)
        button("im.takeTurn").tap()
        lastAction(is: "takeTurn(end: 4)")
    }

    func testWaitingWhenTheOpponentIsUp() {
        launch("waiting")
        waitForLabel(text("im.waiting"), "Waiting for Challenger")
        XCTAssertEqual(text("im.score.local").label, "21")
        XCTAssertFalse(button("im.takeTurn").exists)
    }

    func testAnimalMatchBlockedWithoutVerification() {
        launch("animals-blocked")
        XCTAssertTrue(text("im.animalsBlocked").waitForExistence(timeout: timeout))
        XCTAssertTrue(text("im.animalsBlocked").label.contains("3D animal targets"))
        XCTAssertFalse(button("im.takeTurn").exists)
    }

    func testAnimalMatchPlayableOnceVerified() {
        launch("animals-blocked", adult: true)
        XCTAssertTrue(button("im.takeTurn").waitForExistence(timeout: timeout))
        XCTAssertFalse(text("im.animalsBlocked").exists)
    }

    // MARK: - Complete / pending

    func testMatchCompleteOffersRematch() {
        launch("complete")
        waitForLabel(text("im.status"), "MATCH COMPLETE")
        XCTAssertEqual(text("im.winner").label, "You won")
        XCTAssertEqual(text("im.score.local").label, "35")
        XCTAssertEqual(text("im.score.opponent").label, "23")
        button("im.rematch").tap()
        lastAction(is: "rematch(classic)")
    }

    func testPendingTurnSends() {
        launch("pending")
        waitForLabel(text("im.status"), "YOUR TURN IS READY")
        XCTAssertEqual(text("im.endInfo").label, "End 4/6 • Classic")
        button("im.sendTurn").tap()
        lastAction(is: "sendPendingTurn(end: 4)")
    }
}
