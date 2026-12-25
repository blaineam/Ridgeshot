import XCTest
import MillerSuite
@testable import Ridgeshot

/// App Review 3.1.2(c): a subscription button must be followed by the trial
/// length, the price billed after it and the auto-renew and cancel wording.
/// Every number comes from StoreKit, so these tests feed in fake offers.
final class PackBillingDisclosureTests: XCTestCase {
    private func offer(_ billing: PackOffer.Billing?) -> PackOffer {
        PackOffer(id: "x", displayName: "Player Won", displayPrice: "$49.99", billing: billing)
    }

    func testOneTimePackHasNoSubscriptionNote() {
        XCTAssertNil(PackSheet.billingDisclosure(offer(nil)))
    }

    func testTrialNoteNamesLengthPriceAndRenewal() throws {
        let note = try XCTUnwrap(PackSheet.billingDisclosure(offer(.init(period: .yearly, trialDays: 7))))
        XCTAssertTrue(note.contains("7"), note)
        XCTAssertTrue(note.contains("$49.99"), note)
        XCTAssertTrue(note.localizedCaseInsensitiveContains("cancel"), note)
    }

    func testNoTrialNoteStillStatesPriceAndRenewal() throws {
        let note = try XCTUnwrap(PackSheet.billingDisclosure(offer(.init(period: .monthly, trialDays: 0))))
        XCTAssertTrue(note.contains("$49.99"), note)
        XCTAssertTrue(note.localizedCaseInsensitiveContains("cancel"), note)
        XCTAssertFalse(note.contains("free trial"), note)
    }

    func testMonthlyAndYearlyReadDifferently() throws {
        let m = try XCTUnwrap(PackSheet.billingDisclosure(offer(.init(period: .monthly, trialDays: 0))))
        let y = try XCTUnwrap(PackSheet.billingDisclosure(offer(.init(period: .yearly, trialDays: 0))))
        XCTAssertNotEqual(m, y)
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
