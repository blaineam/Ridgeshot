import XCTest

/// Results screen: 1v1 headlines / winner badge / per-end strip, the solo
/// summary with personal best, and the rematch / main-menu exits.
final class ResultsUITests: RidgeshotUITestCase {

    func testWinnerResults() {
        launch(route: "results")
        waitForLabel(text("results.headline"), "You won!")
        XCTAssertEqual(text("results.p1.score").label, "30")
        XCTAssertEqual(text("results.p2.score").label, "27")
        XCTAssertTrue(text("results.p1.winner").exists)
        XCTAssertFalse(text("results.p2.winner").exists)
        for end in 1...6 {
            XCTAssertTrue(text("results.end.\(end)").exists, "missing end row \(end)")
        }
        XCTAssertEqual(button("results.rematch").label, "Rematch")
        XCTAssertFalse(button("results.viewLeaderboard").exists)
    }

    func testChallengerWonHeadline() {
        launch(route: "results-p2won")
        waitForLabel(text("results.headline"), "Challenger won!")
        XCTAssertEqual(text("results.p2.score").label, "30")
        XCTAssertTrue(text("results.p2.winner").exists)
        XCTAssertFalse(text("results.p1.winner").exists)
    }

    func testSuddenDeathHeadline() {
        launch(route: "results-sudden-death")
        waitForLabel(text("results.headline"), "Sudden death!")
        XCTAssertFalse(text("results.p1.winner").exists)
        XCTAssertFalse(text("results.p2.winner").exists)
    }

    func testSoloNewPersonalBest() {
        launch(route: "results-solo-newbest")
        waitForLabel(text("results.headline"), "Round complete!")
        XCTAssertEqual(text("results.p1.score").label, "18")
        XCTAssertFalse(text("results.p2.score").exists, "solo shows one column")
        XCTAssertTrue(text("results.newBest").exists)
        XCTAssertFalse(text("results.personalBest").exists)
        XCTAssertEqual(button("results.rematch").label, "Shoot again")
        XCTAssertFalse(button("results.viewLeaderboard").exists, "leaderboard link needs Game Center")
    }

    func testSoloShowsStandingPersonalBest() {
        launch(route: "results-solo-best")
        waitForLabel(text("results.personalBest"), "Personal best: 25")
        XCTAssertFalse(text("results.newBest").exists)
    }

    func testRematchStartsFreshGame() {
        launch(route: "results")
        waitFor(button("results.rematch")).tap()
        waitForRange()
        XCTAssertEqual(text("hud.end").label, "END 1/6")
        XCTAssertEqual(text("hud.shot").label, "Shot 1/5")
        XCTAssertEqual(text("hud.p1.score").label, "0")
        XCTAssertEqual(text("hud.p2.score").label, "0")
    }

    func testMainMenuReturnsToMenu() {
        launch(route: "results")
        waitFor(button("results.mainMenu")).tap()
        waitForMenu()
        XCTAssertFalse(text("results.headline").exists)
    }
}
