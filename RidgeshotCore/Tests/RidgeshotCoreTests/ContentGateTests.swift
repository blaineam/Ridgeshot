import XCTest
@testable import RidgeshotCore

/// Age gate + content filter tests. All age inputs are mocked via
/// `StaticAgeVerification` / raw booleans — no Declared Age Range API,
/// no network, no device state.
final class ContentGateTests: XCTestCase {

    private let adult = StaticAgeVerification(isAdultVerified: true)
    private let minor = StaticAgeVerification(isAdultVerified: false)

    // MARK: - AgeGatePolicy (Declared Age Range response → status)

    func testSharedLowerBound18OrAboveIsAdult() {
        XCTAssertEqual(AgeGatePolicy.status(forSharedLowerBound: 18), .adultVerified)
        XCTAssertEqual(AgeGatePolicy.status(forSharedLowerBound: 21), .adultVerified)
    }

    func testAnyOtherBracketIsNotAdult() {
        XCTAssertEqual(AgeGatePolicy.status(forSharedLowerBound: 16), .notAdult)
        XCTAssertEqual(AgeGatePolicy.status(forSharedLowerBound: 13), .notAdult)
        XCTAssertEqual(AgeGatePolicy.status(forSharedLowerBound: 0), .notAdult)
        // Open-ended-downward range ("under N") reports nil lower bound.
        XCTAssertEqual(AgeGatePolicy.status(forSharedLowerBound: nil), .notAdult)
    }

    func testDeclinedAndUnavailableAreNotAdult() {
        XCTAssertEqual(AgeGatePolicy.statusForDeclined, .notAdult)
        XCTAssertEqual(AgeGatePolicy.statusForUnavailable, .notAdult)
        XCTAssertFalse(AgeGateStatus.undetermined.isAdultVerified)
        XCTAssertFalse(AgeGateStatus.notAdult.isAdultVerified)
        XCTAssertTrue(AgeGateStatus.adultVerified.isAdultVerified)
    }

    // MARK: - Verification outcome (request → persisted status + feedback)

    /// Real determinations persist; a FAILED request is not a
    /// determination — caching a failure as "not adult" is exactly the
    /// silent-wedge bug behind the build-17 QA fail.
    func testOnlyDeterminationsArePersistable() {
        XCTAssertTrue(AgeVerificationOutcome.verifiedAdult.isDetermination)
        XCTAssertTrue(AgeVerificationOutcome.notAdult.isDetermination)
        XCTAssertTrue(AgeVerificationOutcome.declined.isDetermination)
        for failure: AgeVerificationFailure in [
            .configuration(detail: "x"), .ageRangeNotAvailable(detail: "x"),
            .unsupportedOS, .noPresenter, .other(detail: "x"),
        ] {
            XCTAssertFalse(AgeVerificationOutcome.failed(failure).isDetermination)
        }
    }

    func testOutcomeMapsOntoPersistedStatus() {
        XCTAssertEqual(AgeGatePolicy.status(for: .verifiedAdult), .adultVerified)
        XCTAssertEqual(AgeGatePolicy.status(for: .notAdult), .notAdult)
        XCTAssertEqual(AgeGatePolicy.status(for: .declined), .notAdult)
        // Failures map to .undetermined so even a caller that persists
        // one can never record a non-answer as a real "not adult".
        XCTAssertEqual(AgeGatePolicy.status(for: .failed(.noPresenter)), .undetermined)
        XCTAssertEqual(AgeGatePolicy.status(for: .failed(.configuration(detail: "no entitlement"))), .undetermined)
    }

    /// Success shows no alert (content simply appears); every other
    /// outcome gets its own distinct, actionable message.
    func testFeedbackMessagesDistinguishEveryOutcome() {
        XCTAssertNil(AgeGatePolicy.feedbackMessage(for: .verifiedAdult))

        let outcomes: [AgeVerificationOutcome] = [
            .notAdult,
            .declined,
            .failed(.ageRangeNotAvailable(detail: "raw")),
            .failed(.configuration(detail: "raw")),
            .failed(.unsupportedOS),
            .failed(.noPresenter),
            .failed(.other(detail: "raw")),
        ]
        let messages = outcomes.map { AgeGatePolicy.feedbackMessage(for: $0) }
        for message in messages {
            XCTAssertNotNil(message)
            XCTAssertFalse(message!.isEmpty)
        }
        // Each case reads differently — an entitlement/config error must
        // never present as "you declined" (the undifferentiated-failure
        // bug this matrix replaces).
        XCTAssertEqual(Set(messages.compactMap { $0 }).count, outcomes.count)
    }

