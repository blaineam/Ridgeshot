import Foundation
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
    /// Run the request and map the outcome onto a gate status. MainActor:
    /// the system sheet is presented on a view controller.
    @MainActor func requestStatus() async -> AgeGateStatus
}

/// Production requester backed by the Declared Age Range API.
///
/// Availability note: the DeclaredAgeRange framework ships with the 26 SDK
/// (auto-weak-linked below our iOS 17 deployment target), but per Apple's
/// guidance the request is only dependable for ALL account types from
/// iOS 26.2 — before that only child accounts have a declared range — so
/// we gate on 26.2 and treat everything earlier as "not adult".
struct SystemAgeRangeRequester: AgeRangeRequesting {

    var isAvailable: Bool {
        if #available(iOS 26.2, *) { return true }
        return false
    }

    @MainActor
    func requestStatus() async -> AgeGateStatus {
        guard #available(iOS 26.2, *) else {
            return AgeGatePolicy.statusForUnavailable
        }
        guard let presenter = Self.topMostViewController() else {
            return AgeGatePolicy.statusForUnavailable
        }
        do {
            let response = try await AgeRangeService.shared.requestAgeRange(
                ageGates: AgeGatePolicy.adultAgeThreshold,
                in: presenter
            )
            switch response {
            case .declinedSharing:
                return AgeGatePolicy.statusForDeclined
            case .sharing(let range):
                return AgeGatePolicy.status(forSharedLowerBound: range.lowerBound)
            @unknown default:
                return AgeGatePolicy.statusForUnavailable
            }
        } catch {
            // notAvailable / invalidRequest / anything else → not adult.
            return AgeGatePolicy.statusForUnavailable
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

    private let requester: AgeRangeRequesting

    init(requester: AgeRangeRequesting = SystemAgeRangeRequester()) {
        self.requester = requester
        self.isAdultVerified = AgeGateStore.isAdultVerified
    }

    /// Whether showing an "unlock 3D animal targets" affordance makes
    /// sense: not already verified, no screenshot override pinning the
    /// answer, and the OS can run the request.
    var canRequestVerification: Bool {
        !isAdultVerified && AgeGateStore.overrideStatus == nil && requester.isAvailable
    }

    /// Run the system age-range request (user-triggered — e.g. tapping the
    /// locked 3D Animals chip), persist the outcome per Apple's caching
    /// guidance, and publish the new state. Returns the new adult flag.
    @discardableResult
    func requestAdultVerification() async -> Bool {
        if isAdultVerified { return true }
        guard canRequestVerification else { return isAdultVerified }
        let status = await requester.requestStatus()
        AgeGateStore.saveStatus(status)
        isAdultVerified = AgeGateStore.isAdultVerified
        return isAdultVerified
    }
}
