import XCTest

/// The live range: HUD, firing a shot, and every post-shot overlay
/// (pass-and-play handoff, opponent replay, end summary, online waiting,
/// iMessage return), plus deep-link entry and the age-gated deep link.
final class GameplayUITests: RidgeshotUITestCase {

    func testSoloShotAdvancesShotCounter() {
        launch(route: "game-solo")
        waitForRange()
        XCTAssertEqual(text("hud.end").label, "END 1/3")
        XCTAssertEqual(text("hud.shot").label, "Shot 1/3")
        XCTAssertEqual(text("hud.p1.score").label, "0")
        XCTAssertTrue(text("hud.station.distance").label.hasSuffix(" yd"))
        XCTAssertFalse(text("hud.station.target").label.isEmpty)
        XCTAssertEqual(text("hud.wind.unit").label, "mph")

        fireShot()
        waitForLabel(text("hud.shot"), "Shot 2/3", timeout: sceneTimeout)
        XCTAssertGreaterThanOrEqual(intValue(text("hud.p1.score")), 0)
        waitForLabel(text("game.aimIndicator"), "Press and hold to aim", timeout: sceneTimeout)
    }

    func testPassAndPlayHandsOffToChallenger() {
        launch(route: "game-pass")
        waitForRange()
        fireShot()

        waitForLabel(text("handoff.player"), "Challenger", timeout: sceneTimeout)
        button("handoff.ready").tap()
        waitForAbsence(text("handoff.player"))
        waitForRange()
        // Shot 1 isn't finished until both shooters have taken it.
        XCTAssertEqual(text("hud.shot").label, "Shot 1/5")
        XCTAssertEqual(text("hud.p2.score").label, "0")
        XCTAssertFalse(text("game.replayBanner").exists, "replay is off unless a test opts in")
    }

    /// With the cinematic on, Challenger first watches You's shot play
    /// back (controls locked — the replay is ~2 s, too short to sample its
    /// banner reliably), then gets live controls: their own shot lands and
    /// hands back to You.
    func testOpponentReplayThenControlsReturn() {
        launch(route: "game-pass", replay: true)
        waitForRange()
        fireShot()
        waitFor(button("handoff.ready"), timeout: sceneTimeout).tap()

        waitForAbsence(text("game.replayBanner"), timeout: sceneTimeout)
        waitForLabel(text("game.aimIndicator"), "Press and hold to aim", timeout: sceneTimeout)
        XCTAssertTrue(text("game.aimIndicator").isHittable)
        fireShot()
        waitForLabel(text("handoff.player"), "You", timeout: sceneTimeout)
        button("handoff.ready").tap()
        waitForAbsence(text("handoff.player"))
        waitForLabel(text("hud.shot"), "Shot 2/5", timeout: sceneTimeout)
    }

    func testClosingAnEndShowsSummaryThenNextEnd() {
        launch(route: "end-boundary")
        waitForRange()
        XCTAssertEqual(text("hud.p1.score").label, "15")
        XCTAssertEqual(text("hud.p2.score").label, "8")
        fireShot()

        waitForLabel(text("endSummary.title"), "End 1 complete", timeout: sceneTimeout)
        XCTAssertEqual(text("endSummary.p1").label, "15")
        XCTAssertGreaterThanOrEqual(intValue(text("endSummary.p2")), 8)
        button("endSummary.next").tap()

        // Pass-and-play: the summary hands straight to the next shooter.
        waitForLabel(text("handoff.player"), "You")
        button("handoff.ready").tap()
        waitForRange()
        XCTAssertEqual(text("hud.end").label, "END 2/6")
        XCTAssertEqual(text("hud.shot").label, "Shot 1/5")
    }

    func testSoloFinalShotRoutesToResultsWithNewBest() {
        launch(route: "solo-last-shot")
        waitForRange()
        XCTAssertEqual(text("hud.end").label, "END 3/3")
        XCTAssertEqual(text("hud.shot").label, "Shot 3/3")
        fireShot()

        waitForLabel(text("results.headline"), "Round complete!", timeout: sceneTimeout)
        XCTAssertTrue(text("results.newBest").exists)
        XCTAssertGreaterThanOrEqual(intValue(text("results.p1.score")), 16)
    }

    func testCloseButtonReturnsToMenu() {
        launch(route: "game-solo")
        waitForRange()
        button("game.close").tap()
        waitForMenu()
        XCTAssertEqual(text("menu.title").label, "RIDGESHOT")
    }

    func testOnlineWaitingOverlayAndBackToMenu() {
        launch(route: "online-waiting")
        waitForLabel(text("waiting.opponent"), "Robin", timeout: sceneTimeout)
        XCTAssertTrue(app.staticTexts["WAITING FOR OPPONENT"].exists)
        let aim = text("game.aimIndicator")
        XCTAssertFalse(aim.exists && aim.isHittable, "controls are locked on the opponent's turn")
        button("waiting.backToMenu").tap()
        waitForMenu()
    }

    func testIMessageTurnShowsReturnOverlay() {
        launch(route: "imessage-turn")
        waitForRange()
        XCTAssertEqual(text("hud.p1.name").label, "Alex")
        fireShot()

        waitFor(text("imessageReturn.title"), timeout: sceneTimeout)
        XCTAssertEqual(text("imessageReturn.title").label, "TURN COMPLETE")
        // Never tapped: it hands off to the Messages app.
        XCTAssertTrue(button("imessageReturn.openMessages").isHittable)
    }

    func testDeepLinkEntersIMessageMatch() {
        launch(route: "deeplink-imessage")
        waitForRange()
        XCTAssertEqual(text("hud.p1.name").label, "Alex")
        XCTAssertEqual(text("hud.p2.name").label, "Sam")
        XCTAssertEqual(text("hud.end").label, "END 1/3")
    }

    func testAnimalDeepLinkIsBlockedForMinor() {
        launch(route: "deeplink-animals", age: "minor")
        let alert = waitFor(app.alerts["3D Animals match"])
        XCTAssertFalse(alert.buttons["Verify Age"].exists, "verification unavailable → decline only")
        alert.buttons["Not Now"].tap()
        waitForAbsence(app.alerts["3D Animals match"])
        waitForMenu()
        XCTAssertFalse(text("hud.end").exists)
    }

    func testAnimalDeepLinkVerifyAgeEntersMatch() {
        launch(route: "deeplink-animals", age: "verifiable-adult")
        let alert = waitFor(app.alerts["3D Animals match"])
        alert.buttons["Verify Age"].tap()
        waitForRange()
        XCTAssertEqual(text("hud.p1.name").label, "Alex")
    }
}
