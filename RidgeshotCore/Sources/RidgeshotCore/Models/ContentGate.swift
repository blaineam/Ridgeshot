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
    /// True when this match's deterministic station sequence will include
    /// 3D animal targets.
    public var containsAnimalTargets: Bool { targetMode.containsAnimalTargets }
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

    /// Whether an EXISTING match (incoming iMessage bubble, Game Center
    /// turn) may be played by the local user. Existing matches can't be
    /// silently substituted — both clients derive identical stations from
    /// the shared seed + mode — so a disallowed match must be declined
    /// with a clear message instead.
    public static func isMatchPlayable(_ match: Match, isAdultVerified: Bool) -> Bool {
        isAdultVerified || !match.containsAnimalTargets
    }
}
