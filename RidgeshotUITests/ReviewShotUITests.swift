import XCTest

/// App Review screenshots of every purchase Ridgeshot sells, taken on the real paywall with the local StoreKit configuration
/// (Ridgeshot.storekit). Each one is opened with `-PaywallFocus <product id>`, so that purchase is the one selected, and the
/// attachment is named after the product id.
final class ReviewShotUITests: RidgeshotUITestCase {
    private let products = [
        "com.blainemiller.ridgeshot.pack.stocks",
        "com.blainemiller.ridgeshot.pack.tracers",
        "com.blainemiller.ridgeshot.pack.ladder",
        "com.blainemiller.ridgeshot.pack.crosswind",
        "com.blainemiller.ridgeshot.pack.steelrun",
        "com.blainemiller.ridgeshot.pack.nightfall",
        "com.blainemiller.ridgeshot.suite.playerwon.monthly",
        "com.blainemiller.ridgeshot.suite.playerwon.yearly",
        "com.blainemiller.ridgeshot.suite.ultimate.monthly",
        "com.blainemiller.ridgeshot.suite.ultimate.yearly",
        "com.blainemiller.ridgeshot.suite.ultimate.lifetime",
    ]

    func testPurchaseReviewScreenshots() {
        for id in products {
            let app = launch(age: "adult", extraArgs: ["-RidgeshotUITestFree", "1", "-PaywallFocus", id])
            waitForMenu()
            button("menu.packs").tap()
            let tile = app.descendants(matching: .any)["SuiteOffer.\(id)"]
            XCTAssertTrue(tile.waitForExistence(timeout: 40), "\(id) must be on the paywall, loaded from the StoreKit configuration")
            // The shared screen moves a bundle back to its yearly plan when offers update, so a plan is tapped, as a person would.
            if id.contains(".suite.") { tile.tap() }
            XCTAssertTrue(tile.isSelected, "\(id) must be the selected purchase")
            // App Review 3.1.2(c): what is billed, and whether it renews, stays beside the button.
            XCTAssertTrue(app.descendants(matching: .any)["SuiteRenewalLine"].exists, "\(id) has no terms line")
            Thread.sleep(forTimeInterval: 2) // the sheet and its pictures settle
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = "review-\(id)"; shot.lifetime = .keepAlways; add(shot)
            app.terminate()
        }
    }
}
