import SwiftUI
import TetherKit
import RidgeshotCore

/// "Play with friends": host a lobby (link / QR) or join one by code, then play a
/// turn-based match against an iOS or web opponent. Game Center and iMessage
/// matches are separate and untouched.
struct CrossPlayView: View {
    let format: MatchFormat

    @EnvironmentObject private var session: GameSession
    var body: some View {
        if let model = session.crossPlay {
            CrossPlayLobbyScreen(model: model, onClose: close)
        } else {
            Color.clear.onAppear { session.returnToMenu() }
        }
    }

    private func close() { session.returnToMenu() }
}

private struct CrossPlayLobbyScreen: View {
    @ObservedObject var model: CrossPlayModel
    let onClose: () -> Void
    @EnvironmentObject private var haptics: HapticsManager

    var body: some View {
        ZStack {
            if !model.isOnline && !model.lobby.isConnected { offline } else { lobbyScreen }
        }
        .background(Color(white: 0.05).ignoresSafeArea())
        .task { model.begin() }
        .modifier(CrossPlayLobbyEvents(model: model))
    }

    private var lobbyScreen: some View {
        ZStack(alignment: .topLeading) {
            TetherKit.LobbyView(lobby: model.lobby, minimumPlayers: 2) {
                haptics.uiSelect()
                model.hostStart()
            }
            Button(action: onClose) {
                Image(systemName: "xmark.circle.fill").font(.title2).foregroundStyle(.secondary)
                    .padding(16)
            }
            .accessibilityLabel(Text("Close"))
            .accessibilityIdentifier("crossplay.close")

            VStack(spacing: 8) {
                Spacer()
                if let notice = model.notice, let text = notice.message {
                    Text(text)
                        .font(.footnote.weight(.semibold)).foregroundStyle(.red.opacity(0.9))
                        .multilineTextAlignment(.center)
                        .accessibilityIdentifier("crossplay.notice")
                }
                if model.lobby.isHost {
                    Text("\(model.format.displayName) · \(model.targetMode.displayName)")
                        .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        .accessibilityIdentifier("crossplay.setup")
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.bottom, 14).padding(.horizontal, 24)
        }
    }

    /// The rest of the app is offline-capable; only this mode needs a network.
    private var offline: some View {
        VStack(spacing: 14) {
            Image(systemName: "wifi.slash").font(.system(size: 44, weight: .semibold)).foregroundStyle(.secondary)
            Text("You're offline").font(.title2.weight(.bold))
            Text("Play with friends needs an internet connection. Everything else in Ridgeshot still works offline.")
                .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Button("Close", action: onClose).buttonStyle(.borderedProminent).padding(.top, 8)
                .accessibilityIdentifier("crossplay.offlineClose")
        }
        .padding(32)
        .accessibilityIdentifier("crossplay.offline")
    }
}

/// In-match status for an invite-by-link game: the opponent left, the connection
/// dropped, or a shot failed verification. Always offers a way out.
struct CrossPlayNoticeBanner: View {
    @ObservedObject var model: CrossPlayModel
    let onLeave: () -> Void

    var body: some View {
        // The lobby screen is gone once the match starts, so the banner (mounted for the
        // whole match) keeps forwarding roster / connection changes to the model.
        ZStack { content }
            .modifier(CrossPlayLobbyEvents(model: model))
    }

    @ViewBuilder private var content: some View {
        if let text = model.notice?.message {
            VStack {
                HStack(spacing: 10) {
                    Image(systemName: model.notice == .connectionLost ? "wifi.exclamationmark" : "exclamationmark.triangle.fill")
                    Text(text).font(.footnote.weight(.semibold)).multilineTextAlignment(.leading)
                    Spacer(minLength: 4)
                    if model.notice != .connectionLost {
                        Button("Leave", action: onLeave)
                            .font(.footnote.weight(.bold))
                            .buttonStyle(.bordered)
                            .accessibilityIdentifier("crossplay.banner.leave")
                    }
                }
                .padding(12)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .padding(.horizontal, 16).padding(.top, 60)
                Spacer()
            }
            .accessibilityIdentifier("crossplay.banner")
            .transition(.opacity)
        }
    }
}

/// Forwards the `@Observable` TetherKit lobby's changes to the model (which is an
/// ObservableObject), wherever the model's UI is currently on screen.
struct CrossPlayLobbyEvents: ViewModifier {
    @ObservedObject var model: CrossPlayModel

    func body(content: Content) -> some View {
        content
            .onChange(of: model.lobby.myId) { _, _ in model.myIdChanged() }
            .onChange(of: model.lobby.peers) { _, _ in model.rosterChanged() }
            .onChange(of: model.lobby.state) { _, _ in model.connectionChanged() }
    }
}

extension CrossPlayModel.Notice {
    var message: LocalizedStringKey? {
        switch self {
        case .opponentLeft: return "Your opponent left the match."
        case .shotRejected: return "A shot from your opponent didn't check out and was ignored."
        case .wrongGame: return "That lobby is playing a different game."
        case .needsAgeVerification: return "This match uses animal targets and needs age verification. Verify in Settings, then rejoin."
        case .connectionLost: return "Connection lost — reconnecting…"
        }
    }
}
