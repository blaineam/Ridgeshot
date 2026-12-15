import XCTest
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
