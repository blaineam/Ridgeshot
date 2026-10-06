import Foundation
import UIKit
import RidgeshotCore

/// Deterministic launch mode for the XCUITest suites (RidgeshotUITests).
///
/// DEBUG ONLY. In Release `isActive` is a compile-time `false` and every
/// hook that consults it sits inside `#if DEBUG`, so the shipping binary
/// carries none of this. (The App Store screenshot routes —
/// `-ridgeshotScreenshotRoute` — are a separate, older mechanism and are
/// left exactly as they were.)
///
/// Activated by the `-UITestMode` launch argument. Options (all read from
/// the argument domain, never persisted):
///   * `-UITestRoute <name>` — screen to open on (see
///     `GameSession.applyUITestRoute`). Default `menu`.
///   * `-UITestAgeGate adult|minor|verifiable-adult|verifiable-minor|verifiable-declined`
///     — `adult` / `minor` seed a cached determination; the `verifiable-*`
///     values start undetermined and resolve through `UITestAgeRangeRequester`
///     (the real save / publish / UI path runs, no system sheet). Default:
///     undetermined with verification unavailable.
///   * `-UITestTutorialSeen YES|NO` — default YES (coachmarks off).
///   * `-UITestReplay YES` — keep the opponent-shot cinematic replay
///     (suppressed by default so each test controls its own timing).
///   * `-UITestKeepDefaults YES` — skip the defaults wipe (persistence tests
///     relaunch with this to read back what the previous launch saved).
///
/// What the mode does on launch: wipes the app's UserDefaults domain and the
/// App Group keys it owns (tutorial flag, target-mode pick, units, trail
/// colour, age-gate cache, pending iMessage turn, solo personal bests, the
/// rating gate counters), turns UIKit animations off, skips Game Center
/// authentication (the app always reads as signed out), silences audio, and
/// zeroes rifle sway so a press-and-release is a predictable shot.
enum UITestMode {

    #if DEBUG
    static let isActive: Bool = ProcessInfo.processInfo.arguments.contains("-UITestMode")

    private static var args: UserDefaults { .standard }

    static var route: String { args.string(forKey: "UITestRoute") ?? "menu" }

    static var ageGate: String? { args.string(forKey: "UITestAgeGate") }

    static var keepDefaults: Bool { args.bool(forKey: "UITestKeepDefaults") }

    static var tutorialSeen: Bool {
        args.object(forKey: "UITestTutorialSeen") == nil ? true : args.bool(forKey: "UITestTutorialSeen")
    }

    static var replayEnabled: Bool { args.bool(forKey: "UITestReplay") }

    /// Sway-free shot config — the same one the screenshot rig uses for
    /// its scope picture, so a held press never drifts or auto-releases.
    static let shotConfig = ShotConfig(holdToOverheld: 600, baseSwayRadiusMeters: 0, swayGrowthPerSecond: 0)

    /// Run once from `RidgeshotApp.init`, before any StateObject reads
    /// UserDefaults.
    @MainActor
    static func prepareLaunch() {
        UIView.setAnimationsEnabled(false)
        guard !keepDefaults else { return }
        if let bundleID = Bundle.main.bundleIdentifier {
            UserDefaults.standard.removePersistentDomain(forName: bundleID)
        }
        let group = SharedDefaults.resolved
        for key in group.dictionaryRepresentation().keys
        where key.hasPrefix("ridgeshot") || key == "bulletTrailColor" {
            group.removeObject(forKey: key)
        }
        IMessageMatchBridge.clearPendingTurn()
        switch ageGate {
        case "adult": AgeGateStore.saveStatus(.adultVerified)
        case "minor": AgeGateStore.saveStatus(.notAdult)
        default: break   // undetermined
        }
    }

    /// Age service backed by the stub requester — never the system
    /// Declared Age Range sheet.
    @MainActor
    static func makeAgeGateService() -> AgeGateService {
        let outcome: AgeVerificationOutcome?
        switch ageGate {
        case "verifiable-adult": outcome = .verifiedAdult
        case "verifiable-minor": outcome = .notAdult
        case "verifiable-declined": outcome = .declined
        default: outcome = nil
        }
        return AgeGateService(requester: UITestAgeRangeRequester(outcome: outcome))
    }
    #else
    static let isActive = false
    #endif
}

#if DEBUG
/// Stub `AgeRangeRequesting`: available only when a `verifiable-*` gate was
/// requested, and answers with that outcome immediately.
struct UITestAgeRangeRequester: AgeRangeRequesting {
    let outcome: AgeVerificationOutcome?

    var isAvailable: Bool { outcome != nil }

    @MainActor
    func requestOutcome() async -> AgeVerificationOutcome {
        outcome ?? .failed(.unsupportedOS)
    }
}
#endif
