import SwiftUI
@preconcurrency import GameKit
import RidgeshotCore

/// SwiftUI wrapper around `GKTurnBasedMatchmakerViewController` — that's
/// Apple's native turn-based lobby: shows the player's pending matches,
/// matches waiting on them, lets them invite friends, kick off a quick match,
/// and remove old matches.
///
/// Why a UIKit wrapper: `GKTurnBasedMatchmakerViewController` is a UIKit
/// controller meant to be presented modally. We host a transparent
/// `UIViewController` that presents it on first appear — when the matchmaker
/// dismisses, we fire the corresponding closure (`onMatchSelected` or
/// `onCancelled`) so the SwiftUI side can update the route.
struct TurnBasedLobbyView: UIViewControllerRepresentable {

    let format: MatchFormat
    let localPlayer: Player
    /// Seeder's target preference — bakes into the seeded `Match`
    /// payload so the joiner inherits the same target kind even if
    /// their device's SharedDefaults pick differs.
    let targetMode: TargetMode
    let onMatchSelected: (Match, GKTurnBasedMatch) -> Void
    let onCancelled: () -> Void
    let onError: (Error) -> Void

    func makeUIViewController(context: Context) -> Host {
        let host = Host()
        host.coordinator = context.coordinator
        return host
    }

    func updateUIViewController(_ uiViewController: Host, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(
            format: format,
            localPlayer: localPlayer,
            targetMode: targetMode,
            onMatchSelected: onMatchSelected,
            onCancelled: onCancelled,
            onError: onError
        )
    }

    // MARK: - Host

    /// Transparent placeholder VC. On first appear it instantiates and presents
    /// the matchmaker. Re-presenting after dismissal is the SwiftUI parent's
    /// job (i.e. routing back to .lobby).
    final class Host: UIViewController {
        weak var coordinator: Coordinator?
        private var didPresent = false

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            guard !didPresent, let coordinator = coordinator else { return }
            didPresent = true

            let request = GKMatchRequest()
            request.minPlayers = 2
            request.maxPlayers = 2
            request.defaultNumberOfPlayers = 2
            // Disjoint auto-match pools per target mode — see
            // `TargetMode.gameCenterPlayerGroup`.
            request.playerGroup = coordinator.targetMode.gameCenterPlayerGroup

