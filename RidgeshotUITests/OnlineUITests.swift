import XCTest

/// Game Center surfaces while signed out (UI-test mode never authenticates):
/// the online lobby and leaderboard fall back to sign-in prompts.
final class OnlineUITests: RidgeshotUITestCase {

    func testLobbySignedOutFallback() {
        launch()
        waitForMenu()
        button("menu.online").tap()
        waitForLabel(text("lobby.signIn.title"), "Sign in to Game Center")
        button("lobby.backToMenu").tap()
        waitForMenu()
    }

    func testLobbyRouteRendersFallbackDirectly() {
        launch(route: "lobby")
        waitForLabel(text("lobby.signIn.title"), "Sign in to Game Center")
    }

    func testLeaderboardSignedOutFallbackAndTryAgain() {
        launch()
        waitForMenu()
        button("menu.leaderboard").tap()
        waitForLabel(text("leaderboard.signIn.title"), "Sign in to Game Center")

        let tryAgain = button("leaderboard.tryAgain")
        tryAgain.tap()
        // Still signed out: the fallback stays, and the button re-enables.
        let enabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: tryAgain)
        XCTAssertEqual(XCTWaiter().wait(for: [enabled], timeout: uiTimeout), .completed)
        XCTAssertTrue(text("leaderboard.signIn.title").exists)

        button("leaderboard.back").tap()
        waitForMenu()
    }
}
