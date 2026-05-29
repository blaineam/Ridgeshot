import SwiftUI
import RidgeshotCore

struct ResultsView: View {

    @EnvironmentObject private var session: GameSession
    @EnvironmentObject private var audio: AudioManager
    let match: Match

    var body: some View {
        VStack(spacing: 28) {
            Spacer()
            Text(headline)
                .font(.system(size: 38, weight: .black, design: .rounded))
                .multilineTextAlignment(.center)
                .foregroundStyle(LinearGradient(colors: [.yellow, .orange], startPoint: .top, endPoint: .bottom))
                .shadow(color: .orange.opacity(0.4), radius: 18)

            HStack(spacing: 40) {
                ScoreColumn(player: match.player1, score: match.score(for: .one), isWinner: match.outcome == .player1Won)
                ScoreColumn(player: match.player2, score: match.score(for: .two), isWinner: match.outcome == .player2Won)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("ENDS")
                    .font(.caption2.bold())
                    .foregroundStyle(.white.opacity(0.6))
                    .padding(.horizontal)
                Text("Each end is a group of \(match.format.arrowsPerEnd) arrows. \(match.format.endsCount) ends per match.")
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
                Button {
                    // Defer the route change one runloop tick so SwiftUI
                    // can render the button's tap-highlight feedback BEFORE
                    // the heavy GameView mount work (ArcheryScene init,
                    // ShotEngine setup, SCNView creation) blocks the main
                    // thread. Without this defer, the tap "feels frozen"
                    // because UIKit hasn't drawn the tap state yet by the
                    // time we start ~hundreds of ms of compose work.
                    let captured = match
                    // Music was paused at match end (to keep the
                    // procedural loop scheduler from contending with
                    // ResultsView compose). Restart it for the new match.
                    audio.startAmbient()
                    DispatchQueue.main.async {
                        session.rematch(from: captured)
                    }
                } label: {
                    Label("Rematch", systemImage: "arrow.triangle.2.circlepath")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                }
                .buttonStyle(.borderedProminent)

                Button("Main menu") {
                    // Same deferred pattern as Rematch — let the button
                    // tap render before SwiftUI re-evaluates MainMenuView.
                    // Restart the ambient music (paused at match end).
                    audio.startAmbient()
                    DispatchQueue.main.async {
                        session.returnToMenu()
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
            }
            .padding(.horizontal, 32)
            Spacer().frame(height: 24)
        }
        // iPad cap — the score columns + per-end strip + rematch buttons read
        // as a centred panel instead of stretching the full iPad width.
        .iPadCenteredColumn(width: iPadAdapt.wideContentWidth)
    }

    private var headline: String {
        // Use "won!" so "You won!" / "Challenger won!" / "Alice won!" all read
        // naturally. "X wins" with a singular subject is fine ("Challenger
        // wins") but breaks for "You wins".
        switch match.outcome {
        case .player1Won: return "\(match.player1.displayName) won!"
        case .player2Won: return "\(match.player2.displayName) won!"
        case .tiedAwaitingShootOff: return "Sudden death!"
        case .inProgress: return "Match suspended"
        }
    }
}

private struct ScoreColumn: View {
    let player: Player
    let score: Int
    let isWinner: Bool
    var body: some View {
        VStack {
            Image(systemName: player.avatarSymbol).font(.title)
            Text(player.displayName).font(.caption.bold())
            Text("\(score)")
                .font(.system(size: 44, weight: .black, design: .rounded))
                .foregroundStyle(isWinner ? .yellow : .white)
        }
    }
}

private struct EndRow: View {
    let match: Match
    let end: Int
    var body: some View {
        let p1Arrows = arrows(for: .one)
        let p2Arrows = arrows(for: .two)
        HStack {
            Text("End \(end + 1)").font(.caption.monospaced()).frame(width: 54, alignment: .leading)
            HStack(spacing: 4) {
                ForEach(p1Arrows.indices, id: \.self) { i in
                    Text("\(p1Arrows[i])").font(.caption2.monospaced())
                        .frame(width: 18, height: 18)
                        .background(ringColor(for: p1Arrows[i]))
                        .clipShape(Circle())
                }
            }
            Spacer()
            HStack(spacing: 4) {
                ForEach(p2Arrows.indices, id: \.self) { i in
                    Text("\(p2Arrows[i])").font(.caption2.monospaced())
                        .frame(width: 18, height: 18)
                        .background(ringColor(for: p2Arrows[i]))
                        .clipShape(Circle())
                }
            }
        }
    }

    private func arrows(for slot: PlayerSlot) -> [Int] {
        let shots = match.shotsByPlayer[slot] ?? []
        return shots
            .filter { $0.endIndex == end }
            .sorted { $0.arrowIndex < $1.arrowIndex }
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
/// user has no way to map "yellow = 10 or 11" without prior archery knowledge.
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
