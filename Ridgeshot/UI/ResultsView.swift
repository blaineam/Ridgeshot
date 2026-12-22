import MillerSuite
import SwiftUI
import GameKit
import RidgeshotCore
import MillerKit

struct ResultsView: View {

    @EnvironmentObject private var session: GameSession
    @EnvironmentObject private var audio: AudioManager
    @EnvironmentObject private var rating: RatingManager
    let match: Match

    @State private var didAppear = false

    var body: some View {
        VStack(spacing: 28) {
            Spacer()
            Text(headline)
                .font(.system(size: 38, weight: .black, design: .rounded))
                .multilineTextAlignment(.center)
                .foregroundStyle(LinearGradient(colors: [.yellow, .orange], startPoint: .top, endPoint: .bottom))
                .shadow(color: .orange.opacity(0.4), radius: 18)
                .accessibilityIdentifier("results.headline")

            if match.isSolo {
                // Solo summary: one score column + personal-best line.
                // `.player1Won` just means "round complete" here — no
                // WINNER badge, the comparison is against your own best.
                VStack(spacing: 10) {
                    ScoreColumn(player: match.player1, score: match.score(for: .one), isWinner: false, slotID: "p1")
                    if let solo = session.lastSoloResult {
                        if solo.isNewBest {
                            Text("NEW PERSONAL BEST")
                                .font(.system(size: 11, weight: .heavy, design: .rounded))
                                .tracking(2.5)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 4)
                                .foregroundStyle(.black)
                                .background(Color.yellow)
                                .clipShape(Capsule())
                                .accessibilityIdentifier("results.newBest")
                        } else {
                            Text("Personal best: \(solo.best)")
                                .font(.subheadline.bold())
                                .foregroundStyle(.white.opacity(0.75))
                                .accessibilityIdentifier("results.personalBest")
                        }
                    }
                    // Jump to the universal solo board this round just
                    // posted to. Only shown when the score actually went
                    // up (signed in + eligible target mode) so the sheet
                    // never opens on a board the round isn't on.
                    if session.gameCenter.isAuthenticated,
                       SoloLeaderboard.submission(for: match) != nil {
                        Button {
                            showSoloLeaderboard()
                        } label: {
                            Label("View Leaderboard", systemImage: "list.number")
                                .font(.subheadline.bold())
                        }
                        .buttonStyle(.bordered)
                        .tint(.yellow)
                        .accessibilityIdentifier("results.viewLeaderboard")
                    }
                }
            } else {
                HStack(spacing: 40) {
                    ScoreColumn(player: match.player1, score: match.score(for: .one), isWinner: match.outcome == .player1Won, slotID: "p1")
                    ScoreColumn(player: match.player2, score: match.score(for: .two), isWinner: match.outcome == .player2Won, slotID: "p2")
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("ENDS")
                    .font(.caption2.bold())
                    .foregroundStyle(.white.opacity(0.6))
                    .padding(.horizontal)
                Text("Each end is a group of \(match.format.shotsPerEnd) shots. \(match.format.endsCount) ends per match.")
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.55))
                    .padding(.horizontal)
                    .padding(.bottom, 2)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(0..<match.format.endsCount, id: \.self) { end in
                        EndRow(match: match, end: end)
                    }
                }
                .padding(.horizontal)
            }
            .frame(maxHeight: 200)

            ScoringLegend()

            Spacer()

            VStack(spacing: 12) {
                if session.matchOrigin == .crossPlay && !(session.crossPlay?.lobby.isHost ?? false) {
                    Text("Waiting for the host to start a rematch…")
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.7))
                        .accessibilityIdentifier("results.waitingHost")
                } else {
                Button {
                    // 1. Raise the ContentView-level fade IMMEDIATELY so
                    //    the user sees a curtain go up the moment they
                    //    tap — covers the heavy GameView mount work
                    //    (MarksmanScene init, ShotEngine setup, SCNView
                    //    allocation) which would otherwise read as a
                    //    static-results-screen freeze.
                    // 2. Defer the actual route change one runloop tick
                    //    so SwiftUI gets to paint the curtain before
                    //    starting the rebuild.
                    let captured = match
                    audio.startAmbient()
                    withAnimation(.easeIn(duration: 0.18)) {
                        session.routeTransitionFading = true
                    }
                    DispatchQueue.main.async {
                        session.rematch(from: captured)
                    }
                } label: {
                    Label(match.isSolo ? "Shoot again" : "Rematch",
                          systemImage: "arrow.triangle.2.circlepath")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("results.rematch")
                }

                Button("Main menu") {
                    // **Instant navigation, no curtain.** Rematch needs
                    // the fade-to-black overlay because mounting GameView
                    // triggers a heavy MarksmanScene init / SCN scene
                    // tree allocation that the curtain hides. Results →
                    // Menu is the opposite: MainMenuView is pure SwiftUI
                    // (no SceneKit, no SCN teardown) so the route swap
                    // settles in the same runloop tick the button is
                    // tapped. The previous curtain animation (180 ms
                    // fade-in + an async hop + 200 ms fade-out) was
                    // adding 400 ms+ of visible delay to a transition
                    // that's otherwise free.
                    audio.startAmbient()
                    session.returnToMenu()
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .accessibilityIdentifier("results.mainMenu")
            }
            .padding(.horizontal, 32)
            Spacer().frame(height: 24)
        }
        // iPad cap — the score columns + per-end strip + rematch buttons read
        // as a centred panel instead of stretching the full iPad width.
        .iPadCenteredColumn(width: iPadAdapt.wideContentWidth)
        .onAppear {
            guard !didAppear else { return }
            didAppear = true
            // Reaching results means a match was shot through to the end.
            rating.recordSignificantAction()
            PlansOffer.center.finishedSomething()
        }
        .requestReviewAfterSuccess(rating, when: didAppear && PlansOffer.center.mayAskForReview)
    }

    /// Open the system Game Center sheet focused on the universal solo
    /// board. iOS 18+: `GKAccessPoint.trigger(leaderboardID:)` — the modern
    /// replacement for GKGameCenterViewController; the system owns
    /// presentation and dismissal. iOS 17 fallback: present the classic
    /// GC view controller modally (same pattern as LeaderboardView).
    private func showSoloLeaderboard() {
        if #available(iOS 18.0, *) {
            GKAccessPoint.shared.trigger(
                leaderboardID: SoloLeaderboard.boardID,
                playerScope: .global,
                timeScope: .allTime
            ) {}
        } else {
            let gcVC = GKGameCenterViewController(
                leaderboardID: SoloLeaderboard.boardID,
                playerScope: .global,
                timeScope: .allTime
            )
            gcVC.gameCenterDelegate = SoloLeaderboardDismisser.shared
            UIApplication.shared.firstKeyWindow?.rootViewController?
                .present(gcVC, animated: true)
        }
    }

    private var headline: String {
        // Solo rounds have no winner — the headline is a completion call,
        // and the personal-best line below the score carries the stakes.
        if match.isSolo { return String(localized: "Round complete!") }
        // Use "won!" so "You won!" / "Challenger won!" / "Alice won!" all read
        // naturally. "X wins" with a singular subject is fine ("Challenger
        // wins") but breaks for "You wins".
        switch match.outcome {
        case .player1Won: return winnerHeadline(match.player1)
        case .player2Won: return winnerHeadline(match.player2)
        case .tiedAwaitingShootOff: return String(localized: "Sudden death!")
        case .inProgress: return String(localized: "Match suspended")
        }
    }

    /// "You won!" reads naturally in every language; a named winner needs
    /// the sentence built around the name ("%@ won!").
    private func winnerHeadline(_ player: Player) -> String {
        if player.displayName == String(localized: "You") || player.displayName == "You" {
            return String(localized: "You won!")
        }
        return String(localized: "\(player.displayName) won!")
    }
}

