import Foundation
import RidgeshotCore

/// Stores the most-recently-played Match in App Group shared UserDefaults
/// so the iMessage extension can pick it up on next activation and offer
/// a "Send your turn" button that inserts a fresh bubble.
///
/// **IMPORTANT — App Group setup required.** Both the main app and the
/// `RidgeshotMessages` extension must have App Group
/// `group.com.blainemiller.ridgeshot` enabled in their *Signing &
/// Capabilities* tab in Xcode AND have the same group identifier listed
/// in their respective `.entitlements` files. Without that, the
/// `UserDefaults(suiteName:)` lookup resolves to nil and the round-trip
/// silently falls back to "no-op + log".
///
/// To enable:
///   1. Open Ridgeshot.xcodeproj
///   2. Select the Ridgeshot target → Signing & Capabilities → + Capability →
///      App Groups → check `group.com.blainemiller.ridgeshot`
///   3. Repeat for the RidgeshotMessages target
///   4. Verify the .entitlements files contain
///      `com.apple.security.application-groups = [group.com.blainemiller.ridgeshot]`
///
/// The file lives in the shared `Shared/` directory and is compiled into
/// both the app and the iMessage extension so both sides use the exact
/// same key + format.
public enum IMessageMatchBridge {
    /// The App Group identifier shared between the host app and the
    /// RidgeshotMessages extension. Must match what's enabled in Xcode
    /// capabilities + listed in both .entitlements files.
    public static let appGroupID = "group.com.blainemiller.ridgeshot"
    private static let pendingKey = "ridgeshot.pendingOutgoingTurn"

    /// Resolve the shared UserDefaults suite, or nil if the App Group
    /// capability isn't enabled in the build. Logged once on miss so
    /// the user/dev sees a clear hint about wiring the capability.
    private static var shared: UserDefaults? {
        guard let defaults = UserDefaults(suiteName: appGroupID) else {
            print("[RIDGESHOT] App Group not configured — pending turns will not reach the iMessage extension.")
            return nil
        }
        return defaults
    }

    /// Persist a Match payload for the iMessage extension to pick up on
    /// next activation. Called from the host app when the local player
    /// completes their arrow in an iMessage-originated match.
    public static func savePendingTurn(_ match: Match) {
        guard let defaults = shared else { return }
        if let data = try? JSONEncoder().encode(match) {
            defaults.set(data, forKey: pendingKey)
        }
    }

    /// Read the pending Match payload (if any). Called from the iMessage
    /// extension's `willBecomeActive` so it can surface a "Send your turn"
    /// CTA instead of the default landing UI.
    public static func loadPendingTurn() -> Match? {
        guard let defaults = shared,
              let data = defaults.data(forKey: pendingKey),
              let match = try? JSONDecoder().decode(Match.self, from: data) else { return nil }
        return match
    }

    /// Clear the pending Match payload after the extension successfully
    /// sends the bubble back to the conversation.
    public static func clearPendingTurn() {
        shared?.removeObject(forKey: pendingKey)
    }

    // MARK: - Tamper-resistant per-match state

    /// Total shots recorded across BOTH players. Acts as a monotonic
    /// turn counter — every arrow released increments it by 1.
    public static func totalShots(in match: Match) -> Int {
        let p1 = match.shotsByPlayer[.one]?.count ?? 0
        let p2 = match.shotsByPlayer[.two]?.count ?? 0
        return p1 + p2
    }

    /// Key for per-match.id storage of the "highest total-shots we've
    /// seen this match at" — used to detect bubble tampering (delete +
    /// replay) which is the core anti-cheat Wise Flyer guards against.
    private static func matchProgressKey(_ matchId: UUID) -> String {
        "ridgeshot.matchProgress.\(matchId.uuidString)"
    }

    /// Key for per-match.id storage of the full Match snapshot at the
    /// highest progress we've seen. Returned to callers when an incoming
    /// bubble's progress regresses (i.e. the sender deleted bubbles and
    /// is trying to replay from an earlier state).
    private static func matchSnapshotKey(_ matchId: UUID) -> String {
        "ridgeshot.matchSnapshot.\(matchId.uuidString)"
    }

    /// Record the most-advanced state we've seen for a given match. Both
    /// the host app (after the local player completes a turn) and the
    /// extension (when validating an incoming bubble) call this so the
    /// "highest progress" record stays accurate across re-opens.
    public static func recordMatchProgress(_ match: Match) {
        guard let defaults = shared else { return }
        let progress = totalShots(in: match)
        let priorProgress = defaults.integer(forKey: matchProgressKey(match.id))
        if progress > priorProgress {
            defaults.set(progress, forKey: matchProgressKey(match.id))
            if let data = try? JSONEncoder().encode(match) {
                defaults.set(data, forKey: matchSnapshotKey(match.id))
            }
        }
    }

    /// Validate an incoming bubble's Match against the highest-progress
    /// snapshot we have stored locally. Returns the Match the caller
    /// should actually use:
    ///   * If `incoming` is at or beyond the stored progress, returns
    ///     `incoming` (legitimate forward step).
    ///   * If `incoming` regressed (i.e. progress went down), returns
    ///     the stored snapshot — that's the real latest state, and the
    ///     sender's attempt to replay from an older bubble is ignored.
    ///
    /// The second case is the Wise Flyer-style anti-cheat: if you delete
    /// your last bubble and re-open the previous one, the extension
    /// detects the regression and uses our cached newer state instead
    /// of the stale bubble payload.
    public static func resolveIncomingMatch(_ incoming: Match) -> Match {
        guard let defaults = shared else { return incoming }
        let incomingProgress = totalShots(in: incoming)
        let storedProgress = defaults.integer(forKey: matchProgressKey(incoming.id))
        if incomingProgress >= storedProgress {
            // Forward step — accept the incoming bubble.
            return incoming
        }
        if let data = defaults.data(forKey: matchSnapshotKey(incoming.id)),
           let cached = try? JSONDecoder().decode(Match.self, from: data) {
            return cached
        }
        return incoming
    }
}
