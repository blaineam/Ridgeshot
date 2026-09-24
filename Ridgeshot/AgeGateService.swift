import Foundation
import OSLog
import UIKit
import DeclaredAgeRange
import RidgeshotCore

/// Abstraction over the system age-range request so the service is
/// mock-injectable for tests, previews, and screenshot/demo runs.
protocol AgeRangeRequesting: Sendable {
    /// True when the OS can actually run a Declared Age Range request
    /// (iOS 26.2+). Drives whether any "unlock" affordance is shown at
    /// all — on older OSes adult content simply doesn't exist.
    var isAvailable: Bool { get }
    /// Run the request and report what happened. MainActor: the system
    /// sheet is presented on a view controller. Returns a full outcome
    /// (not just a status) so failures stay distinguishable from real
    /// determinations — entitlement/config errors, "no age range on
    /// this Apple Account", declines, and sub-18 brackets each surface
    /// their own actionable message instead of a silent no-op.
    @MainActor func requestOutcome() async -> AgeVerificationOutcome
}

/// Production requester backed by the Declared Age Range API.
///
/// Availability note: the DeclaredAgeRange framework ships with the 26 SDK
/// (auto-weak-linked below our iOS 17 deployment target), but per Apple's
/// guidance the request is only dependable for ALL account types from
/// iOS 26.2 — before that only child accounts have a declared range — so
/// we gate on 26.2 and treat everything earlier as "not adult".
struct SystemAgeRangeRequester: AgeRangeRequesting {

    private static let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "Ridgeshot",
        category: "AgeGate"
    )

    var isAvailable: Bool {
        if #available(iOS 26.2, *) { return true }
        return false
    }

    @MainActor
    func requestOutcome() async -> AgeVerificationOutcome {
        guard #available(iOS 26.2, *) else {
            return .failed(.unsupportedOS)
        }
        guard let presenter = Self.topMostViewController() else {
            Self.logger.error("Age range request aborted: no presenting view controller")
            return .failed(.noPresenter)
        }
        do {
            let response = try await AgeRangeService.shared.requestAgeRange(
                ageGates: AgeGatePolicy.adultAgeThreshold,
                in: presenter
            )
            switch response {
            case .declinedSharing:
                return .declined
            case .sharing(let range):
                let status = AgeGatePolicy.status(forSharedLowerBound: range.lowerBound)
                return status.isAdultVerified ? .verifiedAdult : .notAdult
            @unknown default:
                Self.logger.error("Age range request returned unrecognized response")
                return .failed(.other(detail: "unrecognized AgeRangeService response"))
            }
        } catch let error as AgeRangeService.Error {
            // Log the RAW error — the user-facing copy is intentionally
            // generic, so the console is the place the real cause lives.
            Self.logger.error("Age range request failed: \(String(describing: error), privacy: .public) — \(error.localizedDescription, privacy: .public)")
            // `if case` rather than `switch`: the iOS 27 SDK adds cases
            // (.invalidAccount, .declinedOnboarding, .network) and treats the
            // enum as exhaustive there, while the iOS 26 SDK doesn't know
            // them. Everything else lands on the generic "didn't finish"
            // copy, as `@unknown default` did before.
            if case .invalidRequest = error {
                // Misconfigured build: missing declared-age-range
                // entitlement, bad age gates, …
                return .failed(.configuration(detail: error.localizedDescription))
            }
            if case .notAvailable = error {
                // This Apple Account has no age range to share (or the
                // service can't provide one right now).
                return .failed(.ageRangeNotAvailable(detail: error.localizedDescription))
            }
            return .failed(.other(detail: error.localizedDescription))
        } catch {
            Self.logger.error("Age range request failed: \(String(describing: error), privacy: .public)")
            return .failed(.other(detail: error.localizedDescription))
        }
    }

    @MainActor
    private static func topMostViewController() -> UIViewController? {
        guard var top = UIApplication.shared.firstKeyWindow?.rootViewController else {
            return nil
        }
        while let presented = top.presentedViewController {
            top = presented
        }
        return top
    }
}

/// Observable age gate. Loads the cached status at init (App Group store,
/// override-aware for screenshot/demo mode) and exposes a user-triggered
/// verification flow. The published `isAdultVerified` flag is what every
/// content surface in the main app filters on.
@MainActor
final class AgeGateService: ObservableObject {

    @Published private(set) var isAdultVerified: Bool

    /// Outcome of the most recent user-triggered verification request,
    /// cleared once the UI has shown it. Drives the post-request alert
    /// (Settings row / blocked-match flow) so a failure is never silent:
    /// config errors, "no age range on this Apple Account", declines,
    /// and sub-18 brackets each get their own actionable message via
    /// `AgeGatePolicy.feedbackMessage(for:)`.
    @Published private(set) var lastOutcome: AgeVerificationOutcome?

    private let requester: AgeRangeRequesting

    init(requester: AgeRangeRequesting = SystemAgeRangeRequester()) {
        self.requester = requester
        self.isAdultVerified = AgeGateStore.isAdultVerified
    }

    /// Whether the Settings "Age Verification" row should be offered:
    /// not already verified, no screenshot override pinning the answer,
    /// and the OS can run the request. (UI policy lives in
    /// `AgeGatePolicy.shouldOfferVerification` — gated content is hidden
    /// entirely, never rendered as a locked entry; this row is the only
    /// discovery affordance and it disappears once verified.)
    var canRequestVerification: Bool {
        AgeGatePolicy.shouldOfferVerification(
            isAdultVerified: isAdultVerified,
            hasOverride: AgeGateStore.overrideStatus != nil,
            requestAvailable: requester.isAvailable
        )
    }

    /// Run the system age-range request (user-triggered — the Settings
    /// "Age Verification" row or the blocked-incoming-match alert),
    /// persist the outcome per Apple's caching guidance, and publish the
    /// new state. Returns the new adult flag.
    @discardableResult
    func requestAdultVerification() async -> Bool {
        if isAdultVerified { return true }
        guard canRequestVerification else { return isAdultVerified }
        let outcome = await requester.requestOutcome()
        // Persist real determinations only (Apple's caching guidance).
        // A FAILED request determines nothing — keep the prior cached
        // status so a transient/config error can't wedge the gate.
        if outcome.isDetermination {
            AgeGateStore.saveStatus(AgeGatePolicy.status(for: outcome))
            isAdultVerified = AgeGateStore.isAdultVerified
        }
        lastOutcome = outcome
        return isAdultVerified
    }

    /// User-facing message for the most recent request, or nil when the
    /// request succeeded (content simply appears) or none is pending.
    var feedbackMessage: String? {
        guard let lastOutcome else { return nil }
        return AgeGatePolicy.feedbackMessage(for: lastOutcome)
    }

    /// Called by the presenting alert's dismissal so the same outcome
    /// isn't re-presented.
    func clearLastOutcome() {
        lastOutcome = nil
    }
}