    func testFeedbackMessagesAreActionablePerCase() {
        // "No age range on this Apple Account" → tells the user where to
        // add one (Settings › Personal Information › Age Range for Apps).
        XCTAssertTrue(AgeGatePolicy.feedbackMessage(
            for: .failed(.ageRangeNotAvailable(detail: "")))!.contains("Age Range for Apps"))
        // Config error (missing entitlement) → update the app / support,
        // never user-blaming.
        let config = AgeGatePolicy.feedbackMessage(for: .failed(.configuration(detail: "")))!
        XCTAssertTrue(config.contains("update the app") || config.contains("contact support"))
        // OS gate names the version that unblocks it.
        XCTAssertTrue(AgeGatePolicy.feedbackMessage(
            for: .failed(.unsupportedOS))!.contains("26.2"))
        // Decline mentions the retry path (Settings row).
        XCTAssertTrue(AgeGatePolicy.feedbackMessage(for: .declined)!.contains("Settings"))
    }

    /// The raw underlying error rides along for logging/bug reports —
    /// never shown to the user, but never dropped either.
    func testFailureDetailPreservesRawError() {
        XCTAssertEqual(AgeVerificationFailure.configuration(detail: "ent missing").detail, "ent missing")
        XCTAssertEqual(AgeVerificationFailure.ageRangeNotAvailable(detail: "svc down").detail, "svc down")
        XCTAssertEqual(AgeVerificationFailure.other(detail: "weird").detail, "weird")
        XCTAssertFalse(AgeVerificationFailure.unsupportedOS.detail.isEmpty)
        XCTAssertFalse(AgeVerificationFailure.noPresenter.detail.isEmpty)
    }

    // MARK: - Verification offer (Settings "Age Verification" row)

    /// UI policy: NO locked/disabled animal entries anywhere — the only
    /// discovery affordance is a Settings row, visible solely while the
    /// user could still verify.
    func testVerificationOfferedOnlyWhenUnverifiedAvailableAndUnpinned() {
        XCTAssertTrue(AgeGatePolicy.shouldOfferVerification(
            isAdultVerified: false, hasOverride: false, requestAvailable: true))
    }

    func testVerificationRowHiddenOnceVerified() {
        XCTAssertFalse(AgeGatePolicy.shouldOfferVerification(
            isAdultVerified: true, hasOverride: false, requestAvailable: true))
    }

    func testVerificationRowHiddenWhenOverridePinsTheGate() {
        // Screenshot/demo override (adult OR minor) pins the answer — the
        // row must not offer a live system request in that state.
        XCTAssertFalse(AgeGatePolicy.shouldOfferVerification(
            isAdultVerified: false, hasOverride: true, requestAvailable: true))
        XCTAssertFalse(AgeGatePolicy.shouldOfferVerification(
            isAdultVerified: true, hasOverride: true, requestAvailable: true))
    }

    func testVerificationRowHiddenWhenAPIUnavailable() {
        // Pre-iOS 26.2: adult content simply doesn't exist — no row.
        XCTAssertFalse(AgeGatePolicy.shouldOfferVerification(
            isAdultVerified: false, hasOverride: false, requestAvailable: false))
    }

    // MARK: - Mode / kind filtering

    func testAdultSeesAllTargetModes() {
        XCTAssertEqual(
            ContentGate.allowedTargetModes(isAdultVerified: adult.isAdultVerified),
            TargetMode.allCases
        )
    }

    func testMinorSeesZeroAnimalModesButKeepsInanimateModes() {
        let modes = ContentGate.allowedTargetModes(isAdultVerified: minor.isAdultVerified)
        XCTAssertEqual(modes, [.olympic, .steelOnly, .bottleBlast])
        XCTAssertFalse(modes.contains(where: \.containsAnimalTargets))
    }

