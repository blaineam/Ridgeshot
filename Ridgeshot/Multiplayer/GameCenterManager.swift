import Foundation
import GameKit
import UIKit
import RidgeshotCore

/// Wraps GKLocalPlayer authentication and GKTurnBasedMatch matchmaking.
///
/// Match state is serialized as Codable Match → Data and stored by Game Center
/// (no backend required). Each turn we end with `endTurn(withNextParticipants:turnTimeout:matchData:)`.
@MainActor
final class GameCenterManager: ObservableObject {

    // MARK: - Leaderboard IDs (must match what asc-leaderboards.swift creates)

    static let winsLeaderboardID         = "ridgeshot.global.wins"
    static let highScoreLeaderboardID    = "ridgeshot.global.highScore"
    static let bullseyesLeaderboardID    = "ridgeshot.global.bullseyes"
    static let streakLeaderboardID       = "ridgeshot.global.streak"
    static let avgScoreLeaderboardID     = "ridgeshot.global.avgScore"

    @Published var isAuthenticated = false
    @Published var localPlayer: Player?
    @Published var lastError: String?

    // No NSObject inheritance: we don't currently conform to any GK delegate
    // protocols (which would require @objc). Dropping NSObject also avoids the
    // ambiguous-init compile error you'd otherwise get because the inherited
    // NSObject.init() is non-isolated while our class is @MainActor.
    init() {}

