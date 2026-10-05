import XCTest
import RidgeshotCore
@testable import Ridgeshot

/// Scripted requester: records calls, returns a canned outcome.
final class MockAgeRangeRequester: AgeRangeRequesting, @unchecked Sendable {
    let isAvailable: Bool
    var outcome: AgeVerificationOutcome
    private(set) var calls = 0

    init(isAvailable: Bool = true, outcome: AgeVerificationOutcome = .verifiedAdult) {
        self.isAvailable = isAvailable
        self.outcome = outcome
    }

    @MainActor func requestOutcome() async -> AgeVerificationOutcome {
        calls += 1
        return outcome
    }
}

/// Base class: isolates AgeGateStore's App Group suite AND its launch-
/// argument source so neither the device state nor the test host's
/// arguments leak in.
class AgeGateIsolatedTestCase: XCTestCase {
    var store: ScratchDefaults!
    var args: ScratchDefaults!

    override func setUp() {
        super.setUp()
        store = ScratchDefaults()
        args = ScratchDefaults()
        AgeGateStore.defaultsOverride = store.defaults
        AgeGateStore.launchArgumentDefaults = args.defaults
    }

    override func tearDown() {
        AgeGateStore.defaultsOverride = nil
        AgeGateStore.launchArgumentDefaults = .standard
        store.tearDown()
        args.tearDown()
        super.tearDown()
    }
}

@MainActor
final class AgeGateServiceTests: AgeGateIsolatedTestCase {

    func testAdultVerdictPersistsAndPublishes() async {
        let mock = MockAgeRangeRequester(outcome: .verifiedAdult)
        let service = AgeGateService(requester: mock)
        XCTAssertFalse(service.isAdultVerified)
        let result = await service.requestAdultVerification()
        XCTAssertTrue(result)
        XCTAssertTrue(service.isAdultVerified)
        XCTAssertEqual(AgeGateStore.loadStatus(), .adultVerified)
        XCTAssertEqual(service.lastOutcome, .verifiedAdult)
        XCTAssertNil(service.feedbackMessage, "success needs no alert")
        // A brand-new service (next launch / the extension) sees the cache.
        XCTAssertTrue(AgeGateService(requester: MockAgeRangeRequester()).isAdultVerified)
    }

    func testUnderEighteenPersistsNotAdult() async {
        let service = AgeGateService(requester: MockAgeRangeRequester(outcome: .notAdult))
        let result = await service.requestAdultVerification()
        XCTAssertFalse(result)
        XCTAssertEqual(AgeGateStore.loadStatus(), .notAdult)
        XCTAssertEqual(service.feedbackMessage, AgeGatePolicy.feedbackMessage(for: .notAdult))
    }

    func testDeclinedPersistsNotAdult() async {
        let service = AgeGateService(requester: MockAgeRangeRequester(outcome: .declined))
        await service.requestAdultVerification()
        XCTAssertFalse(service.isAdultVerified)
        XCTAssertEqual(AgeGateStore.loadStatus(), .notAdult)
        XCTAssertNotNil(service.feedbackMessage)
    }

    func testFailurePersistsNothingAndSurfacesOutcome() async {
        let failure = AgeVerificationOutcome.failed(.ageRangeNotAvailable(detail: "x"))
        let service = AgeGateService(requester: MockAgeRangeRequester(outcome: failure))
        await service.requestAdultVerification()
        XCTAssertEqual(AgeGateStore.loadStatus(), .undetermined, "a failure must not be cached")
        XCTAssertNil(store.defaults.string(forKey: AgeGateStore.statusKey))
        XCTAssertEqual(service.lastOutcome, failure)
        XCTAssertEqual(service.feedbackMessage, AgeGatePolicy.feedbackMessage(for: failure))
    }

    func testFailureKeepsPriorDetermination() async {
        AgeGateStore.saveStatus(.notAdult)
        let mock = MockAgeRangeRequester(outcome: .failed(.other(detail: "net")))
        let service = AgeGateService(requester: mock)
        await service.requestAdultVerification()
        XCTAssertEqual(mock.calls, 1)
        XCTAssertEqual(AgeGateStore.loadStatus(), .notAdult)
        XCTAssertFalse(service.isAdultVerified)
    }

    func testRetryAfterFailureCanSucceed() async {
        let mock = MockAgeRangeRequester(outcome: .failed(.noPresenter))
        let service = AgeGateService(requester: mock)
        await service.requestAdultVerification()
        XCTAssertFalse(service.isAdultVerified)
        mock.outcome = .verifiedAdult
        await service.requestAdultVerification()
        XCTAssertTrue(service.isAdultVerified)
        XCTAssertEqual(mock.calls, 2)
    }

