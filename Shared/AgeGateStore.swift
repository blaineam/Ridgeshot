import Foundation
import RidgeshotCore

/// Persisted age-gate status, shared between the main app and the iMessage
/// extension through the App Group so a verification performed in the app
/// immediately unlocks (or keeps locked) the extension's content too.
///
/// Only the MAIN APP can change the status — it owns the Declared Age Range
/// request flow (the system sheet needs a full app context). The extension
/// is a read-only consumer: no cached adult verification ⇒ no animal targets
/// in the bubble UI either.
///
/// Per Apple's Declared Age Range guidance the response is cached rather
/// than re-requested on every launch; the user re-triggers the request from
/// the target picker's unlock affordance if they need to.
public enum AgeGateStore {

    static let statusKey = "ridgeshot.ageGate.status"

    /// Screenshot/demo override. The capture scripts launch with
    /// `-ridgeshotAgeGateOverride adult` (or `minor`) to pin the gate without
    /// touching real device state. When a screenshot route is active and no
    /// explicit override is given we default to ADULT so the existing App
    /// Store scenes (which show the 3D Animals picker chip and the
    /// `game-animals` route) keep capturing unchanged.
    static var overrideStatus: AgeGateStatus? {
        let defaults = launchArgumentDefaults
        switch defaults.string(forKey: "ridgeshotAgeGateOverride") {
        case "adult": return .adultVerified
        case "minor": return .notAdult
        default: break
        }
        if defaults.string(forKey: "ridgeshotScreenshotRoute") != nil ||
           defaults.string(forKey: "ridgeshotIMessageScreenshotMode") != nil {
            return .adultVerified
        }
        return nil
    }

    private static var defaults: UserDefaults {
        if let defaultsOverride { return defaultsOverride }
        return UserDefaults(suiteName: IMessageMatchBridge.appGroupID) ?? .standard
    }

    /// Test seam: replaces the App Group suite the status persists in.
    /// Nil in production.
    static var defaultsOverride: UserDefaults?

    /// Test seam: where the screenshot/demo launch arguments are read
    /// from (`-ridgeshotAgeGateOverride`, `-ridgeshotScreenshotRoute`, …).
    /// `.standard` (which carries the argument domain) in production.
    static var launchArgumentDefaults: UserDefaults = .standard

    /// Last persisted gate status. `.undetermined` until the main app has
    /// completed a Declared Age Range request at least once.
    public static func loadStatus() -> AgeGateStatus {
        if let override = overrideStatus { return override }
        guard let raw = defaults.string(forKey: statusKey),
              let status = AgeGateStatus(rawValue: raw) else {
            return .undetermined
        }
        return status
    }

    public static func saveStatus(_ status: AgeGateStatus) {
        defaults.set(status.rawValue, forKey: statusKey)
    }

    /// The single question every content surface asks. Anything other than
    /// a cached, verified 18+ bracket — including "never asked", "declined",
    /// and "API unavailable on this OS" — means NOT adult.
    public static var isAdultVerified: Bool {
        loadStatus().isAdultVerified
    }
}