            let vc = GKTurnBasedMatchmakerViewController(matchRequest: request)
            vc.turnBasedMatchmakerDelegate = coordinator
            coordinator.matchmakerVC = vc
            present(vc, animated: true)
        }
    }

    // MARK: - Coordinator (matchmaker delegate)

    /// `@MainActor`-bound so the `Task { ... }` inside `didFind` inherits
    /// MainActor isolation. Without that, the Task closure is `@Sendable`
    /// and Swift 6 strict concurrency rejects capturing `self` and the
    /// non-Sendable `GKTurnBasedMatch`. GameKit already calls these
    /// delegate methods on the main thread anyway.
    @MainActor
    final class Coordinator: NSObject, GKTurnBasedMatchmakerViewControllerDelegate {
        let format: MatchFormat
        let localPlayer: Player
        let targetMode: TargetMode
        let onMatchSelected: (Match, GKTurnBasedMatch) -> Void
        let onCancelled: () -> Void
        let onError: (Error) -> Void

        weak var matchmakerVC: GKTurnBasedMatchmakerViewController?

        init(
            format: MatchFormat,
            localPlayer: Player,
            targetMode: TargetMode,
            onMatchSelected: @escaping (Match, GKTurnBasedMatch) -> Void,
            onCancelled: @escaping () -> Void,
            onError: @escaping (Error) -> Void
        ) {
            self.format = format
            self.localPlayer = localPlayer
            self.targetMode = targetMode
            self.onMatchSelected = onMatchSelected
            self.onCancelled = onCancelled
            self.onError = onError
        }

        // GameKit's GKTurnBasedMatchmakerViewControllerDelegate is declared
        // without explicit isolation but is delivered on the main thread.
        // We mark the conforming methods `nonisolated` and hop onto
        // MainActor at the top so the @MainActor Coordinator's stored
        // properties are accessible without crossing the actor boundary
        // implicitly (which Swift 6 strict concurrency rejects).
        nonisolated
        func turnBasedMatchmakerViewControllerWasCancelled(_ viewController: GKTurnBasedMatchmakerViewController) {
            MainActor.assumeIsolated {
                viewController.dismiss(animated: true) { [weak self] in
                    self?.onCancelled()
                }
            }
        }

        nonisolated
        func turnBasedMatchmakerViewController(_ viewController: GKTurnBasedMatchmakerViewController, didFailWithError error: any Error) {
            MainActor.assumeIsolated {
                viewController.dismiss(animated: true) { [weak self] in
                    self?.onError(error)
                }
            }
        }

        // The "didFind" callback was deprecated in iOS 14 but is still
        // delivered through iOS 17. The newer flow uses GKLocalPlayerListener;
        // we can adopt that later, but for one-shot lobby entry this is the
        // simplest path that works on all our supported OS versions.
        nonisolated
        func turnBasedMatchmakerViewController(_ viewController: GKTurnBasedMatchmakerViewController, didFind match: GKTurnBasedMatch) {
            MainActor.assumeIsolated {
                // Hydrate the GK match into our domain Match. saveCurrentTurn
                // for brand-new matches happens inside resolveMatch. Inside
                // a MainActor-isolated context the Task inherits MainActor
                // isolation — the closure is NOT @Sendable, so capturing
                // `match` (GKTurnBasedMatch, non-Sendable) and `self` is
                // safe.
                let format = self.format
                let localPlayer = self.localPlayer
                let targetMode = self.targetMode
                Task { [weak self] in
                    do {
                        let domainMatch = try await GameCenterManager
                            .resolveMatchStatic(match, format: format, localPlayer: localPlayer, targetMode: targetMode)
                        viewController.dismiss(animated: true) {
                            self?.onMatchSelected(domainMatch, match)
                        }
                    } catch {
                        viewController.dismiss(animated: true) {
                            self?.onError(error)
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Static bridge

/// Static entry point so non-MainActor contexts (the matchmaker delegate
/// callback) can resolve a match without juggling a captured manager
/// reference. Internally trampolines onto `@MainActor` to do the actual work.
extension GameCenterManager {
    static func resolveMatchStatic(
        _ gkMatch: GKTurnBasedMatch,
        format: MatchFormat,
        localPlayer: Player,
        targetMode: TargetMode = .olympic
    ) async throws -> Match {
        // Decode is pure data work — safe to do off-main.
        if let data = gkMatch.matchData, !data.isEmpty {
            return try JSONDecoder().decode(Match.self, from: data)
        }

        // Brand new match — seed it with an initial Match payload so
        // the opponent's side has state to render when they open the
        // bubble. Same deterministic / nil-guard rules as the instance
        // resolveMatch — both devices must converge on the same
        // player1/player2 mapping regardless of who opens first, and
        // we refuse to stamp the literal `"opponent"` placeholder
        // (which would break participant-vs-slot win attribution).
        guard let oppPlayer = gkMatch.participants
                .first(where: { $0.player?.gamePlayerID != localPlayer.id })?.player,
              !oppPlayer.gamePlayerID.isEmpty else {
            throw GameCenterError.notAuthenticated
        }
        let opponent = Player(
            id: oppPlayer.gamePlayerID,
            displayName: oppPlayer.displayName.isEmpty ? String(localized: "Opponent") : oppPlayer.displayName
        )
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
        let newMatch = Match(format: format, player1: p1, player2: p2, targetMode: targetMode)
        let data = try JSONEncoder().encode(newMatch)
        try await gkMatch.saveCurrentTurn(withMatch: data)
        return newMatch
    }
}
