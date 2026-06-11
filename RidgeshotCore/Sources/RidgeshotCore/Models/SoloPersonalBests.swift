import Foundation

/// Local personal-best store for SOLO rounds, keyed per match format and
/// target mode (a Quickfire animals round and a Tournament Olympic round
/// aren't comparable scores).
///
/// Solo scores are deliberately NOT submitted to the existing Game Center
/// single-match leaderboard: 1v1 matches can end early at the win
/// threshold, so their totals top out just past it, while a solo round
/// always plays the full arrow count — mixing the two on one board would
/// corrupt its semantics. Personal bests stay device-local; only the
/// cumulative "across all play" stats (bullseyes, average score) still
/// roll up to Game Center.
///
/// UserDefaults-backed with an injectable suite so tests run against a
/// throwaway store.
public struct SoloPersonalBests {

    private let defaults: UserDefaults
    private let keyPrefix: String

    public init(defaults: UserDefaults = .standard, keyPrefix: String = "solo.personalBest") {
        self.defaults = defaults
        self.keyPrefix = keyPrefix
    }

    /// Best recorded solo score for this format + target mode, or nil if
    /// no solo round has been completed yet.
    public func best(format: MatchFormat, targetMode: TargetMode) -> Int? {
        defaults.object(forKey: key(format, targetMode)) as? Int
    }

    /// Record a completed solo round. Returns true when `score` sets a
    /// NEW personal best (including the very first recorded round).
    @discardableResult
    public func record(score: Int, format: MatchFormat, targetMode: TargetMode) -> Bool {
        let k = key(format, targetMode)
        if let prior = defaults.object(forKey: k) as? Int, score <= prior {
            return false
        }
        defaults.set(score, forKey: k)
        return true
    }

    private func key(_ format: MatchFormat, _ mode: TargetMode) -> String {
        "\(keyPrefix).\(format.rawValue).\(mode.rawValue)"
    }
}