    func authenticate() async {
        // Fast path: already authenticated. Don't touch the auth handler — just sync
        // state and return. Avoids the whole continuation dance + any double-resume risk.
        if GKLocalPlayer.local.isAuthenticated {
            isAuthenticated = true
            localPlayer = Player(
                id: GKLocalPlayer.local.gamePlayerID,
                displayName: GKLocalPlayer.local.displayName,
                avatarSymbol: "person.crop.circle.fill"
            )
            return
        }

        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            // Single-shot resume guard. authenticateHandler can be called multiple
            // times by GameKit (initial fire, sign-in completion, errors) — each call
            // would otherwise hit cont.resume() again and crash withCheckedContinuation.
            let guardBox = ResumeOnce()

            GKLocalPlayer.local.authenticateHandler = { [weak self] vc, error in
                // If GameKit handed us a sign-in VC, present it and WAIT — the
                // handler will fire again when the user finishes (or cancels).
                if let vc = vc {
                    UIApplication.shared.firstKeyWindow?.rootViewController?
                        .present(vc, animated: true)
                    return
                }

                guard let self else {
                    guardBox.resumeIfNeeded(cont)
                    return
                }

                if GKLocalPlayer.local.isAuthenticated {
                    self.isAuthenticated = true
                    self.localPlayer = Player(
                        id: GKLocalPlayer.local.gamePlayerID,
                        displayName: GKLocalPlayer.local.displayName,
                        avatarSymbol: "person.crop.circle.fill"
                    )
                } else {
                    self.lastError = error?.localizedDescription
                }
                guardBox.resumeIfNeeded(cont)
            }
        }
    }

    /// Quick auto-matchmake — Game Center picks whoever's available.
    /// The richer "lobby" UX (`GKTurnBasedMatchmakerViewController`) lives in
    /// TurnBasedLobbyView and feeds matches into `resolveMatch` directly.
    func findMatch(format: MatchFormat, localPlayer: Player) async throws -> Match {
        guard isAuthenticated else { throw GameCenterError.notAuthenticated }

        let request = GKMatchRequest()
        request.minPlayers = 2
        request.maxPlayers = 2
        request.defaultNumberOfPlayers = 2

        let gkMatch = try await GKTurnBasedMatch.find(for: request)
        return try await resolveMatch(gkMatch, format: format, localPlayer: localPlayer)
    }

    /// Turn a `GKTurnBasedMatch` (either freshly created or resumed from the
    /// lobby) into our domain `Match`. Brand-new matches with no matchData get
    /// a fresh `Match` payload seeded into them via saveCurrentTurn so the
    /// opponent's side receives an initial state on first open.
    func resolveMatch(
        _ gkMatch: GKTurnBasedMatch,
        format: MatchFormat,
        localPlayer: Player
    ) async throws -> Match {
        if let data = gkMatch.matchData, !data.isEmpty {
            return try JSONDecoder().decode(Match.self, from: data)
        }

        // Brand-new match — seed it with a fresh `Match` and persist so the
        // opponent receives the initial state on their next open.
        let opponent = gkMatch.participants
            .first(where: { $0.player?.gamePlayerID != localPlayer.id })?.player
        let opp = Player(
            id: opponent?.gamePlayerID ?? "opponent",
            displayName: opponent?.displayName ?? "Opponent"
        )
        let newMatch = Match(format: format, player1: localPlayer, player2: opp)
        let data = try JSONEncoder().encode(newMatch)
        try await gkMatch.saveCurrentTurn(withMatch: data)
        return newMatch
    }

    /// Hand control to the opponent. If the match is now complete (one
    /// player has hit the winning score), call `endMatchInTurn` instead
    /// of `endTurn` so Game Center marks the match as finished and both
    /// participants receive the final state via the listener.
    func endTurn(_ gkMatch: GKTurnBasedMatch, match: Match) async throws {
        let data = try JSONEncoder().encode(match)
        if match.isComplete {
            // Set outcomes on the participants so Game Center reflects
            // who won. The local player's participant gets `.won`/`.lost`
            // based on the match's outcome.
            let localId = GKLocalPlayer.local.gamePlayerID
            for participant in gkMatch.participants {
                guard let pid = participant.player?.gamePlayerID else { continue }
                let isLocal = pid == localId
                let isPlayer1 = pid == match.player1.id
                let isPlayer2 = pid == match.player2.id
                _ = isLocal
                switch match.outcome {
                case .player1Won:
                    participant.matchOutcome = isPlayer1 ? .won : .lost
                case .player2Won:
                    participant.matchOutcome = isPlayer2 ? .won : .lost
                case .tiedAwaitingShootOff, .inProgress:
                    participant.matchOutcome = .tied
                }
            }
            try await gkMatch.endMatchInTurn(withMatch: data)
            return
        }
        let nextParticipants = gkMatch.participants.filter { $0.player?.gamePlayerID != GKLocalPlayer.local.gamePlayerID }
        try await gkMatch.endTurn(
            withNextParticipants: nextParticipants,
            turnTimeout: GKTurnTimeoutDefault,
            match: data
        )
    }

    // MARK: - Turn event listener

    /// Lightweight event surface for the session layer. Wraps the three
    /// GKTurnBasedEventListener callbacks we care about so GameSession
    /// doesn't have to inherit NSObject just to conform to the GK
    /// listener protocol.
    enum TurnEvent {
        /// Opponent ended their turn — match data has been updated.
        case turnEnded(GKTurnBasedMatch)
        /// One player won (or the match was forfeited) — final state.
        case matchEnded(GKTurnBasedMatch)
        /// Match was deleted from the GK side — local refs should drop.
        case matchRemoved
    }

    /// Register a turn-based event listener once the local player is
    /// authenticated. The handler runs on @MainActor (because we hop onto
    /// it explicitly inside the GK callbacks). Safe to call multiple times
    /// — addListener replaces our previous registration.
    func registerTurnListener(onEvent: @escaping @MainActor (TurnEvent) async -> Void) {
        // Hold the handler on the manager so the GKListenerProxy can call
        // through to it. Replacing onTurnEvent here is fine — GK lets us
        // re-register listeners idempotently.
        self.onTurnEvent = onEvent
        if turnListener == nil {
            let listener = TurnListener(owner: self)
            turnListener = listener
            GKLocalPlayer.local.register(listener)
        }
    }

    @MainActor
    fileprivate var onTurnEvent: ((TurnEvent) async -> Void)?

    private var turnListener: TurnListener?

    /// Submit a leaderboard score (called when the local player wins a match).
    func submitWin() async {
        guard isAuthenticated else { return }
        do {
            try await GKLeaderboard.submitScore(
                1,
                context: 0,
                player: GKLocalPlayer.local,
                leaderboardIDs: [Self.winsLeaderboardID]
            )
        } catch {
            // Telemetry only; ignore submission failures.
        }
    }

    /// Push the full bag of post-match leaderboard values. Called after
    /// `LeaderboardStats.recordMatch(...)` has rolled the match into the
    /// persisted stats. Each individual submitScore call swallows its
    /// error so a transient network blip on one leaderboard doesn't
    /// abort the rest.
    ///
    /// All five leaderboards use BEST_SCORE submission, so resubmitting
    /// the same value (or a lower one) on every match completion is safe
    /// — Game Center keeps the player's max and ignores regressions.
    func submitMatchLeaderboards(_ submission: LeaderboardStats.Submission) async {
        guard isAuthenticated else { return }

        // (leaderboardID, value, gate) — `gate` is a precondition we
        // re-check before submitting, used to skip the average leaderboard
        // until the player has shot enough arrows for it to be meaningful.
        let pushes: [(id: String, value: Int, gate: Bool)] = [
            (Self.highScoreLeaderboardID, submission.bestMatchScore, true),
            (Self.bullseyesLeaderboardID, submission.totalBullseyes, true),
            (Self.streakLeaderboardID,    submission.bestStreak,     true),
            (Self.avgScoreLeaderboardID,  submission.averageScoreTimes100,
             submission.totalArrowsAfter >= LeaderboardStats.avgScoreSubmitThreshold)
        ]

        for push in pushes {
            guard push.gate else { continue }
            do {
                try await GKLeaderboard.submitScore(
                    push.value,
                    context: 0,
                    player: GKLocalPlayer.local,
                    leaderboardIDs: [push.id]
                )
            } catch {
                // Per-leaderboard failures are non-fatal — telemetry only.
            }
        }
    }

    enum GameCenterError: LocalizedError {
        case notAuthenticated
        var errorDescription: String? {
            switch self {
            case .notAuthenticated: return "Sign into Game Center to play online."
            }
        }
    }
}