    func testAdultSeesAllTargetKinds() {
        XCTAssertEqual(
            ContentGate.allowedTargetKinds(isAdultVerified: true),
            TargetKind.allCases
        )
    }

    func testMinorSeesZeroAnimalTargetKinds() {
        let kinds = ContentGate.allowedTargetKinds(isAdultVerified: false)
        XCTAssertFalse(kinds.contains(where: \.isAnimal))
        // Inanimate kinds (boss, steel, bottles) all survive the filter.
        XCTAssertEqual(
            kinds,
            [.olympic, .steelPlate, .bottleSmall, .bottleMedium, .bottleLarge]
        )
    }

    func testSanitizedModeCoercesAnimalsForMinorOnly() {
        XCTAssertEqual(ContentGate.sanitizedTargetMode(.animalsOnly, isAdultVerified: false), .olympic)
        XCTAssertEqual(ContentGate.sanitizedTargetMode(.olympic, isAdultVerified: false), .olympic)
        XCTAssertEqual(ContentGate.sanitizedTargetMode(.steelOnly, isAdultVerified: false), .steelOnly)
        XCTAssertEqual(ContentGate.sanitizedTargetMode(.bottleBlast, isAdultVerified: false), .bottleBlast)
        XCTAssertEqual(ContentGate.sanitizedTargetMode(.animalsOnly, isAdultVerified: true), .animalsOnly)
    }

    // MARK: - Range generation respects the gate

    func testNonAnimalModeStationsContainNoAnimalsForAnySeed() {
        let minorModes: [TargetMode] = [.olympic, .steelOnly, .bottleBlast]
        for seed: UInt64 in [1, 42, 9999, .max] {
            for format in MatchFormat.allCases {
                for mode in minorModes {
                    let match = Match(
                        format: format,
                        player1: .localGuest,
                        player2: .localChallenger,
                        targetMode: mode,
                        rangeSeed: seed
                    )
                    let stations = RangeBuilder.stations(for: match)
                    XCTAssertFalse(
                        stations.contains(where: { $0.target.isAnimal }),
                        "\(mode) match (seed \(seed), \(format)) produced an animal station"
                    )
                }
            }
        }
    }

    func testAnimalsOnlyMatchStillProducesAnimalsForAdults() {
        // Adult path unchanged: animalsOnly really does rotate animals.
        let match = Match(
            format: .classic,
            player1: .localGuest,
            player2: .localChallenger,
            targetMode: .animalsOnly,
            rangeSeed: 7
        )
        let stations = RangeBuilder.stations(for: match)
        XCTAssertTrue(stations.allSatisfy { $0.target.isAnimal })
    }

    // MARK: - Incoming match (iMessage bubble / Game Center turn) handling

    func testIncomingAnimalMatchIsNotPlayableForMinor() {
        let match = Match(
            format: .quickfire,
            player1: .localGuest,
            player2: .localChallenger,
            targetMode: .animalsOnly
        )
        XCTAssertFalse(ContentGate.isMatchPlayable(match, isAdultVerified: false))
        XCTAssertTrue(ContentGate.isMatchPlayable(match, isAdultVerified: true))
    }

    func testIncomingInanimateMatchesAreAlwaysPlayable() {
        for mode in [TargetMode.olympic, .steelOnly, .bottleBlast] {
            let match = Match(
                format: .quickfire,
                player1: .localGuest,
                player2: .localChallenger,
                targetMode: mode
            )
            XCTAssertTrue(ContentGate.isMatchPlayable(match, isAdultVerified: false))
            XCTAssertTrue(ContentGate.isMatchPlayable(match, isAdultVerified: true))
        }
    }

    /// Round-trip through the iMessage payload codec must preserve the
    /// target mode so the receiving side's gate decision sees the truth.
    func testPayloadCodecPreservesAnimalModeForGateDecision() {
        let match = Match(
            format: .classic,
            player1: .localGuest,
            player2: .localChallenger,
            targetMode: .animalsOnly
        )
        let data = try! JSONEncoder().encode(match)
        let decoded = try! JSONDecoder().decode(Match.self, from: data)
        XCTAssertTrue(decoded.containsAnimalTargets)
        XCTAssertFalse(ContentGate.isMatchPlayable(decoded, isAdultVerified: false))
    }
}
