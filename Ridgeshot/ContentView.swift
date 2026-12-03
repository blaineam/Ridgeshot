import SwiftUI
import RidgeshotCore
import Foundation

/// Single-line diagnostic logger with millisecond timestamps. Calls go to
/// stdout, which Xcode captures live when the app is run via ⌘R.
@inline(__always)
func pinlog(_ tag: String) {
    let t = Date().timeIntervalSinceReferenceDate
    print(String(format: "[RIDGESHOT %.3f] %@", t, tag))
}

/// Main-thread hang watchdog. A background DispatchSourceTimer fires every
/// 1s and posts a heartbeat to the main queue. If the heartbeat doesn't
/// run within 2s of being posted, the main thread is hung — log a warning
/// from the background timer (so we get a record even when main is stuck).
enum MainThreadWatchdog {
    private static let queue = DispatchQueue(label: "com.blainemiller.ridgeshot.watchdog", qos: .utility)
    nonisolated(unsafe) private static var timer: DispatchSourceTimer?
    nonisolated(unsafe) private static var lastHeartbeat = Date().timeIntervalSinceReferenceDate

    static func start() {
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now() + 1, repeating: 1)
        t.setEventHandler {
            let now = Date().timeIntervalSinceReferenceDate
            let elapsed = now - lastHeartbeat
            if elapsed > 2.0 {
                print(String(format: "[RIDGESHOT %.3f] !!! MAIN THREAD HUNG for %.2fs", now, elapsed))
            }
            // Schedule next heartbeat to bump lastHeartbeat. If main is
            // hung, this won't run, and the next watchdog tick will see
            // the staleness.
            DispatchQueue.main.async {
                lastHeartbeat = Date().timeIntervalSinceReferenceDate
            }
        }
        t.resume()
        timer = t
    }
}

struct ContentView: View {

    @EnvironmentObject private var session: GameSession

    var body: some View {
        let _ = pinlog("ContentView.body route=\(routeName)")
        return ZStack {
            BackgroundGradient()
            // .transition(.identity) on every case + .animation(nil) tells
            // SwiftUI to swap route views WITHOUT any default fade. Without
            // these, SwiftUI keeps the outgoing view alive for the duration
            // of any transition animation — that was the 500ms ResultsView
            // lingering after Main Menu tap.
            switch session.route {
            case .menu:
                MainMenuView()
                    .transition(.identity)
            case .lobby(let format):
                LobbyView(format: format)
                    .transition(.identity)
            case .friends(let format):
                CrossPlayView(format: format)
                    .transition(.identity)
            case .leaderboard:
                LeaderboardView()
                    .transition(.identity)
            case .game(let match):
                GameView(initialMatch: match)
                    .id(match.id)
                    .transition(.identity)
            case .results(let match):
                ResultsView(match: match)
                    .transition(.identity)
            }

            // Route-transition fade overlay. Sits at ContentView level
            // (rather than inside GameView's body) so it PERSISTS while
            // the route swaps from .game → .results — without this
            // promotion the curtain disappeared the instant GameView
            // was removed and any delay before ResultsView painted read
            // as a "mostly black for ~30 s" gap. Animates in fast on
            // match end via `session.routeTransitionFading = true`,
            // then fades back out one runloop after `finishMatch` has
            // pushed `route = .results`.
            if session.routeTransitionFading {
                Color.black
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        .animation(nil, value: routeName)
        // No crossfade animation between routes. The animation looked
        // smooth but added perceived lag on the game-over buttons (the
        // tap "felt" frozen for the 0.18s the crossfade was running).
        // Snapping between views makes button taps respond instantly.
        //
        // Age-gated incoming match (iMessage bubble / Game Center turn
        // using 3D animal targets while the local user isn't verified
        // 18+). Targets can't be substituted -- both clients derive the
        // same stations from the shared seed + mode -- so we decline with
        // a clear message, offering the one-time verification when the
        // OS supports it (iOS 26.2+).
        .alert(
            "3D Animals match",
            isPresented: Binding(
                get: { session.blockedAnimalMatch != nil },
                set: { if !$0 { session.blockedAnimalMatch = nil } }
            )
        ) {
            if session.ageGate.canRequestVerification {
                Button("Verify Age") {
                    // Capture now: dismissing the alert clears
                    // `blockedAnimalMatch` before verification returns.
                    let blocked = session.blockedAnimalMatch
                    Task {
                        if await session.ageGate.requestAdultVerification() {
                            session.retryBlockedAnimalMatch(blocked)
                        }
                    }
                }
            }
            Button("Not Now", role: .cancel) {
                session.blockedAnimalMatch = nil
            }
        } message: {
            Text(session.ageGate.canRequestVerification
                 ? "This match uses 3D animal targets, which need a one-time 18+ age check. Verify to play, or ask your opponent for an Olympic, Steel Plates, or Bottle Blast match instead."
                 : "This match uses 3D animal targets, which aren't available on this device. Ask your opponent for an Olympic, Steel Plates, or Bottle Blast match instead.")
        }
        // Post-verification feedback for the blocked-match "Verify Age"
        // path (the Settings sheet carries its own copy of this alert for
        // its row). Success needs no alert — the blocked match simply
        // re-enters — but every other outcome explains itself: sub-18
        // bracket, declined sharing, "no age range on this Apple Account"
        // (with the Settings path to add one), or an app-config error —
        // instead of the old silent no-op that read as "it's broken".
        .alert(
            "Age Verification",
            isPresented: Binding(
                get: { session.ageGate.feedbackMessage != nil },
                set: { if !$0 { session.ageGate.clearLastOutcome() } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(session.ageGate.feedbackMessage ?? "")
        }
    }

    private var routeName: String {
        switch session.route {
        case .menu: return "menu"
        case .lobby: return "lobby"
        case .friends: return "friends"
        case .leaderboard: return "leaderboard"
        case .game: return "game"
        case .results: return "results"
        }
    }
}

struct BackgroundGradient: View {
    var body: some View {
        LinearGradient(
            colors: [Color(red: 0.05, green: 0.07, blue: 0.10),
                     Color(red: 0.10, green: 0.15, blue: 0.20)],
            startPoint: .top, endPoint: .bottom
        )
        .ignoresSafeArea()
    }
}
