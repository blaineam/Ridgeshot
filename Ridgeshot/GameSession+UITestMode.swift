#if DEBUG
import Foundation
import RidgeshotCore

/// XCUITest routes (`-UITestMode -UITestRoute <name>`). DEBUG only — the
/// whole file is compiled out of Release. Every route builds its match
/// from a fixed seed and fixed players so assertions can name exact
/// values. Unlike the screenshot routes these never auto-aim: the tests
/// drive the rifle themselves.
extension GameSession {

    func applyUITestLaunch() {
        if !UITestMode.keepDefaults {
            tutorialSeen = UITestMode.tutorialSeen
            UserDefaults.standard.set(tutorialSeen, forKey: "ridgeshot.tutorialSeen")
        }
        applyUITestRoute(UITestMode.route)
    }

    // MARK: - Fixtures

    static let uiTestOpponent = Player(
        id: "uitest.robin", displayName: "Robin", rifleColorHex: "2E63C8", trailColorRaw: "green")
    static let uiTestIMessageHost = Player(
        id: "uitest.alex", displayName: "Alex", rifleColorHex: "C03030", trailColorRaw: "amber")
    static let uiTestIMessageGuest = Player(
        id: "uitest.sam", displayName: "Sam", rifleColorHex: "2E63C8", trailColorRaw: "green")

    /// `count` scored shots for one player, numbered through the format's
    /// ends in order.
    static func uiTestShots(_ scores: [Int], format: MatchFormat) -> [Shot] {
        scores.enumerated().map { i, score in
            Shot(
                endIndex: i / format.shotsPerEnd,
                shotIndex: i % format.shotsPerEnd,
                station: ShotStation(
                    distanceMeters: 100,
                    target: .olympic,
                    wind: Wind(headingRadians: 0, speedMetersPerSecond: 0),
                    sceneTheme: .alpineMeadow
                ),
                chosenHoldoverYards: 100,
                aimOffset: AimOffset(xMeters: 0, yMeters: 0),
                hitPoint: HitPoint(xMeters: 0, yMeters: 0),
                score: score,
                holdSeconds: 1.5
            )
        }
    }

    private func localPair() -> (Player, Player) {
        var p1 = localPlayer
        var p2 = Player.localChallenger
        BulletTrailColor.stampDistinctColors(p1: &p1, p2: &p2)
        return (p1, p2)
    }

    private func soloMatch(_ format: MatchFormat) -> Match {
        Match(format: format, player1: localPlayer, player2: .soloGhost,
              targetMode: .olympic, rangeSeed: 12345)
    }

    private func versusResults(p1Total: Int, p2Total: Int, outcome: MatchOutcome) -> Match {
        let (p1, p2) = localPair()
        var match = Match(format: .classic, player1: p1, player2: p2,
                          targetMode: .olympic, rangeSeed: 1337)
        // Every shot of all six ends, totalling exactly p1Total / p2Total.
        let shots = MatchFormat.classic.endsCount * MatchFormat.classic.shotsPerEnd
        func spread(_ total: Int) -> [Int] {
            (0..<shots).map { total / shots + ($0 < total % shots ? 1 : 0) }
        }
        match.shotsByPlayer[.one] = Self.uiTestShots(spread(p1Total), format: .classic)
        match.shotsByPlayer[.two] = Self.uiTestShots(spread(p2Total), format: .classic)
        match.endIndex = MatchFormat.classic.endsCount
        match.outcome = outcome
        return match
    }

    private func completedSolo(scores: [Int]) -> Match {
        var match = soloMatch(.quickfire)
        match.shotsByPlayer[.one] = Self.uiTestShots(scores, format: .quickfire)
        match.endIndex = MatchFormat.quickfire.endsCount
        match.shotIndex = 0
        match.outcome = .player1Won
        return match
    }

