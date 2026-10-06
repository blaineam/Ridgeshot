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
    //
    // Ridgeshot ships five Game Center boards, all BEST_SCORE / DESC. The IDs
    // are the canonical source of truth — anything that needs to reference a
    // board (the ASC setup script, telemetry filters, etc.) reads them from
    // here so they can't drift.

    /// Cumulative wins across all online matches. Incremented by 1 each
    /// time the local player wins a match. Game Center keeps the max so
    /// resubmitting (currentWins + 1) on every win keeps it monotonic.
    static let winsLeaderboardID        = "ridgeshot.global.wins"

    /// Longest confirmed shot the player has hit (meters). Submitted on
    /// EVERY shot the local player takes that registers >=1 point —
    /// Game Center keeps their personal best.
    static let longestShotLeaderboardID = "ridgeshot.longest.shot"

    /// Olympic 10-ring hit count. Incremented (locally tracked then
    /// resubmitted as the new total) for every shot of score == 10 on
    /// an Olympic target. Marked "season" in the spec — uses default
    /// reset window from the ASC side.
    static let tenRingLeaderboardID     = "ridgeshot.tenring.count"

    /// Accuracy in basis points (0–10000, e.g. 8742 = 87.42%). Submitted
    /// after every completed match the local player participated in.
    /// "Rolling" window on the ASC side.
    static let accuracyLeaderboardID    = "ridgeshot.accuracy.percent"

    /// Season high — the highest single-match score the player has
    /// posted. Submitted after every completed match; Game Center keeps
    /// the max within the season window.
    static let seasonScoreLeaderboardID = "ridgeshot.season.score"

    /// Universal solo-round board — best FULL-round total (gating + score
    /// mapping live in RidgeshotCore.SoloLeaderboard so they're
    /// hermetically testable). Submitted once per completed solo round.
    static let soloBestRoundLeaderboardID = SoloLeaderboard.boardID

    /// All leaderboard IDs in one place — convenience for tests /
    /// diagnostics that want to enumerate boards without re-typing the
    /// list. Order matches the spec table in Phase 7 (+ solo board).
    static let allLeaderboardIDs: [String] = [
        winsLeaderboardID,
        longestShotLeaderboardID,
        tenRingLeaderboardID,
        accuracyLeaderboardID,
        seasonScoreLeaderboardID,
        soloBestRoundLeaderboardID
    ]

    /// Running total of Olympic 10-ring hits, persisted across launches.
    /// Game Center boards are BEST_SCORE, so to make a "count" board behave
    /// like a running counter we resubmit (priorTotal + delta) after each
    /// new ten-ring shot. Stored in UserDefaults under a namespaced key.
    private static let tenRingTotalDefaultsKey = "ridgeshot.stats.tenRingTotal"

    /// Running total of online wins for the same reason as `tenRingTotal`
    /// above — Game Center keeps the max submitted, so we resubmit
    /// (priorWins + 1) on each new win.
    private static let winsTotalDefaultsKey    = "ridgeshot.stats.winsTotal"

    @Published var isAuthenticated = false
    @Published var localPlayer: Player?
    @Published var lastError: String?

    // No NSObject inheritance: we don't currently conform to any GK delegate
    // protocols (which would require @objc). Dropping NSObject also avoids the
    // ambiguous-init compile error you'd otherwise get because the inherited
    // NSObject.init() is non-isolated while our class is @MainActor.
    init() {}

    func authenticate() async {
        #if DEBUG
        // UI tests never touch GameKit: the app always reads as signed out.
        if UITestMode.isActive { return }
        #endif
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
    ///
    /// `targetMode` is the seeder's target preference — gets baked into
    /// the seeded `Match` payload so the joiner sees the same target
    /// kind regardless of their own SharedDefaults pick. The first
    /// device to open the GK match wins seeding rights; everyone else
    /// reads the existing matchData and inherits the seeder's mode.
    func findMatch(format: MatchFormat, localPlayer: Player, targetMode: TargetMode = .olympic) async throws -> Match {
        guard isAuthenticated else { throw GameCenterError.notAuthenticated }

        let request = GKMatchRequest()
        request.minPlayers = 2
        request.maxPlayers = 2
        request.defaultNumberOfPlayers = 2
        // Disjoint matchmaking pools per target mode — see
        // `TargetMode.gameCenterPlayerGroup`.
        request.playerGroup = targetMode.gameCenterPlayerGroup

        let gkMatch = try await GKTurnBasedMatch.find(for: request)
        return try await resolveMatch(gkMatch, format: format, localPlayer: localPlayer, targetMode: targetMode)
    }

    /// Turn a `GKTurnBasedMatch` (either freshly created or resumed from the
    /// lobby) into our domain `Match`. Brand-new matches with no matchData get
    /// a fresh `Match` payload seeded into them via saveCurrentTurn so the
    /// opponent's side receives an initial state on first open.
    ///
    /// **Seeding rule:** both devices independently assign player1/player2
    /// by **lexically comparing the two participants' `gamePlayerID`s** —
    /// the smaller one is always player1. This is critical for win
    /// attribution: previously p1 was always "whoever opened the bubble
    /// first" so both devices could disagree (rare but real race), and the
    /// fallback `"opponent"` literal for a momentarily-nil opponent
    /// `gamePlayerID` made `match.player2.id` never match the actual
    /// opponent's GK participant ID, leaving the participant's
    /// `matchOutcome` defaulted to `.lost` for both players. Both bugs
    /// would surface as Game Center crediting the wrong player with the
    /// win even when the local UI showed the correct winner.
    func resolveMatch(
        _ gkMatch: GKTurnBasedMatch,
        format: MatchFormat,
        localPlayer: Player,
        targetMode: TargetMode = .olympic
    ) async throws -> Match {
        if let data = gkMatch.matchData, !data.isEmpty {
            return try JSONDecoder().decode(Match.self, from: data)
        }

        // Brand-new match — seed it with a fresh `Match` and persist so the
        // opponent receives the initial state on their next open. Require
        // a real opponent gamePlayerID before seeding so we never stamp
        // the literal `"opponent"` into `match.player2.id`.
        let opp = gkMatch.participants
            .first(where: { $0.player?.gamePlayerID != localPlayer.id })?.player
        guard let (p1, p2) = Self.seededPlayers(
            localPlayer: localPlayer,
            opponentId: opp?.gamePlayerID,
            opponentDisplayName: opp?.displayName ?? ""
        ) else {
            throw GameCenterError.notAuthenticated
        }
        let newMatch = Match(format: format, player1: p1, player2: p2, targetMode: targetMode)
        let data = try JSONEncoder().encode(newMatch)
        try await gkMatch.saveCurrentTurn(withMatch: data)
        return newMatch
    }

    /// Pure seeding rule for a brand-new Game Center match (see
    /// `resolveMatch`): refuse a missing/empty opponent id, fall back to a
    /// localized "Opponent" display name, put the lexically smaller
    /// `gamePlayerID` in player1 so both devices converge, and stamp
    /// distinct trail colours. Returns nil when there is no usable opponent.
    static func seededPlayers(
        localPlayer: Player,
        opponentId: String?,
        opponentDisplayName: String
    ) -> (player1: Player, player2: Player)? {
        guard let opponentId, !opponentId.isEmpty else { return nil }
        let opponent = Player(
            id: opponentId,
            displayName: opponentDisplayName.isEmpty ? String(localized: "Opponent") : opponentDisplayName
        )
        // Deterministic slot assignment so both devices converge on the
        // same player1/player2 regardless of who opens the bubble first.
        var p1: Player
        var p2: Player
        if localPlayer.id <= opponent.id {
            p1 = localPlayer
            p2 = opponent
        } else {
            p1 = opponent
            p2 = localPlayer
        }
        BulletTrailColor.stampDistinctColors(p1: &p1, p2: &p2)
        return (p1, p2)
    }

    /// Pure Game Center outcome for one participant of a COMPLETED match:
    /// the local participant wins iff its slot is the winning slot, the
    /// remote participant gets the opposite, and a tie (or a match that
    /// somehow isn't decided) is `.tied` for everyone.
    static func participantOutcome(
        for match: Match,
        localSlot: PlayerSlot?,
        isLocalParticipant: Bool
    ) -> GKTurnBasedMatch.Outcome {
        let winningSlot: PlayerSlot?
        switch match.outcome {
        case .player1Won: winningSlot = .one
        case .player2Won: winningSlot = .two
        case .tiedAwaitingShootOff, .inProgress: winningSlot = nil
        }
        guard let winningSlot else { return .tied }
        let localWon = localSlot == winningSlot
        if isLocalParticipant {
            return localWon ? .won : .lost
        }
        // Remote participant — they're in the opposite slot from the
        // local user. If we won, they lost, and vice versa.
        return localWon ? .lost : .won
    }

    /// Hand control to the opponent. If the match is now complete (one
    /// player has hit the winning score), call `endMatchInTurn` instead
    /// of `endTurn` so Game Center marks the match as finished and both
    /// participants receive the final state via the listener.
    func endTurn(_ gkMatch: GKTurnBasedMatch, match: Match) async throws {
        let data = try JSONEncoder().encode(match)
        if match.isComplete {
            // Set outcomes on the participants so Game Center reflects
            // who won. We compute the local player's slot from match data
            // (`localPlayerSlot(matching:)`) and decide the winning slot
            // from `match.outcome`. Then every other participant gets the
            // opposite outcome. This keeps the attribution correct even
            // when a legacy match still carries the literal `"opponent"`
            // placeholder in `player2.id` from a pre-fix seeding race —
            // we never rely on participant-ID matching player1.id /
            // player2.id, just on slot-vs-localId.
            let localId = GKLocalPlayer.local.gamePlayerID
            let localSlot = match.localPlayerSlot(matching: localId)
            for participant in gkMatch.participants {
                guard let pid = participant.player?.gamePlayerID else { continue }
                participant.matchOutcome = Self.participantOutcome(
                    for: match,
                    localSlot: localSlot,
                    isLocalParticipant: pid == localId
                )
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

    /// Submit a single score to a single board. Centralised so every push
    /// goes through the same authentication gate and the same
    /// best-effort error swallow. Non-throwing on purpose: leaderboard
    /// posts are telemetry, not gameplay state, so a transient failure
    /// shouldn't bubble up to the UI.
    private func submit(_ value: Int, to leaderboardID: String) async {
        guard isAuthenticated else { return }
        do {
            try await GKLeaderboard.submitScore(
                value,
                context: 0,
                player: GKLocalPlayer.local,
                leaderboardIDs: [leaderboardID]
            )
        } catch {
            // Telemetry only; ignore submission failures.
        }
    }

    /// Submit a win on the global-wins board. Called by `submitMatchEnd`
    /// when the local player wins an online match. Resubmits
    /// (priorTotal + 1) so the BEST_SCORE board behaves like a running
    /// counter.
    ///
    /// Public for back-compat with any call site that still wants to
    /// post a win in isolation; new callers should prefer
    /// `submitMatchEnd(_:localSlot:wasLocalWin:)` which fires all the
    /// post-match boards at once.
    func submitWin() async {
        let next = UserDefaults.standard.integer(forKey: Self.winsTotalDefaultsKey) + 1
        UserDefaults.standard.set(next, forKey: Self.winsTotalDefaultsKey)
        await submit(next, to: Self.winsLeaderboardID)
    }

    /// Fire per-shot leaderboards for a shot the LOCAL player just took.
    /// Drives two boards:
    ///   * `longest.shot` — submit floor(distanceMeters) if the shot
    ///     registered >= 1 point (any hit, animal or paper).
    ///   * `tenring.count` — increment + resubmit if score == 10 AND
    ///     the station was an Olympic paper target.
    ///
    /// Both boards are BEST_SCORE, so the longest-shot value is
    /// inherently max-keep, and the ten-ring counter uses the
    /// resubmit-running-total trick.
    func submitShot(_ shot: Shot) async {
        guard isAuthenticated else { return }

        // Longest-shot — any confirmed hit qualifies. `>= 1` is the
        // "hit" predicate per the spec; a 0 means a complete miss.
        if shot.score >= 1 {
            let meters = max(0, Int(shot.station.distanceMeters.rounded(.down)))
            await submit(meters, to: Self.longestShotLeaderboardID)
        }

        // Ten-ring — Olympic paper only, perfect score only.
        if shot.score == 10 && shot.station.target == .olympic {
            let next = UserDefaults.standard.integer(forKey: Self.tenRingTotalDefaultsKey) + 1
            UserDefaults.standard.set(next, forKey: Self.tenRingTotalDefaultsKey)
            await submit(next, to: Self.tenRingLeaderboardID)
        }
    }

    /// Fire post-match leaderboards once a match has completed. Pushes
    /// three boards on every call:
    ///   * `accuracy.percent` — basis-point accuracy (hits / total × 10000)
    ///     across all of the LOCAL player's shots in this match.
    ///   * `season.score`     — the LOCAL player's final match score.
    ///   * `global.wins`      — only if `wasLocalWin == true`.
    ///
    /// `localSlot` is the slot the local player occupied. For
    /// pass-and-play matches (where the local user owns both slots) the
    /// caller passes `nil` and we fold in both slots' shots so the
    /// accuracy / season-score values still reflect what was just played.
    ///
    /// `wasLocalWin` is `true` only for ONLINE wins — pass-and-play and
    /// iMessage wins aren't competitive against the global pool and
    /// don't touch the wins board.
    ///
    /// `includeSeasonScore` is `false` for SOLO rounds: a full solo
    /// round's total isn't comparable to threshold-capped 1v1 match
    /// scores, so solo never posts to the season-score board (accuracy,
    /// being a per-shot average, still applies).
    func submitMatchEnd(
        _ match: Match,
        localSlot: PlayerSlot?,
        wasLocalWin: Bool,
        includeSeasonScore: Bool = true
    ) async {
        guard isAuthenticated else { return }

        // Pull the local player's shots. With no slot match (pass-and-play),
        // fold BOTH slots together — the device-holder is both shooters.
        let shots: [Shot]
        let matchScore: Int
        if let slot = localSlot {
            shots = match.shotsByPlayer[slot] ?? []
            matchScore = match.score(for: slot)
        } else {
            shots = (match.shotsByPlayer[.one] ?? []) + (match.shotsByPlayer[.two] ?? [])
            matchScore = max(match.score(for: .one), match.score(for: .two))
        }

        // Accuracy — total score earned / max possible, in basis
        // points. Earlier this was `hits / total` where any
        // touched-the-target shot (score >= 1) counted as a hit; for
        // marksmen who almost never miss the paper entirely that
        // produced a flat 10 000 bp (100 %) for every player, which is
        // useless as a leaderboard signal. The new formula treats
        // "accuracy" as how close each shot landed to the bullseye on
        // average — a 10/10 match scores 10 000 bp, a 5/10 average
        // scores 5 000 bp, etc.
        //
        // X (score 11, the inner-X ring on Olympic targets) only
        // counts for tiebreaks, so clamp per-shot value to 10 here so
        // a string of Xs can't push the basis-point total above
        // 10 000.
        if let basisPoints = Self.accuracyBasisPoints(for: shots) {
            await submit(basisPoints, to: Self.accuracyLeaderboardID)
        }

        // Season high — best-score board, just push this match's total.
        // (Skipped for solo rounds — see `includeSeasonScore`.)
        if includeSeasonScore {
            await submit(matchScore, to: Self.seasonScoreLeaderboardID)
        }

        // Global wins — only on confirmed online wins.
        if wasLocalWin {
            await submitWin()
        }
    }

    /// Accuracy board value in basis points: per-shot score clamped to 10
    /// (the 11 X / 15-point bottle only break ties), summed, over the
    /// 10-per-shot maximum. Nil when there are no shots (nothing to post).
    static func accuracyBasisPoints(for shots: [Shot]) -> Int? {
        let total = shots.count
        guard total > 0 else { return nil }
        let totalScore = shots.reduce(0) { $0 + min(10, $1.score) }
        let maxPossible = total * 10
        let basisPoints = (totalScore * 10_000) / maxPossible
        return min(10_000, max(0, basisPoints))
    }

    /// Submit a completed SOLO round's full-round total to the universal
    /// solo board. All gating (solo? complete? eligible target mode?
    /// authenticated?) lives in `SoloLeaderboard.submit` — unauthenticated
    /// players and 11/15-scale rounds (animals, bottles) are skipped
    /// silently, and the local `SoloPersonalBests` store keeps working
    /// offline either way. Unlike `season.score` (which stays solo-free,
    /// see `includeSeasonScore`), this board's whole population is
    /// full-round totals, so the comparison is apples-to-apples. The board
    /// is BEST_SCORE so resubmitting lower totals is harmless.
    func submitSoloRound(_ match: Match) async {
        await SoloLeaderboard.submit(match: match, isAuthenticated: isAuthenticated) { boardID, score in
            await self.submit(score, to: boardID)
        }
    }

    enum GameCenterError: LocalizedError {
        case notAuthenticated
        var errorDescription: String? {
            switch self {
            case .notAuthenticated: return String(localized: "Sign into Game Center to play online.")
            }
        }
    }
}

extension TargetMode {
    /// Matchmaking pool separator for auto-match requests. Each target
    /// mode uses a disjoint `playerGroup` so Game Center can never pair a
    /// player into a mode they didn't ask for — which, combined with the
    /// age gate sanitising the requested mode, means a non-adult-verified
    /// user can't be auto-matched into a 3D Animals match. (Legacy
    /// pre-gate builds used the default group 0; those matches are
    /// additionally gated at decode time via `ContentGate.isMatchPlayable`.)
    var gameCenterPlayerGroup: Int {
        switch self {
        case .olympic:     return 1
        case .animalsOnly: return 2
        case .steelOnly:   return 3
        case .bottleBlast: return 4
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
