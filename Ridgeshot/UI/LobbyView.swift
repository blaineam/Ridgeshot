import SwiftUI
import RidgeshotCore

/// Hosts the Game Center turn-based lobby. The lobby itself is
/// `GKTurnBasedMatchmakerViewController` (Apple's native UI), wrapped in
/// `TurnBasedLobbyView`. When the matchmaker hands us a match, we navigate to
/// `.game(match)`. When the user cancels or hits an error, we go back to the
/// menu and surface any error in a tiny banner.
struct LobbyView: View {

    let format: MatchFormat

    @EnvironmentObject private var session: GameSession
    @State private var errorMessage: String?

    var body: some View {
        ZStack {
            if !session.gameCenter.isAuthenticated {
                // Not signed in — can't show the matchmaker. Bounce out with
                // an inline message instead of presenting a half-loaded modal.
                signInRequired
            } else {
                TurnBasedLobbyView(
                    format: format,
                    localPlayer: session.localPlayer,
                    // Age-gate-sanitised: a non-verified user always seeds
                    // a non-animal mode no matter what the stored pref says.
                    targetMode: session.effectiveTargetMode,
                    onMatchSelected: { match, gkMatch in
                        // Hand BOTH refs through — the GK match reference
                        // is what GameView uses to call `endTurn` after each
                        // shot. Previously this was discarded, which meant
                        // online matches played out entirely locally and
                        // never reached the opponent.
                        session.enterOnlineMatch(match, gkMatch: gkMatch)
                    },
                    onCancelled: {
                        session.route = .menu
                    },
                    onError: { err in
                        errorMessage = err.localizedDescription
                        // Bounce back so the user isn't stuck on a blank screen.
                        session.route = .menu
                    }
                )
                .ignoresSafeArea()
            }

            if let msg = errorMessage {
                VStack {
                    Spacer()
                    Text(msg)
                        .font(.footnote.bold())
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(Color.black.opacity(0.65))
                        .foregroundStyle(.red)
                        .clipShape(Capsule())
                        .padding(.bottom, 40)
                }
            }
        }
    }

    private var signInRequired: some View {
        VStack(spacing: 20) {
            Image(systemName: "person.crop.circle.badge.exclamationmark")
                .font(.system(size: 60))
                .foregroundStyle(.orange)
            Text("Sign in to Game Center")
                .font(.title2.bold())
                .accessibilityIdentifier("lobby.signIn.title")
            Text("Open the Game Center app to sign in, then come back.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
            Button("Back to Menu") { session.route = .menu }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("lobby.backToMenu")
        }
        .padding(40)
    }
}