    private func deepLinkURL(for match: Match) -> URL? {
        var comps = URLComponents()
        comps.scheme = "ridgeshot"
        comps.host = "match"
        comps.queryItems = [URLQueryItem(name: "payload", value: MatchPayloadCodec.encode(match))]
        return comps.url
    }

    // MARK: - Routes

    func applyUITestRoute(_ name: String) {
        matchOrigin = .local
        currentGKMatch = nil
        switch name {
        case "lobby":
            route = .lobby(.classic)

        case "leaderboard":
            route = .leaderboard

        case "game-solo":
            route = .game(soloMatch(.quickfire))

        case "game-pass":
            let (p1, p2) = localPair()
            route = .game(Match(format: .classic, player1: p1, player2: p2,
                                targetMode: .olympic, rangeSeed: 12345))

        case "solo-last-shot":
            // Quickfire solo with 8 of 9 shots taken (2 points each): the
            // next shot completes the round.
            var match = soloMatch(.quickfire)
            match.shotsByPlayer[.one] = Self.uiTestShots(Array(repeating: 2, count: 8), format: .quickfire)
            match.endIndex = 2
            match.shotIndex = 2
            route = .game(match)

        case "end-boundary":
            // Classic, end 1: Player 1 has shot all five (3 each = 15),
            // Challenger has four (2 each = 8) and is about to close the end.
            let (p1, p2) = localPair()
            var match = Match(format: .classic, player1: p1, player2: p2,
                              targetMode: .olympic, rangeSeed: 12345)
            match.shotsByPlayer[.one] = Self.uiTestShots([3, 3, 3, 3, 3], format: .classic)
            match.shotsByPlayer[.two] = Self.uiTestShots([2, 2, 2, 2], format: .classic)
            match.shotIndex = 4
            match.currentShooter = .two
            route = .game(match)

        case "online-waiting":
            // Game Center origin, local player already shot, Robin is up.
            var match = Match(format: .classic, player1: localPlayer, player2: Self.uiTestOpponent,
                              targetMode: .olympic, rangeSeed: 12345)
            match.shotsByPlayer[.one] = Self.uiTestShots([5], format: .classic)
            match.currentShooter = .two
            matchOrigin = .gameCenter
            route = .game(match)

        case "imessage-turn":
            enterIMessageMatch(Match(format: .quickfire, player1: Self.uiTestIMessageHost,
                                     player2: Self.uiTestIMessageGuest,
                                     targetMode: .olympic, rangeSeed: 12345))

        case "deeplink-imessage":
            let match = Match(format: .quickfire, player1: Self.uiTestIMessageHost,
                              player2: Self.uiTestIMessageGuest,
                              targetMode: .olympic, rangeSeed: 12345)
            if let url = deepLinkURL(for: match) { handleDeepLink(url) }

        case "deeplink-animals":
            let match = Match(format: .quickfire, player1: Self.uiTestIMessageHost,
                              player2: Self.uiTestIMessageGuest,
                              targetMode: .animalsOnly, rangeSeed: 100)
            if let url = deepLinkURL(for: match) { handleDeepLink(url) }

        case "results":
            route = .results(versusResults(p1Total: 30, p2Total: 27, outcome: .player1Won))

        case "results-p2won":
            route = .results(versusResults(p1Total: 27, p2Total: 30, outcome: .player2Won))

        case "results-sudden-death":
            route = .results(versusResults(p1Total: 27, p2Total: 27, outcome: .tiedAwaitingShootOff))

        case "results-solo-newbest":
            // Fresh defaults: any score is a new personal best.
            finishMatch(completedSolo(scores: [2, 2, 2, 2, 2, 2, 2, 2, 2]))

        case "results-solo-best":
            // A stored best of 25 beats this round's 18.
            SoloPersonalBests(keyPrefix: "ridgeshot.solo.personalBest")
                .record(score: 25, format: .quickfire, targetMode: .olympic)
            finishMatch(completedSolo(scores: [2, 2, 2, 2, 2, 2, 2, 2, 2]))

        default:
            route = .menu
        }
    }
}
#endif
