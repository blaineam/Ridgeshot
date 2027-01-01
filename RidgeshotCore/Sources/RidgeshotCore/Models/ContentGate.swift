import Foundation

// MARK: - Age verification abstraction

/// Cached result of an age-bracket check. Persisted (App Group defaults)
/// so the main app and the iMessage extension agree on what content the
/// local user may see without each having to re-run the system request.
public enum AgeGateStatus: String, Codable, Sendable {
    /// The Declared Age Range API confirmed an 18+ bracket.
    case adultVerified
    /// The API returned a sub-18 bracket, the user declined sharing, or
    /// the request failed. Treated identically: no adult content.
    case notAdult
    /// No determination has ever been made (fresh install, pre-iOS 26.2
    /// OS, or the API is unavailable). Treated as NOT adult.
    case undetermined

    public var isAdultVerified: Bool { self == .adultVerified }
}

/// Anything that can answer "is the local user verified 18+". The app's
/// production implementation wraps the Declared Age Range API; tests and
/// screenshot/demo mode inject `StaticAgeVerification`.
public protocol AgeVerificationProviding: Sendable {
    var isAdultVerified: Bool { get }
}

/// Fixed-answer provider for tests, previews, and screenshot/demo mode.
public struct StaticAgeVerification: AgeVerificationProviding {
    public let isAdultVerified: Bool
    public init(isAdultVerified: Bool) {
        self.isAdultVerified = isAdultVerified
    }
}

/// Why a user-triggered Declared Age Range request produced no shared
/// range. Mirrors the app-side mapping of `AgeRangeService.Error` (plus
/// local preconditions) without importing DeclaredAgeRange, so the
/// classification — and the user-facing copy below — is unit-testable
/// on any platform. The associated `detail` carries the raw
/// `localizedDescription` for logging; it is never shown to the user.
public enum AgeVerificationFailure: Equatable, Sendable {
    /// `AgeRangeService.Error.invalidRequest` — the app build is
    /// misconfigured (missing `com.apple.developer.declared-age-range`
    /// entitlement, malformed age gates, …). Actionable for support,
    /// not the user.
    case configuration(detail: String)
    /// `AgeRangeService.Error.notAvailable` — the system has no age
    /// range to share for this Apple Account right now. The user can
    /// add one in Settings.
    case ageRangeNotAvailable(detail: String)
    /// The OS predates the Declared Age Range API window we support
    /// (iOS 26.2). Normally unreachable — the entry points are hidden —
    /// kept so a failure can never be misreported as something else.
    case unsupportedOS
    /// No view controller was available to present the system sheet.
    case noPresenter
    /// Any error outside the documented `AgeRangeService.Error` cases.
    case other(detail: String)

    /// Raw underlying description, for os_log / bug reports.
    public var detail: String {
        switch self {
        case .configuration(let d), .ageRangeNotAvailable(let d), .other(let d):
            return d
        case .unsupportedOS:
            return "OS below iOS 26.2"
        case .noPresenter:
            return "no presenting view controller"
        }
    }
}

/// Outcome of one user-triggered age-verification request. Unlike the
/// persisted `AgeGateStatus`, this distinguishes "the user declined /
/// is under 18" (a real determination, cached) from "the request never
/// completed" (a failure, NOT cached — the user may retry).
public enum AgeVerificationOutcome: Equatable, Sendable {
    /// The system confirmed an 18+ bracket.
    case verifiedAdult
    /// The system shared a sub-18 bracket.
    case notAdult
    /// The user declined to share their age range.
    case declined
    /// The request did not complete — nothing was determined.
    case failed(AgeVerificationFailure)

    /// True when the request produced a real determination that should
    /// be persisted per Apple's caching guidance. Failures are NOT
    /// determinations: caching them would wedge the gate on a transient
    /// or config error.
    public var isDetermination: Bool {
        if case .failed = self { return false }
        return true
    }
}

/// Pure policy mapping from a Declared Age Range response onto an
/// `AgeGateStatus`. Lives in RidgeshotCore (no DeclaredAgeRange import) so
/// the mapping is unit-testable on any platform.
public enum AgeGatePolicy {
    /// Minimum declared lower bound for hunting-style (3D animal) content.
    public static let adultAgeThreshold = 18

    /// Map a shared age range onto a gate status. `lowerBound` is the
    /// range's lower bound as reported by the system (nil when the range
    /// is open-ended downward, i.e. "under N" — never adult).
    public static func status(forSharedLowerBound lowerBound: Int?) -> AgeGateStatus {
        guard let lowerBound, lowerBound >= adultAgeThreshold else { return .notAdult }
        return .adultVerified
    }

    /// Status when the user declined to share their age range.
    public static var statusForDeclined: AgeGateStatus { .notAdult }

    /// Status when the request failed or the API is unavailable.
    public static var statusForUnavailable: AgeGateStatus { .notAdult }

    /// Map a request outcome onto the status to PERSIST. Only call for
    /// determinations (`outcome.isDetermination`); a failed request maps
    /// to `.undetermined` so callers that do persist it never record a
    /// non-answer as "not adult".
    public static func status(for outcome: AgeVerificationOutcome) -> AgeGateStatus {
        switch outcome {
        case .verifiedAdult:        return .adultVerified
        case .notAdult, .declined:  return .notAdult
        case .failed:               return .undetermined
        }
    }

