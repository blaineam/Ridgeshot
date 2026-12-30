import XCTest
import MillerSuite
@testable import Ridgeshot

/// App Review 3.1.2(c): a subscription button must be followed by the trial
/// length, the price billed after it and the auto-renew and cancel wording.
/// The shared paywall writes that line from the offer the App Store gave.
final class PackBillingDisclosureTests: XCTestCase {
    private func note(_ term: SuiteShowcaseOffer.Term) -> String {
        SuiteShowcaseCopy.terms(SuiteShowcaseOffer(id: "x", name: "Player Won", displayPrice: "$49.99", price: 49.99, term: term))
    }

    func testOneTimePackHasNoSubscriptionNote() {
        XCTAssertFalse(note(.once).localizedCaseInsensitiveContains("cancel"), note(.once))
        XCTAssertFalse(note(.once).contains("free trial"), note(.once))
    }

    func testTrialNoteNamesLengthPriceAndRenewal() {
        let text = note(.yearly(trialDays: 7))
        XCTAssertTrue(text.contains("7"), text)
        XCTAssertTrue(text.contains("$49.99"), text)
        XCTAssertTrue(text.localizedCaseInsensitiveContains("cancel"), text)
    }

    func testNoTrialNoteStillStatesPriceAndRenewal() {
        let text = note(.monthly(trialDays: nil))
        XCTAssertTrue(text.contains("$49.99"), text)
        XCTAssertTrue(text.localizedCaseInsensitiveContains("cancel"), text)
        XCTAssertFalse(text.contains("free trial"), text)
    }

    func testMonthlyAndYearlyReadDifferently() {
        XCTAssertNotEqual(note(.monthly(trialDays: nil)), note(.yearly(trialDays: nil)))
    }
}

/// Ultimate Lifetime card: hidden until the store returns the one-time product; the price is only ever StoreKit's.
final class LifetimeCardTests: XCTestCase {
    private var lifetimeID: String { PackBundle.id.replacingOccurrences(of: "-", with: "_") + ".suite.ultimate.lifetime" }

    func testLifetimeIDParsesAsTheUltimateLifetime() {
        let id = SuiteProductID.parse(lifetimeID)
        XCTAssertEqual(id?.tier, .ultimate)
        XCTAssertEqual(id?.period, .lifetime)
        XCTAssertTrue(PackStore.isLifetime(lifetimeID))
    }

    func testSubscriptionsAreNotLifetime() {
        XCTAssertFalse(PackStore.isLifetime(PackBundle.id.replacingOccurrences(of: "-", with: "_") + ".suite.ultimate.yearly"))
        XCTAssertFalse(PackStore.isLifetime("not.a.suite.product"))
    }

    func testTheCardStaysHiddenUntilTheStoreReturnsTheProduct() {
        XCTAssertNil(PackStore.lifetimeOffer(in: []))
        let yearly = PackOffer(id: PackBundle.id.replacingOccurrences(of: "-", with: "_") + ".suite.ultimate.yearly",
                               displayName: "Ultimate", displayPrice: "x", billing: .init(period: .yearly, trialDays: 0))
        XCTAssertNil(PackStore.lifetimeOffer(in: [yearly]))
    }

    func testTheCardShowsTheStoresOwnPrice() {
        let life = PackOffer(id: lifetimeID, displayName: "Ultimate Lifetime", displayPrice: "STORE-PRICE")
        XCTAssertEqual(PackStore.lifetimeOffer(in: [life])?.displayPrice, "STORE-PRICE")
    }

    func testTheLifetimeNoteCarriesNoPrice() {
        XCTAssertFalse(SuiteCopy.lifetimeNote.contains("$"))
    }
}
