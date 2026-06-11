import SwiftUI
import RidgeshotCore

@main
struct RidgeshotApp: App {

    @StateObject private var session = GameSession()
    @StateObject private var audio = AudioManager()
    @StateObject private var haptics = HapticsManager()
    @StateObject private var units = UnitsPreference()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(session)
                .environmentObject(session.ageGate)
                .environmentObject(audio)
                .environmentObject(haptics)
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
