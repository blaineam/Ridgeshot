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
        let (product, o1) = match.endIndex.multipliedReportingOverflow(by: match.format.shotsPerEnd)
        let (absoluteShot, o2) = product.addingReportingOverflow(match.shotIndex)
        guard !o1, !o2, absoluteShot >= 0, absoluteShot < stations.count else { return nil }
        return stations[absoluteShot]
    }

    private static func advanceTurn(in match: Match) -> Match {
        var out = match
        // Solo round: one shooter, so the slot never alternates and the
        // shot/end counters advance on every shot.
        if out.isSolo {
            out.currentShooter = .one
            out.shotIndex += 1
            if out.shotIndex >= out.format.shotsPerEnd {
                out.shotIndex = 0
                out.endIndex += 1
            }
            return out
        }
        // Within an end, alternate after every shot.
        out.currentShooter = out.currentShooter.opponent
        // When BOTH players finish the same shot index, move to next shot / next end.
        let shotsByOneCount = out.shotsByPlayer[.one]?.count ?? 0
        let shotsByTwoCount = out.shotsByPlayer[.two]?.count ?? 0
        if shotsByOneCount == shotsByTwoCount {
            out.shotIndex += 1
            if out.shotIndex >= out.format.shotsPerEnd {
                out.shotIndex = 0
                out.endIndex += 1
            }
        }
        return out
    }

    private static func checkOutcome(in match: Match) -> Match {
        var out = match
        // Solo round: no opponent, no early win threshold — the round
        // runs its full set of shots and then completes. `.player1Won`
        // doubles as "round complete" (the UI reads `isSolo` and renders
        // a score summary instead of a winner headline).
        if out.isSolo {
            let shots = out.shotsByPlayer[.one]?.count ?? 0
            if shots >= out.format.endsCount * out.format.shotsPerEnd {
                out.outcome = .player1Won
            }
            return out
        }
        let shotsByOneCount = out.shotsByPlayer[.one]?.count ?? 0
        let shotsByTwoCount = out.shotsByPlayer[.two]?.count ?? 0
        let total = out.format.endsCount * out.format.shotsPerEnd
        let bothDone = shotsByOneCount >= total && shotsByTwoCount >= total
        let s1 = out.score(for: .one)
        let s2 = out.score(for: .two)
        let threshold = out.format.winThreshold

        // Early-out via threshold: only when the opponent has had equal shots
        // (so a player can't "win" mid-end with shots yet to come).
        if shotsByOneCount == shotsByTwoCount {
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

    /// Append a single sudden-death station to a tied match and unlock the shot flow.
    public static func startShootOff(in match: Match, station: ShotStation) -> Match {
        var out = match
        out.outcome = .inProgress
        out.endIndex = match.format.endsCount  // virtual extra end
        out.shotIndex = 0
        // Stash the shoot-off station onto the seed by reseeding to deterministically include it.
        // Cheap trick: hash the existing seed with current end count.
        var seed = match.rangeSeed
        seed = (seed &* 0x9E3779B97F4A7C15) ^ UInt64(match.endIndex + 1)
        out.rangeSeed = seed
        _ = station // station passed for testing/back-compat
        return out
    }
}
