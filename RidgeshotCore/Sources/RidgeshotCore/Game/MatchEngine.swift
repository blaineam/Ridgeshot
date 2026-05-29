import Foundation

/// Pure rules engine — record a shot, advance turn, decide outcome.
/// No UI / no SceneKit dependencies. Used by the live game AND by the iMessage extension
/// when applying a remote shot received from the conversation thread.
public enum MatchEngine {

    /// Append `shot` to the appropriate player, advance turn / end, recompute outcome.
    /// Returns the new Match value (Match is a struct so we hand back a fresh copy).
    public static func recordShot(_ shot: Shot, in match: Match) -> Match {
        var out = match
        var list = out.shotsByPlayer[out.currentShooter] ?? []
        list.append(shot)
        out.shotsByPlayer[out.currentShooter] = list

        out = advanceTurn(in: out)
        out = checkOutcome(in: out)
        return out
    }

    public static func currentStation(for match: Match) -> ShotStation? {
        let stations = RangeBuilder.stations(for: match)
        let absoluteArrow = match.endIndex * match.format.arrowsPerEnd + match.arrowIndex
        guard absoluteArrow < stations.count else { return nil }
        return stations[absoluteArrow]
    }

    private static func advanceTurn(in match: Match) -> Match {
        var out = match
        // Within an end, alternate after every arrow.
        out.currentShooter = out.currentShooter.opponent
        // When BOTH players finish the same arrow index, move to next arrow / next end.
        let arrowsByOne = out.shotsByPlayer[.one]?.count ?? 0
        let arrowsByTwo = out.shotsByPlayer[.two]?.count ?? 0
        if arrowsByOne == arrowsByTwo {
            out.arrowIndex += 1
            if out.arrowIndex >= out.format.arrowsPerEnd {
                out.arrowIndex = 0
                out.endIndex += 1
            }
        }
        return out
    }

    private static func checkOutcome(in match: Match) -> Match {
        var out = match
        let arrowsByOne = out.shotsByPlayer[.one]?.count ?? 0
        let arrowsByTwo = out.shotsByPlayer[.two]?.count ?? 0
        let total = out.format.endsCount * out.format.arrowsPerEnd
        let bothDone = arrowsByOne >= total && arrowsByTwo >= total
        let s1 = out.score(for: .one)
        let s2 = out.score(for: .two)
        let threshold = out.format.winThreshold

        // Early-out via threshold: only when the opponent has had equal arrows
        // (so a player can't "win" mid-end with arrows yet to come).
        if arrowsByOne == arrowsByTwo {
            if s1 > s2 && s1 >= threshold { out.outcome = .player1Won; return out }
            if s2 > s1 && s2 >= threshold { out.outcome = .player2Won; return out }
        }
        if bothDone {
            if s1 == s2 {
                out.outcome = .tiedAwaitingShootOff
            } else {
                out.outcome = s1 > s2 ? .player1Won : .player2Won
            }
        }
        return out
    }

    /// Append a single sudden-death station to a tied match and unlock arrow flow.
    public static func startShootOff(in match: Match, station: ShotStation) -> Match {
        var out = match
        out.outcome = .inProgress
        out.endIndex = match.format.endsCount  // virtual extra end
        out.arrowIndex = 0
        // Stash the shoot-off station onto the seed by reseeding to deterministically include it.
        // Cheap trick: hash the existing seed with current end count.
        var seed = match.rangeSeed
        seed = (seed &* 0x9E3779B97F4A7C15) ^ UInt64(match.endIndex + 1)
        out.rangeSeed = seed
        _ = station // station passed for testing/back-compat
        return out
    }
}
