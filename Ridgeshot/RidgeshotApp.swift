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

    init() {
        #if DEBUG
        // XCUITest launch (`-UITestMode`): wipe persisted state and swap in
        // the stub age requester BEFORE any StateObject reads UserDefaults.
        // See UITestMode.swift. Compiled out of Release.
        if UITestMode.isActive {
            UITestMode.prepareLaunch()
            _session = StateObject(wrappedValue: GameSession(ageGate: UITestMode.makeAgeGateService()))
        }
        #endif
    }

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
                    #if DEBUG
                    if !UITestMode.isActive {
                        PackStore.shared.attachPlayerWon(PlayerWonEntitlement.make())
                        PackStore.shared.start()
                    }
                    #else
                    PackStore.shared.attachPlayerWon(PlayerWonEntitlement.make())
                    PackStore.shared.start()
                    #endif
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
                    session.handleDeepLink(url)
                }
                // Open the turn-event gate only while ACTIVE. `.inactive`
                // and `.background` both defer Game Center turn handling
                // so replay animations / SceneKit transactions / SFX
                // never start without foreground GPU access (the
                // background-replay crash).
                .onChange(of: scenePhase) { _, newPhase in
                    session.setScenePhaseActive(newPhase == .active)
                    #if DEBUG
                    if newPhase == .active, !UITestMode.isActive { Task { await PackStore.shared.refresh() } }
                    #else
                    if newPhase == .active { Task { await PackStore.shared.refresh() } }
                    #endif
                }
        }
    }
}