    func testAlreadyVerifiedShortCircuits() async {
        AgeGateStore.saveStatus(.adultVerified)
        let mock = MockAgeRangeRequester(outcome: .notAdult)
        let service = AgeGateService(requester: mock)
        let result = await service.requestAdultVerification()
        XCTAssertTrue(result)
        XCTAssertEqual(mock.calls, 0, "verified users must never be re-asked")
        XCTAssertEqual(AgeGateStore.loadStatus(), .adultVerified)
    }

    func testUnavailableRequesterIsNeverCalled() async {
        let mock = MockAgeRangeRequester(isAvailable: false, outcome: .verifiedAdult)
        let service = AgeGateService(requester: mock)
        XCTAssertFalse(service.canRequestVerification)
        let result = await service.requestAdultVerification()
        XCTAssertFalse(result)
        XCTAssertEqual(mock.calls, 0)
    }

    func testCanRequestVerificationRules() {
        XCTAssertTrue(AgeGateService(requester: MockAgeRangeRequester()).canRequestVerification)

        args.defaults.set("minor", forKey: "ridgeshotAgeGateOverride")
        XCTAssertFalse(AgeGateService(requester: MockAgeRangeRequester()).canRequestVerification,
                       "an override pins the answer — no row")
        args.defaults.removeObject(forKey: "ridgeshotAgeGateOverride")

        AgeGateStore.saveStatus(.adultVerified)
        XCTAssertFalse(AgeGateService(requester: MockAgeRangeRequester()).canRequestVerification,
                       "row disappears once verified")
    }

    func testClearLastOutcome() async {
        let service = AgeGateService(requester: MockAgeRangeRequester(outcome: .declined))
        await service.requestAdultVerification()
        XCTAssertNotNil(service.feedbackMessage)
        service.clearLastOutcome()
        XCTAssertNil(service.lastOutcome)
        XCTAssertNil(service.feedbackMessage)
    }
}

final class AgeGateStoreTests: AgeGateIsolatedTestCase {

    func testFreshInstallIsUndetermined() {
        XCTAssertEqual(AgeGateStore.loadStatus(), .undetermined)
        XCTAssertFalse(AgeGateStore.isAdultVerified)
    }

    func testRoundTripsEveryStatus() {
        for status in [AgeGateStatus.adultVerified, .notAdult, .undetermined] {
            AgeGateStore.saveStatus(status)
            XCTAssertEqual(AgeGateStore.loadStatus(), status)
            XCTAssertEqual(store.defaults.string(forKey: "ridgeshot.ageGate.status"), status.rawValue,
                           "key string is shared with the shipped extension — must not change")
        }
    }

    func testUnknownStoredValueIsUndetermined() {
        store.defaults.set("superAdult", forKey: AgeGateStore.statusKey)
        XCTAssertEqual(AgeGateStore.loadStatus(), .undetermined)
    }

    func testAdultOverrideArgument() {
        AgeGateStore.saveStatus(.notAdult)
        args.defaults.set("adult", forKey: "ridgeshotAgeGateOverride")
        XCTAssertEqual(AgeGateStore.overrideStatus, .adultVerified)
        XCTAssertEqual(AgeGateStore.loadStatus(), .adultVerified)
        XCTAssertTrue(AgeGateStore.isAdultVerified)
    }

    func testMinorOverrideBeatsScreenshotDefaultAndCache() {
        AgeGateStore.saveStatus(.adultVerified)
        args.defaults.set("minor", forKey: "ridgeshotAgeGateOverride")
        args.defaults.set("game-animals", forKey: "ridgeshotScreenshotRoute")
        XCTAssertEqual(AgeGateStore.loadStatus(), .notAdult)
    }

    func testScreenshotRoutesDefaultToAdult() {
        args.defaults.set("menu", forKey: "ridgeshotScreenshotRoute")
        XCTAssertEqual(AgeGateStore.overrideStatus, .adultVerified)
        args.defaults.removeObject(forKey: "ridgeshotScreenshotRoute")
        XCTAssertNil(AgeGateStore.overrideStatus)
        args.defaults.set("landing-take-turn", forKey: "ridgeshotIMessageScreenshotMode")
        XCTAssertEqual(AgeGateStore.overrideStatus, .adultVerified)
    }

    func testUnrecognisedOverrideValueIsIgnored() {
        args.defaults.set("maybe", forKey: "ridgeshotAgeGateOverride")
        XCTAssertNil(AgeGateStore.overrideStatus)
        XCTAssertEqual(AgeGateStore.loadStatus(), .undetermined)
    }
}