extension UIApplication {
    var firstKeyWindow: UIWindow? {
        connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first(where: { $0.isKeyWindow })
    }
}

/// Class-typed single-shot guard for resuming a CheckedContinuation. Closures
/// capture this by reference so multiple invocations share the `resumed` flag and
/// only the first call actually resumes — the rest are no-ops.
private final class ResumeOnce {
    private var resumed = false
    func resumeIfNeeded(_ cont: CheckedContinuation<Void, Never>) {
        if resumed { return }
        resumed = true
        cont.resume()
    }
}

/// NSObject proxy that adopts `GKLocalPlayerListener` (which inherits from
/// GKTurnBasedEventListener) and forwards the callbacks we care about into
/// our @MainActor-isolated `onTurnEvent` closure on the GameCenterManager.
/// We need a separate class because `GKLocalPlayer.register(_:)` takes a
/// `GKLocalPlayerListener` (not the bare event protocol) and that protocol
/// is rooted in NSObject — GameCenterManager itself stays NSObject-free
/// so it can be @MainActor-isolated cleanly.
private final class TurnListener: NSObject, GKLocalPlayerListener {
    weak var owner: GameCenterManager?
    init(owner: GameCenterManager) {
        self.owner = owner
        super.init()
    }

    /// Opponent ended their turn — match data is fresh. Fires for every
    /// match the local player is a participant in (we don't filter — the
    /// session layer decides what to do with each).
    func player(_ player: GKPlayer, receivedTurnEventFor match: GKTurnBasedMatch, didBecomeActive: Bool) {
        // didBecomeActive=true means the player tapped a Game Center push
        // / banner and we're activating to that match. We treat both cases
        // identically — the session decodes the latest match data and routes.
        _ = didBecomeActive
        let owner = self.owner
        Task { @MainActor in
            await owner?.onTurnEvent?(.turnEnded(match))
        }
    }

    /// The match was completed by another participant.
    func player(_ player: GKPlayer, matchEnded match: GKTurnBasedMatch) {
        let owner = self.owner
        Task { @MainActor in
            await owner?.onTurnEvent?(.matchEnded(match))
        }
    }

    /// A match the local player was in was removed (timed out, deleted, etc).
    func player(_ player: GKPlayer, wantsToQuitMatch match: GKTurnBasedMatch) {
        let owner = self.owner
        Task { @MainActor in
            await owner?.onTurnEvent?(.matchRemoved)
        }
    }
}
