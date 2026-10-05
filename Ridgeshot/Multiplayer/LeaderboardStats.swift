import Foundation
import RidgeshotCore

/// Persists cumulative stats needed for Ridgeshot's leaderboards across app
/// launches. Game Center's `submitScore` is BEST_SCORE — it only keeps the
/// max you've ever submitted — so for "running total" leaderboards like
/// total bullseyes or best win streak we have to track the running value
/// locally and resubmit the rolling max.
///
/// All persisted in `UserDefaults.standard` under namespaced keys. Each
/// match's contribution is recorded once at match-completion time via
/// `recordMatch(_:winningSlot:localPlayerId:)`.
///
/// Read-back:
///   * `bestMatchScore`   — single-match top score across all play
///   * `totalBullseyes`   — cumulative Xs (score >= 10) across all play
///   * `currentStreak`    — current online win streak (resets to 0 on loss)
///   * `bestStreak`       — highest currentStreak ever reached
///   * `totalShots`      — cumulative shots taken (any mode)
///   * `totalScore`       — cumulative score across all play
///   * `averageScoreTimes100` — totalScore × 100 / totalShots (rounded
///     int). Multiplied by 100 so we can submit as INTEGER but show two
///     decimals' worth of resolution in the Game Center UI.
@MainActor
struct LeaderboardStats {

    private static let bestMatchScoreKey = "ridgeshot.stats.bestMatchScore"
    private static let totalBullseyesKey = "ridgeshot.stats.totalBullseyes"
    private static let currentStreakKey  = "ridgeshot.stats.currentStreak"
    private static let bestStreakKey     = "ridgeshot.stats.bestStreak"
    // UserDefaults key string preserved verbatim from earlier builds so the
    // running shot total survives a binary upgrade. The Swift identifier is
    // now `totalShotsKey` to read as rifle terminology; only the symbol
    // changed.
    private static let totalShotsKey    = "ridgeshot.stats.totalShots"
    private static let totalScoreKey     = "ridgeshot.stats.totalScore"

    static var bestMatchScore: Int {
        UserDefaults.standard.integer(forKey: bestMatchScoreKey)
    }
    static var totalBullseyes: Int {
        UserDefaults.standard.integer(forKey: totalBullseyesKey)
    }
    static var currentStreak: Int {
        UserDefaults.standard.integer(forKey: currentStreakKey)
    }
    static var bestStreak: Int {
        UserDefaults.standard.integer(forKey: bestStreakKey)
    }
    static var totalShots: Int {
        UserDefaults.standard.integer(forKey: totalShotsKey)
    }
    static var totalScore: Int {
        UserDefaults.standard.integer(forKey: totalScoreKey)
    }

    /// Average score per shot, ×100 so a value like "742" reads as 7.42
    /// average score per shot. Returns 0 if no shots have been taken.
    static var averageScoreTimes100: Int {
        averageScoreTimes100(in: .standard)
    }

    /// `averageScoreTimes100` read from a specific store (test seam).
    static func averageScoreTimes100(in defaults: UserDefaults) -> Int {
        let shots = defaults.integer(forKey: totalShotsKey)
        guard shots > 0 else { return 0 }
        return (defaults.integer(forKey: totalScoreKey) * 100) / shots
    }

    /// Minimum shots required before the average leaderboard is submitted.
    /// Keeps a single lucky 11 from putting an empty profile at the top of
    /// the global average board.
    static let avgScoreSubmitThreshold = 50

    /// Roll the just-completed match into the persisted stats. `wasLocalWin`
    /// only applies to ONLINE matches — for local pass-and-play / iMessage
    /// matches, pass `nil` and the streak counters are left alone.
    ///
    /// Returns the bag of values we want to submit to Game Center now so the
    /// caller (GameCenterManager.submitLeaderboardsForMatch) can fire them
    /// off in one place.
    @discardableResult
    static func recordMatch(
        _ match: Match,
        wasLocalWin: Bool?,
        localPlayerId: String,
        defaults: UserDefaults = .standard
    ) -> Submission {
        let localSlot = match.localPlayerSlot(matching: localPlayerId)

        // Per-shot tallies — only count shots the LOCAL player took.
        // Pass-and-play matches: count BOTH slots (both shooters are
        // local), determined by absence of a slot match.
        let shots: [Shot]
        if let slot = localSlot {
            shots = match.shotsByPlayer[slot] ?? []
        } else {
            shots = (match.shotsByPlayer[.one] ?? []) + (match.shotsByPlayer[.two] ?? [])
        }
        let bullseyes = shots.filter { $0.score >= 10 }.count
        let matchScore: Int = {
            if let slot = localSlot {
                return match.score(for: slot)
            }
            return max(match.score(for: .one), match.score(for: .two))
        }()
        let shotCount = shots.count
        let shotsScoreSum = shots.reduce(0) { $0 + $1.score }

        // --- Best match score (single max ever) ---
        let priorBest = defaults.integer(forKey: bestMatchScoreKey)
        if matchScore > priorBest {
            defaults.set(matchScore, forKey: bestMatchScoreKey)
        }

        // --- Cumulative bullseyes ---
        defaults.set(defaults.integer(forKey: totalBullseyesKey) + bullseyes, forKey: totalBullseyesKey)

        // --- Cumulative shots + scores (for average) ---
        defaults.set(defaults.integer(forKey: totalShotsKey) + shotCount, forKey: totalShotsKey)
        defaults.set(defaults.integer(forKey: totalScoreKey) + shotsScoreSum, forKey: totalScoreKey)

        // --- Online win-streak ---
        if let win = wasLocalWin {
            if win {
                let next = defaults.integer(forKey: currentStreakKey) + 1
                defaults.set(next, forKey: currentStreakKey)
                if next > defaults.integer(forKey: bestStreakKey) {
                    defaults.set(next, forKey: bestStreakKey)
                }
            } else {
                defaults.set(0, forKey: currentStreakKey)
            }
        }

        return Submission(
            bestMatchScore: defaults.integer(forKey: bestMatchScoreKey),
            totalBullseyes: defaults.integer(forKey: totalBullseyesKey),
            bestStreak: defaults.integer(forKey: bestStreakKey),
            averageScoreTimes100: averageScoreTimes100(in: defaults),
            totalShotsAfter: defaults.integer(forKey: totalShotsKey)
        )
    }

    /// Bundle of values to push to Game Center after recording a match.
    struct Submission {
        let bestMatchScore: Int
        let totalBullseyes: Int
        let bestStreak: Int
        let averageScoreTimes100: Int
        let totalShotsAfter: Int
    }
}
