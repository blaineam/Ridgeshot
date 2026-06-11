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
