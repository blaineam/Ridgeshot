import XCTest

/// App Review screenshot of the Ultimate Lifetime purchase: the real pack sheet against the local StoreKit configuration
/// (the RidgeshotReview scheme loads Ridgeshot.storekit; Tools/review-shot/run-pack-review-shot.sh adds the suite products at run time).
/// Scrolls until the lifetime card is fully on screen and saves a PNG to REVIEW_SHOT_OUT.
final class RidgeshotReviewShotUITests: RidgeshotUITestCase {
    func testUltimateLifetimeReviewScreenshot() throws {
        let out = try XCTUnwrap(ProcessInfo.processInfo.environment["REVIEW_SHOT_OUT"], "REVIEW_SHOT_OUT not set")
        launch(extraArgs: ["-RidgeshotUITestFree", "1"])
        waitForMenu()
        button("menu.packs").tap()
        waitFor(text("PackTitle"))
        let card = app.descendants(matching: .any)["PackLifetimeCard"]
        XCTAssertTrue(card.waitForExistence(timeout: 60), "the lifetime card must load from the StoreKit configuration")
        let screen = app.windows.firstMatch.frame
        var swipes = 0
        while !(card.isHittable && card.frame.minY > screen.height * 0.15 && card.frame.maxY < screen.height * 0.92) && swipes < 12 { app.swipeUp(velocity: .slow); swipes += 1 }
        sleep(2)
        XCTAssertTrue(card.isHittable)
        try XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: out))
        app.terminate()
    }
}
