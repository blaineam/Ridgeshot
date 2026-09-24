import Foundation
import RidgeshotCore

/// Screenshot-only stub system for the RidgeshotMessages iMessage extension.
///
/// The 4-frame App Store iMessage screenshot set is hard to capture by
/// hand — landing, expanded gameplay, in-progress bubble, and game-over
/// bubble all sit in different parts of the iMessage flow, and you only
/// have seconds in each before the timer fires. This file lets the
/// capture script *force* the extension into a known visual state so the
/// shot is deterministic.
///
/// Activation: the capture script writes a string to the extension's
/// own UserDefaults domain via `xcrun simctl spawn <udid> defaults write
/// com.blainemiller.ridgeshot.messages ridgeshotIMessageScreenshotMode <mode>`.
/// The extension reads that key on every `willBecomeActive` and short-
/// circuits to the matching pre-baked state. When the key is absent the
/// extension behaves exactly as it does in production — there is zero
/// runtime cost when not in screenshot mode.
///
/// Modes:
///   * `landingTakeTurn` — present the landing UI with a synthetic
///     in-progress match so the "Take my turn" CTA is visible.
///   * `expandedGameplay` — open the in-bubble SceneKit game with a
///     synthetic match and immediately trigger a draw so the sight
///     reticle is on bullseye and the target is centered.
///   * `inProgressBubble` — insert a synthetic in-progress MSMessage
///     into the conversation + drop to compact so the bubble shows in
///     the thread.
///   * `gameOverBubble` — insert a synthetic completed-match (🏆
///     game-over bubble) into the conversation + drop to compact so the
///     finished-game bubble shows in the thread.
///   * `newChallenge` — the landing UI with no match: the composer a
///     player sees before sending the first challenge.
public enum IMessageScreenshotStub {

    /// Defaults key the script writes + the extension reads.
    public static let defaultsKey = "ridgeshotIMessageScreenshotMode"

    public enum Mode: String {
        case landingTakeTurn   = "landing-take-turn"
        case expandedGameplay  = "expanded-gameplay"
        case inProgressBubble  = "in-progress-bubble"
        case gameOverBubble    = "game-over-bubble"
        /// Landing UI with no match — the new-challenge composer (format,
        /// targets, "Send challenge").
        case newChallenge      = "new-challenge"
    }

    /// Read the current screenshot mode (if any) from UserDefaults.
    /// Returns `nil` in normal operation — the extension behaves
    /// identically to production unless the capture script set the key.
    public static var current: Mode? {
        guard let raw = UserDefaults.standard.string(forKey: defaultsKey),
              !raw.isEmpty else { return nil }
        return Mode(rawValue: raw)
    }

    /// Synthesize a believable in-progress Classic match for the
    /// landing-frame / in-progress-bubble shots. End 4 of 6, You winning
    /// 21-13 — looks like a meaningful match the recipient just opened.
    public static func syntheticInProgressMatch() -> Match {
        let you = Player(id: "stub.you", displayName: String(localized: "You"),
                         rifleColorHex: "C03030")
        let opp = Player(id: "stub.opp", displayName: String(localized: "Challenger"),
                         rifleColorHex: "2E63C8")
        var match = Match(
            format: .classic,
            player1: you,
            player2: opp,
            targetMode: .olympic,
            // Seed 158 puts end 4 / shot 1 on an Alpine Meadow at noon
            // (Olympic target, ~171 m). The old 0xC0FFEE rolled Coastal
            // Bluff at NIGHT — the expanded-gameplay store shot was nearly
            // black.
            rangeSeed: 158
        )
        // Stuff some scored shots into both players so score(for:) returns
        // believable totals. We don't bother with real station/aimOffset/
        // hitPoint values — the landing UI only reads .score via
        // Match.score(for:), and the bubble image builder only needs the
        // outcome + scores too.
        match.shotsByPlayer[.one] = stubShots(scores: [7, 8, 6, 0])
        match.shotsByPlayer[.two] = stubShots(scores: [6, 0, 7])
        match.endIndex = 3              // end 4 of 6 (0-based)
        match.shotIndex = 0
        match.currentShooter = .two     // recipient's turn
        match.outcome = .inProgress
        return match
    }

    /// Synthesize a freshly-finished Classic match where YOU won 35-23.
    /// Used by the gameOverBubble frame so the App Store screenshot
    /// shows the 🏆 final-score bubble at the most common format.
    ///
    /// Classic was off-limits before MatchPayloadCodec landed because
    /// the raw-JSON URL blew past iMessage's URL budget. With LZFSE
    /// compression the full 30-shots-per-player payload fits in
    /// ~3 KB encoded — comfortably under the limit.
    public static func syntheticGameOverMatch() -> Match {
        let you = Player(id: "stub.you", displayName: String(localized: "You"),
                         rifleColorHex: "C03030")
        let opp = Player(id: "stub.opp", displayName: String(localized: "Challenger"),
                         rifleColorHex: "2E63C8")
        var match = Match(
            format: .classic,
            player1: you,
            player2: opp,
            targetMode: .olympic,
            rangeSeed: 0xBADA55
        )
        // 6 ends × 5 shots = 30 shots per player. Totals: You 35, Opp 23.
        match.shotsByPlayer[.one] = stubShots(scores: [
            8, 7, 7, 4, 4,   // end 1 = 30 (crosses winThreshold 30)
            0, 0, 0, 0, 0,
            0, 0, 0, 0, 0,
            0, 0, 0, 0, 0,
            0, 0, 2, 1, 1,   // small late additions for a believable bubble
            0, 0, 0, 1, 0
        ])
        match.shotsByPlayer[.two] = stubShots(scores: [
            6, 5, 4, 3, 0,   // end 1 = 18
            0, 0, 0, 0, 0,
            0, 1, 0, 0, 0,
            0, 0, 1, 0, 0,
            0, 0, 0, 2, 0,
            1, 0, 0, 0, 0
        ])
        match.endIndex = 5
        match.shotIndex = match.format.shotsPerEnd - 1
        match.currentShooter = .one
        match.outcome = .player1Won
        return match
    }

    private static func stubShots(scores: [Int]) -> [Shot] {
        scores.enumerated().map { (i, score) in
            Shot(
                endIndex: i / 5,
                shotIndex: i % 5,
                station: ShotStation(
                    distanceMeters: 30,
                    target: .olympic,
                    wind: Wind(headingRadians: 0, speedMetersPerSecond: 0),
                    sceneTheme: .alpineMeadow
                ),
                chosenHoldoverYards: 30,
                aimOffset: AimOffset(xMeters: 0, yMeters: 0),
                hitPoint: HitPoint(xMeters: 0, yMeters: 0),
                score: score,
                holdSeconds: 1.2
            )
        }
    }
}
