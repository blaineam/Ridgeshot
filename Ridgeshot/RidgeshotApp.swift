import SwiftUI
import RidgeshotCore
import MillerKit

@main
struct RidgeshotApp: App {

    @StateObject private var session = GameSession()
    @StateObject private var audio = AudioManager()
    @StateObject private var haptics = HapticsManager()
    @StateObject private var units = UnitsPreference()
    // .game gates: 5 launches / 2 days / 5 completed matches.
    @StateObject private var rating = RatingManager(gates: .game)
    /// Scene-phase gate for Game Center turn events: while the app isn't
    /// active, turn events are queued (never starting SceneKit replays or
    /// audio from the background) and flushed on the next activation.
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(session)
                .environmentObject(session.ageGate)
                .environmentObject(audio)
                .environmentObject(haptics)
                .environmentObject(rating)
                .task { rating.recordLaunch() }
                .environmentObject(units)
                .preferredColorScheme(.dark)
                .task {
                    MainThreadWatchdog.start()
                    await session.bootstrap()
                    audio.startAmbient()
                }
                // Handle deep links from the iMessage extension. The
                // bubble's "Take my turn" button calls
                // `extensionContext?.open(URL(string: "ridgeshot://match?payload=<base64>"))`
                // which lands here. We decode the base64-encoded Match
                // from the URL and route to .game(match) with iMessage
                // origin so GameView's post-shot flow bounces back to
                // Messages.
                .onOpenURL { url in
                    handleDeepLink(url)
                }
                // Open the turn-event gate only while ACTIVE. `.inactive`
                // and `.background` both defer Game Center turn handling
                // so replay animations / SceneKit transactions / SFX
                // never start without foreground GPU access (the
                // background-replay crash).
                .onChange(of: scenePhase) { _, newPhase in
                    session.setScenePhaseActive(newPhase == .active)
                }
        }
    }

    private func handleDeepLink(_ url: URL) {
        guard url.scheme == "ridgeshot" else { return }
        guard url.host == "match" else { return }
        // Route through MatchPayloadCodec so both compressed (current)
        // and legacy raw-JSON-base64 payloads decode. The codec handles
        // either format transparently.
        guard let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let payload = comps.queryItems?.first(where: { $0.name == "payload" })?.value,
              let match = MatchPayloadCodec.decode(payload) else {
            return
        }
        session.enterIMessageMatch(match)
    }
}