private struct ScoreColumn: View {
    let player: Player
    let score: Int
    let isWinner: Bool
    /// "p1" / "p2" — XCUITest identifier prefix (no visual effect).
    let slotID: String

    /// Player's chosen tracer / bullet-hole colour, used to tint
    /// their name + avatar so the results panel reads
    /// "your-colour vs their-colour" instead of two anonymous
    /// white labels. Falls back to white if the stored raw value
    /// doesn't decode.
    private var playerTint: Color {
        BulletTrailColor(rawValue: player.trailColorRaw)?.swiftUIColor ?? .white
    }

    var body: some View {
        VStack(spacing: 4) {
            // Avatar + name + score **always** render in the player's
            // chosen colour. The winner indicator is a separate "WINNER"
            // badge below the score, not a foreground colour switch on
            // the score itself — earlier builds re-tinted the score
            // gold for the winner, which broke the "this is my colour,
            // that's their colour" reading the user was relying on.
            Image(systemName: player.avatarSymbol)
                .font(.title)
                .foregroundStyle(playerTint)
                .shadow(color: playerTint.opacity(0.5), radius: 6)
            Text(player.displayName)
                .font(.caption.bold())
                .foregroundStyle(playerTint)
            Text("\(score)")
                .font(.system(size: 44, weight: .black, design: .rounded))
                .foregroundStyle(playerTint)
                .shadow(color: isWinner ? .yellow.opacity(0.55) : .clear, radius: 14)
                .accessibilityIdentifier("results.\(slotID).score")
            if isWinner {
                Text("WINNER")
                    .font(.system(size: 10, weight: .heavy, design: .rounded))
                    .tracking(2.5)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 3)
                    .foregroundStyle(.black)
                    .background(Color.yellow)
                    .clipShape(Capsule())
                    .padding(.top, 2)
                    .accessibilityIdentifier("results.\(slotID).winner")
            }
        }
    }
}