    /// User-facing feedback for a completed verification attempt — the
    /// alert body shown by the Settings row / blocked-match flow. `nil`
    /// for success (the gated content simply appears; no alert needed).
    /// Each case is actionable and distinguishes WHY nothing unlocked.
    public static func feedbackMessage(for outcome: AgeVerificationOutcome) -> String? {
        switch outcome {
        case .verifiedAdult:
            return nil
        case .notAdult:
            return String(localized: "Your declared age range is under 18, so 18+ target styles stay hidden on this device.", bundle: .module)
        case .declined:
            return String(localized: "You chose not to share your age range, so 18+ target styles stay hidden. You can verify any time from Settings.", bundle: .module)
        case .failed(.ageRangeNotAvailable):
            return String(localized: "Your Apple Account doesn't have an age range available to share yet. Add one in Settings › [your name] › Personal Information › Age Range for Apps, then try again.", bundle: .module)
        case .failed(.configuration):
            return String(localized: "Apple's age check couldn't run because this copy of the app is missing its age-verification configuration. Please update the app — if that doesn't help, contact support.", bundle: .module)
        case .failed(.unsupportedOS):
            return String(localized: "Apple's age check needs iOS 26.2 or later. Update iOS, then try again from Settings.", bundle: .module)
        case .failed(.noPresenter):
            return String(localized: "The age check couldn't be shown. Close any open dialogs and try again from Settings.", bundle: .module)
        case .failed(.other):
            return String(localized: "Apple's age check didn't finish. Check your connection and try again from Settings.", bundle: .module)
        }
    }

    /// Whether the app should OFFER an age-verification entry point.
    ///
    /// UI policy: age-inappropriate content is HIDDEN entirely for
    /// non-verified users — pickers and composers never render a locked
    /// or disabled animal-targets entry. The single discovery path for
    /// adults is a Settings row, and this is its visibility rule: show
    /// it only when the user is not already verified, no screenshot/demo
    /// override pins the answer, and the OS can actually run the
    /// Declared Age Range request. Once verified the row disappears and
    /// the gated modes simply appear in the pickers.
    public static func shouldOfferVerification(
        isAdultVerified: Bool,
        hasOverride: Bool,
        requestAvailable: Bool
    ) -> Bool {
        !isAdultVerified && !hasOverride && requestAvailable
    }
}

// MARK: - Content classification

// Note: `TargetKind.isAnimal` (Target.swift) classifies individual target
// kinds; ContentGate builds on it. Steel plates, bottles, and the Olympic
// boss are inanimate and never gated.

extension TargetMode {
    /// True when matches in this mode put living-creature (hunting-style)
    /// targets on the range.
    public var containsAnimalTargets: Bool {
        switch self {
        case .olympic, .steelOnly, .bottleBlast: return false
        case .animalsOnly:                       return true
        }
    }
}

extension Match {
    /// True when this match's deterministic station sequence includes 3D
    /// animal targets. A known range builds its own stations, so it decides
    /// and the mode counts only without one.
    var seedsAnimalTargets: Bool {
        if let range = RangeCatalog.definition(slug: rangePack) { return range.containsAnimalTargets }
        return targetMode.containsAnimalTargets
    }

    /// True when playing or replaying this match can show a 3D animal target:
    /// one of its own stations, or the station of a shot already recorded
    /// (the opponent-shot replay renders each shot's own station).
    public var containsAnimalTargets: Bool {
        seedsAnimalTargets
            || shotsByPlayer.values.contains { $0.contains { $0.station.target.isAnimal } }
    }
}

// MARK: - Content gate

/// Central filter for age-gated content. Every surface that offers or
/// consumes animal/hunting targets routes through these helpers so the
/// rule lives in exactly one place: NOT adult-verified ⇒ animal targets
/// don't exist. (Olympic / Steel Plates / Bottle Blast are unaffected.)
public enum ContentGate {

    /// Target modes the local user may pick (menus, iMessage composer).
    public static func allowedTargetModes(isAdultVerified: Bool) -> [TargetMode] {
        TargetMode.allCases.filter { isAdultVerified || !$0.containsAnimalTargets }
    }

    /// Target kinds the local user may ever be shown.
    public static func allowedTargetKinds(isAdultVerified: Bool) -> [TargetKind] {
        TargetKind.allCases.filter { isAdultVerified || !$0.isAnimal }
    }

    /// Coerce a requested mode to one the local user may use. Used when
    /// seeding NEW matches (local, Game Center, iMessage create/rematch):
    /// a non-verified user always seeds Olympic in place of 3D Animals.
    public static func sanitizedTargetMode(_ mode: TargetMode, isAdultVerified: Bool) -> TargetMode {
        (mode.containsAnimalTargets && !isAdultVerified) ? .olympic : mode
    }

    /// Coerce a requested range pack to one the local user may start: a range
    /// with animal targets would need adult verification (none ships today).
    public static func sanitizedRange(_ pack: PackID?, isAdultVerified: Bool) -> PackID? {
        guard let pack else { return nil }
        return (pack.containsAnimalTargets && !isAdultVerified) ? nil : pack
    }

    /// Range packs the local user may ever be shown.
    public static func allowedRangePacks(isAdultVerified: Bool) -> [PackID] {
        PackID.rangePacks.filter { isAdultVerified || !$0.containsAnimalTargets }
    }

    /// Whether an EXISTING match (incoming iMessage bubble, Game Center
    /// turn) may be played by the local user. Existing matches can't be
    /// silently substituted — both clients derive identical stations from
    /// the shared seed + mode — so a disallowed match must be declined
    /// with a clear message instead.
    public static func isMatchPlayable(_ match: Match, isAdultVerified: Bool) -> Bool {
        isAdultVerified || !match.containsAnimalTargets
    }
}