private struct EndRow: View {
    let match: Match
    let end: Int
    var body: some View {
        let p1Shots = shotScores(for: .one)
        let p2Shots = shotScores(for: .two)
        HStack {
            Text("End \(end + 1)").font(.caption.monospaced()).frame(width: 54, alignment: .leading)
                .accessibilityIdentifier("results.end.\(end + 1)")
            HStack(spacing: 4) {
                ForEach(p1Shots.indices, id: \.self) { i in
                    Text("\(p1Shots[i])").font(.caption2.monospaced())
                        .frame(width: 18, height: 18)
                        .background(ringColor(for: p1Shots[i]))
                        .clipShape(Circle())
                }
            }
            Spacer()
            HStack(spacing: 4) {
                ForEach(p2Shots.indices, id: \.self) { i in
                    Text("\(p2Shots[i])").font(.caption2.monospaced())
                        .frame(width: 18, height: 18)
                        .background(ringColor(for: p2Shots[i]))
                        .clipShape(Circle())
                }
            }
        }
    }

    private func shotScores(for slot: PlayerSlot) -> [Int] {
        let shots = match.shotsByPlayer[slot] ?? []
        return shots
            .filter { $0.endIndex == end }
            .sorted { $0.shotIndex < $1.shotIndex }
            .map(\.score)
    }

    private func ringColor(for score: Int) -> Color {
        switch score {
        case 11, 10: return .yellow
        case 9, 8: return .red
        case 7, 6: return .blue
        case 5, 4, 3: return .black.opacity(0.5)
        case 2, 1: return .white.opacity(0.4)
        default: return .gray.opacity(0.4)
        }
    }
}

/// Tiny key explaining the colour-coded score chips above. Without this, the
/// per-end coloured pills in EndRow are just numbers on coloured dots — the
/// user has no way to map "yellow = 10 or 11" without prior marksman knowledge.
private struct ScoringLegend: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("SCORING")
                .font(.caption2.bold())
                .foregroundStyle(.white.opacity(0.6))
            HStack(spacing: 10) {
                legendChip(label: "10–11", color: .yellow)
                legendChip(label: "8–9",   color: .red)
                legendChip(label: "6–7",   color: .blue)
                legendChip(label: "3–5",   color: .black.opacity(0.5))
                legendChip(label: "1–2",   color: .white.opacity(0.4))
            }
            Text("Higher score = closer to the bullseye. An X (11) only counts as 10 unless tiebreaking.")
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.55))
        }
        .padding(.horizontal)
    }

    private func legendChip(label: String, color: Color) -> some View {
        HStack(spacing: 4) {
            Circle()
                .fill(color)
                .frame(width: 12, height: 12)
            Text(label)
                .font(.caption2.monospaced())
                .foregroundStyle(.white.opacity(0.75))
        }
    }
}

/// Dismissal delegate for the iOS 17 fallback presentation of the solo
/// leaderboard (`GKGameCenterViewController` needs an explicit delegate or
/// its Done button does nothing). Singleton because the delegate property
/// on the GC view controller is weak — something has to own the reference
/// for the lifetime of the sheet.
private final class SoloLeaderboardDismisser: NSObject, GKGameCenterControllerDelegate {
    static let shared = SoloLeaderboardDismisser()
    func gameCenterViewControllerDidFinish(_ gc: GKGameCenterViewController) {
        gc.presentingViewController?.dismiss(animated: true)
    }
}
