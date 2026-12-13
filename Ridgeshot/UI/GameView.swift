import SwiftUI
import SceneKit
import simd
import RidgeshotCore

struct GameView: View {

    @EnvironmentObject private var session: GameSession
    @EnvironmentObject private var audio: AudioManager
    @EnvironmentObject private var haptics: HapticsManager

    let initialMatch: Match
    @State private var match: Match
    @State private var shotEngine: ShotEngine?
    @State private var displayLink: DisplayLinkBridge?
    @State private var sightZoomed = false
    @State private var bulletFlying = false
    @State private var lastShot: Shot?
    @State private var showEndSummary = false
    @State private var resetNonce = 0
    @State private var scorePopup: ScorePopup?
    @State private var slowMo = false
    @State private var hapticStageMarker: ShotStage = .idle
    @State private var showTutorial = false
    /// Non-nil while the user is on the "Pass to <next shooter>" screen in a
    /// local match. Blocks setupNextShot until they tap Ready.
    @State private var awaitingHandoffTo: PlayerSlot?

    /// Opponent's most-recent shot at the CURRENT station, queued for
    /// cinematic replay before the local player gets to aim. Set in
    /// `setupNextShot` whenever there's an unseen opponent shot at
    /// `(endIndex, shotIndex)`; cleared by `MarksmanSceneView`'s
    /// `onReplayDone` callback. The local player's aim / fire controls
    /// are locked while non-nil so they can't release into the middle
    /// of the replay.
    @State private var replayShot: Shot?
    /// Set of Shot ids the local player has already watched as
    /// opponent replays, so re-mounting GameView (e.g. after coming
    /// back from a tutorial / Settings sheet) doesn't replay the same
    /// shot twice.
    @State private var replayedShotIDs: Set<UUID> = []

    /// True while the local player has just completed their turn in an
    /// iMessage-originated match and we're showing the "Send your turn
    /// back via Messages" CTA. Cleared when the user navigates away.
    @State private var pendingIMessageReturn: Bool = false

    // (The previous in-GameView `routingToResults` fade has moved up to
    // ContentView via `GameSession.routeTransitionFading` so the curtain
    // can span the .game → .results route swap. See ContentView for the
    // overlay site, and `handleShotLanded` below for the trigger.)

    init(initialMatch: Match) {
        self.initialMatch = initialMatch
        _match = State(initialValue: initialMatch)
    }

    var body: some View {
        ZStack {
            // Loading splash — rendered IMMEDIATELY on mount so the rematch /
            // online-match tap gets visible confirmation before the heavy
            // SceneKit scene init runs. The engine is created on the next
            // runloop tick via setupNextShot()'s onAppear, so SwiftUI gets at
            // least one frame to paint this splash before the main thread
            // is taxed by MarksmanScene/SCNView allocation.
            if shotEngine == nil {
                LoadingSplash()
            }

            if let engine = shotEngine {
                MarksmanSceneView(
                    engine: engine,
                    fireTrigger: bulletFlying,
                    shot: lastShot,
                    resetNonce: resetNonce,
                    shooterRifleColorHex: match.player(at: match.currentShooter).rifleColorHex,
                    shooterTrailColorRaw: match.player(at: match.currentShooter).trailColorRaw,
                    onImpactSFX: { [weak audio = audio] score, target in
                        audio?.playImpact(score: score, target: target)
                    },
                    onShotLanded: handleShotLanded,
                    replayShot: replayShot,
                    opponentTrailColorRaw: match.player(at: match.currentShooter.opponent).trailColorRaw,
                    onReplayReleaseSFX: { [weak audio = audio] in audio?.playRelease() },
                    onReplayDone: {
                        if let r = replayShot { replayedShotIDs.insert(r.id) }
                        replayShot = nil
                    }
                )
                .ignoresSafeArea()
                .scaleEffect(slowMo ? 1.05 : 1.0)
                .animation(.easeOut(duration: 0.5), value: slowMo)

                HUDView(
                    match: match,
                    engine: engine,
                    sightZoomed: $sightZoomed
                )
                .opacity(showTutorial ? 0.35 : 1.0)

                // Sight overlay — peep aperture and pins driven by engine.stage
                // internally. Hit-testing is managed per-element inside ReticleView so
                // the pin picker buttons receive taps while the rest passes through.
                ReticleView(engine: engine)

                RifleControlOverlay(
                    engine: engine,
                    sightZoomed: $sightZoomed,
                    onFire: handleFire
                )
                // Disable taps ONLY for online / iMessage matches when
                // it's the opponent's turn. Pass-and-play always keeps
                // the controls live — both players share the device, so
                // whichever slot is the active shooter, the touches
                // belong to whoever's holding the phone.
                .allowsHitTesting(!shouldLockControls)
                .opacity(shouldLockControls ? 0.0 : 1.0)
                .onChange(of: engine.stage) { _, newStage in
                    handleStageChange(newStage)
                }

                if let popup = scorePopup {
                    ScorePopupView(popup: popup)
                        .allowsHitTesting(false)
                        // No transition — same iOS 26 SwiftUI lag pattern
                        // that caused the 500ms main menu hold. Identity
                        // transition = instant appear/disappear.
                        .transition(.identity)
                }

                if let replay = replayShot {
                    OpponentReplayBanner(
                        opponentName: match.player(at: match.currentShooter.opponent).displayName,
                        score: replay.score,
                        opponentTint: Color(BulletTrailColor(rawValue: match.player(at: match.currentShooter.opponent).trailColorRaw)?.uiColor ?? UIColor.systemYellow)
                    )
                    .allowsHitTesting(false)
                    .transition(.identity)
                }
            }

            if showEndSummary {
                EndSummaryOverlay(match: match) {
                    showEndSummary = false
                    // End summary already serves as a natural handoff — in a
                    // local match, follow it with the per-shot pass screen
                    // unless the match just ended.
                    if isLocalMatch && !match.isComplete {
                        awaitingHandoffTo = match.currentShooter
                    } else {
                        setupNextShot()
                    }
                }
            }

            // Pass-and-play handoff — local matches only. Blocks setupNextShot
            // until the device-holder confirms.
            if let slot = awaitingHandoffTo {
                HandoffOverlay(player: match.player(at: slot)) {
                    haptics.uiSelect()
                    awaitingHandoffTo = nil
                    setupNextShot()
                }
                .transition(.opacity)
            }

            // Online (Game Center) waiting-for-opponent overlay. Shows
            // when the local player has submitted their turn and we're
            // waiting on the opponent. The opponent's turn will arrive
            // via GKLocalPlayerListener → handleGameCenterTurnEvent and
            // bump the route's match value, which clears this state.
            if isOnlineMatch && !isLocalTurn && !match.isComplete && shotEngine != nil {
                WaitingForOpponentOverlay(opponentName: opponentName,
                                          live: session.matchOrigin == .crossPlay) {
                    // "Back to menu" — user can leave the waiting screen
                    // without losing the match; it stays alive in Game
                    // Center and they'll be notified when their opponent
                    // plays.
                    haptics.uiSelect()
                    DispatchQueue.main.async {
                        session.returnToMenu()
                    }
                }
                .transition(.opacity)
            }

            // Invite-by-link status (opponent left, connection lost, shot rejected).
            if session.matchOrigin == .crossPlay, let model = session.crossPlay {
                CrossPlayNoticeBanner(model: model) { session.returnToMenu() }
            }

            // iMessage post-turn handoff — local player completed their
            // shot, now they need to send the bubble back. The CTA opens
            // Messages so they can pick the conversation; the extension
            // reads the pending payload from App Group storage.
            if isIMessageMatch && pendingIMessageReturn {
                IMessageReturnOverlay {
                    // Open Messages app — the extension will activate and
                    // show the "Send your turn" CTA based on the App
                    // Group payload we just wrote.
                    if let url = URL(string: "messages://") {
                        UIApplication.shared.open(url)
                    }
                    DispatchQueue.main.async {
                        session.returnToMenu()
                    }
                }
                .transition(.opacity)
            }

            if showTutorial, let engine = shotEngine {
                TutorialOverlay(engine: engine, onDismiss: {
                    session.completeTutorial()
                    showTutorial = false
                })
            }

            // Back button - small corner exit
            GeometryReader { geo in
            VStack {
                HStack {
                    Button {
                        haptics.uiSelect()
                        // Defer the route change so the button's tap-state
                        // can render before SwiftUI starts the menu compose.
                        DispatchQueue.main.async {
                            session.returnToMenu()
                        }
                    } label: {
                        Image(systemName: "xmark")
                            .font(.body.bold())
                            .frame(width: 32, height: 32)
                            // Opaque tinted fill — was .ultraThinMaterial.
                            .background(Color.black.opacity(0.55))
                            .clipShape(Circle())
                            .foregroundStyle(.white)
                    }
                    .accessibilityIdentifier("game.close")
                    .padding(.leading, PlayLayout.closeLeading(geo.size))
                    .padding(.top, PlayLayout.closeTop(geo.size))
                    Spacer()
                }
                Spacer()
            }
            }
        }
        .onAppear {
            showTutorial = !session.tutorialSeen
            DispatchQueue.main.async {
                setupNextShot()
            }
        }
        .onChange(of: session.route) { _, newRoute in
            // When the GK turn listener fires for an opponent's move,
            // GameSession sets `route = .game(updatedMatch)` for the SAME
            // match.id. SwiftUI keeps THIS GameView alive (because the
            // `.id(match.id)` modifier sees the same id), so our
            // @State match doesn't auto-update — sync it here, then
            // re-seed the ShotEngine if it's now the local player's turn.
            guard case .game(let routed) = newRoute, routed.id == match.id else { return }
            // Only act on a genuine update (different state, e.g. opponent
            // recorded a shot or end advanced).
            guard routed.endIndex != match.endIndex
                    || routed.shotIndex != match.shotIndex
                    || routed.shotsByPlayer != match.shotsByPlayer
                    || routed.currentShooter != match.currentShooter else { return }
            match = routed
            // If it's now the local player's turn, build a fresh engine
            // for the new station so they can draw immediately.
            if isLocalTurn && !routed.isComplete {
                setupNextShot()
            }
        }
        .onDisappear {
            displayLink?.invalidate()
            displayLink = nil
            shotEngine = nil
            lastShot = nil
            scorePopup = nil
        }
    }

    /// aimProgress 0…1 derived from the engine's stage — drives the ReticleView's
    /// aperture and pin scale.
    private func aimProgressValue(for stage: ShotStage) -> Double {
        switch stage {
        case .idle, .fired: return 0
        case .raising(let p): return Double(p)
        case .holding, .overheld: return 1
        }
    }

    /// True when this match was created via "Pass-and-play" (the second
    /// player slot is the local-challenger sentinel). Online matches have a
    /// real Game Center player ID for player 2.
    private var isLocalMatch: Bool {
        match.player2.id == Player.localChallenger.id
    }

    /// True when this match's origin is `.gameCenter` — drives the
    /// post-shot flow (call `endTurn` instead of `setupNextShot`) and
    /// the "Waiting for opponent" overlay.
    private var isOnlineMatch: Bool {
        session.matchOrigin == .gameCenter || session.matchOrigin == .crossPlay
    }

    /// True when this match was opened from an iMessage bubble. After an
    /// shot lands we stash the updated payload and surface a "Send turn
    /// back" CTA instead of advancing locally.
    private var isIMessageMatch: Bool {
        session.matchOrigin == .iMessage
    }

    /// The local player's Game Center / iMessage id (whichever's
    /// authenticated). Used to compute whose turn it is in the match.
    /// Falls back to `session.localPlayer.id` if Game Center isn't
    /// authenticated — keeps pass-and-play matches working.
    private var localPlayerId: String {
        if session.matchOrigin == .crossPlay, let id = session.crossPlay?.localPlayerId { return id }
        return session.gameCenter.localPlayer?.id ?? session.localPlayer.id
    }

    /// True iff it's the local player's turn to shoot. Always true for
    /// pass-and-play (Match.isLocalTurn returns true when neither slot's
    /// id matches the local player — the device is the shared "shooter").
    private var isLocalTurn: Bool {
        match.isLocalTurn(localPlayerId: localPlayerId)
    }

    /// Should the rifle controls be locked because it's the opponent's turn?
    ///
    /// ONLY applies to online / iMessage matches — in pass-and-play, BOTH
    /// players shoot from the same device, so the rifle is always available
    /// regardless of which slot is the current shooter. Without this gate,
    /// player 2 in a pass-and-play match would have their controls hidden
    /// because `Match.localPlayerSlot(matching:)` resolves to `.one` (the
    /// local user built player1) and `isLocalTurn` reads as false the
    /// moment the match advances `currentShooter` to `.two`. That was the
    /// "player 2 can never take their first turn" lockup.
    private var shouldLockControls: Bool {
        if replayShot != nil { return true }
        guard isOnlineMatch || isIMessageMatch else { return false }
        return !isLocalTurn
    }

    /// Display name of the opponent — the player whose slot is NOT the
    /// local player's. Used in the "Waiting for opponent" overlay.
    private var opponentName: String {
        guard let slot = match.localPlayerSlot(matching: localPlayerId) else {
            return match.player2.displayName
        }
        return match.player(at: slot.opponent).displayName
    }

    private func setupNextShot() {
        if match.isComplete {
            session.finishMatch(match)
            return
        }
        guard let station = MatchEngine.currentStation(for: match) else {
            session.finishMatch(match)
            return
        }
        // Screenshot captures hold the scope picture indefinitely with a
        // near-still reticle, so a slow simulator can't miss the window and
        // capture the post-shot lane view instead.
        let baseConfig: ShotConfig = session.screenshotShowsRig
            ? ShotConfig(aimRampDuration: 25, holdToOverheld: 600, baseSwayRadiusMeters: 0, swayGrowthPerSecond: 0)
            : session.screenshotAutoScope
            ? ShotConfig(holdToOverheld: 600, baseSwayRadiusMeters: 0, swayGrowthPerSecond: 0)
            : .default
        #if DEBUG
        // UI tests: sway-free, never auto-releases (UITestMode.swift).
        let config = UITestMode.isActive ? UITestMode.shotConfig : baseConfig
        #else
        let config = baseConfig
        #endif
        let engine = ShotEngine(
            station: station,
            endIndex: match.endIndex,
            shotIndex: match.shotIndex,
            config: config,
            // Cross-play shots run on the pure fixed-step sim so the opponent can re-simulate them.
            deterministicSeed: session.matchOrigin == .crossPlay ? ShotNet.shotSeed(for: match) : nil
        )
        shotEngine = engine
        lastShot = nil
        bulletFlying = false
        sightZoomed = false
        scorePopup = nil
        hapticStageMarker = .idle
        // Reset the landing-guard for the next shot, otherwise the next handleShotLanded
        // would bail out as a duplicate.
        processedLandingForShot = nil

        displayLink?.invalidate()
        displayLink = DisplayLinkBridge { engine.tick() }
        resetNonce += 1

        // Queue the opponent's most-recent shot for cinematic replay
        // before the local player aims. This used to only fire when
        // the opponent's last shot was at the SAME (endIndex,
        // shotIndex) — which meant only the second shooter at each
        // station saw a replay. The first shooter (Player A, who
        // always opens each new shot index under the current
        // alternating rules) never saw Player B's previous turn.
        //
        // Now we replay the opponent's most-recent shot whenever
        // there IS one and the user hasn't watched it yet. The scene
        // coordinator temporarily swaps its target/station to the
        // replayed shot's station so the cinematic plays at the
        // right distance/target/wind, then swaps back to the
        // current-turn station before the player aims.
        let oppSlot = match.currentShooter.opponent
        #if DEBUG
        // UI tests opt in to the cinematic per test (`-UITestReplay YES`).
        let suppressReplay = session.isScreenshotMode || (UITestMode.isActive && !UITestMode.replayEnabled)
        #else
        let suppressReplay = session.isScreenshotMode
        #endif
        if let candidate = match.shotsByPlayer[oppSlot]?.last,
           !replayedShotIDs.contains(candidate.id),
           !suppressReplay {
            replayShot = candidate
        } else {
            replayShot = nil
        }

        // App Store screenshot capture path: auto-drive the engine into
        // the scope-picture state so the snapshot taken ~6 s later shows
        // the reticle on target rather than the lane view.
        if session.screenshotShowsRig {
            // Slow raise: the rifle is in view, unzoomed, ~30% up at capture.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { engine.beginAim() }
        }
        if session.screenshotAutoScope {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                engine.beginAim()
                // Cancel the per-shot anchor offset so the crosshair sits
                // on the target (sway is zeroed in screenshot mode).
                engine.aimAdjustTarget = -engine.sightOffset
            }
            // Keep re-centring for a few seconds so the scope circle ends up
            // dead centre however the anchor offset settles.
            for tick in 1...16 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5 + Double(tick) * 0.5) {
                    engine.aimAdjustTarget = -engine.sightOffset
                }
            }
        }
    }

    private func handleStageChange(_ stage: ShotStage) {
        // Granular haptic cues + auto sight zoom on full draw.
        switch (hapticStageMarker, stage) {
        case (.idle, .raising):
            haptics.aimStarted()
        case (.raising, .holding):
            haptics.holdingReached()
            withAnimation(.easeInOut(duration: 0.25)) { sightZoomed = true }
        case (.holding, .overheld):
            haptics.overheldWarning()
        default:
            break
        }
        switch stage {
        case .idle, .fired, .raising:
            if sightZoomed { withAnimation(.easeInOut(duration: 0.18)) { sightZoomed = false } }
        case .holding, .overheld:
            if !sightZoomed { withAnimation(.easeInOut(duration: 0.25)) { sightZoomed = true } }
        }
        // Overdraw auto-release safety: if the engine fired the shot on its own
        // (player held past holdToOverheld + 1s without lifting), the touch-up
        // handler may never run. Detect the .fired stage here and trigger the
        // bullet-flight flow exactly once.
        if case .fired = stage,
           !bulletFlying,
           let engine = shotEngine,
           let auto = engine.completedShot,
           lastShot?.id != auto.id {
            startBulletFlight(for: auto)
        }
        hapticStageMarker = stage
    }

    private func handleFire() {
        guard let engine = shotEngine else { return }
        // If the engine has already auto-fired (overdraw), use its stored shot;
        // otherwise pull a new one via release().
        let shot: Shot
        if let already = engine.completedShot, lastShot?.id != already.id, !bulletFlying {
            shot = already
        } else if let manual = engine.fire() {
            shot = manual
        } else {
            return
        }
        // Per-shot diagnostic logging stripped for the perf pass. It was
        // useful while diagnosing the reticle/bullet alignment bug but now
        // every release fired 10+ print()s plus 9 String(format:) calls
        // on the main thread — contributing to the "tap feels frozen"
        // perception on iPhone 17 Pro Max. If we need this again, gate
        // it behind a #if DEBUG flag or a runtime toggle.
        startBulletFlight(for: shot)
    }

    private func startBulletFlight(for shot: Shot) {
        haptics.shotFired()
        audio.playRelease()
        bulletFlying = true
        lastShot = shot
        if shot.score >= 8 {
            slowMo = true
        }
        // Safety fallback: force-advance if SCNAction completion is somehow missed.
        let snapshotShot = shot
        DispatchQueue.main.asyncAfter(deadline: .now() + 7.5) {
            if self.bulletFlying && self.lastShot?.id == snapshotShot.id {
                pinlog("startBulletFlight 7.5s watchdog FIRED — forcing landed")
                self.handleShotLanded()
            }
        }
    }

    @State private var processedLandingForShot: UUID?

    private func handleShotLanded() {
        guard let shot = lastShot else { return }
        // Idempotent: protect against the fallback firing after a real completion.
        guard processedLandingForShot != shot.id else { return }
        processedLandingForShot = shot.id

        // Impact SFX: for cinematic shots (score >= 8, triggers
        // follow-cam) the impact sound was already played at the
        // bullet's arrival moment via MarksmanSceneView's onImpactSFX
        // closure. For non-cinematic shots (the camera doesn't
        // follow), play here at score-landing time — the user can't
        // perceptually distinguish landing-from-score-show at long
        // range without a close-up.
        if shot.score < 8 {
            audio.playImpact(score: shot.score, target: shot.station.target)
        }
        haptics.shotLanded(score: shot.score)

        // Per-shot leaderboards — fires the longest-shot and (when
        // applicable) the Olympic ten-ring boards. Always a local shot:
        // `handleShotLanded` is only invoked when THIS device just
        // released, so it's never an opponent's online turn even when
        // the match origin is `.gameCenter`. Pass-and-play counts BOTH
        // shooters as the local player (same device, same Game Center
        // identity), which is the right behaviour for these boards too.
        // Pack ranges fix distance and wind, so their shots never reach the
        // boards (see `Match.countsForGlobalBoards`).
        let landedShot = shot
        if match.countsForGlobalBoards {
            Task { @MainActor in
                await session.gameCenter.submitShot(landedShot)
            }
        }

        let recordedScript = shotEngine?.recordedScript ?? []
        let endBefore = match.endIndex
        match = MatchEngine.recordShot(shot, in: match)
        let endChanged = match.endIndex > endBefore

        // Defer scorePopup assignment to the next runloop tick so SwiftUI
        // can finish processing the match @State change before another
        // @State change starts. (Retained from the freeze-diagnosis pass —
        // splitting the state updates over two runloop ticks empirically
        // resolved the late-shot freeze.)
        let popupScore = shot.score
        DispatchQueue.main.async {
            scorePopup = ScorePopup(score: popupScore, isMax: popupScore >= 10)
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
            scorePopup = nil
            slowMo = false
        }

        let isEndBoundary = endChanged && !match.isComplete
        let nowComplete = match.isComplete

        // The instant we know this shot ended the match, raise the
        // ContentView-level black curtain. Unlike the older in-GameView
        // overlay it stays painted through the entire .game → .results
        // route swap, so SwiftUI's SceneKit teardown + ResultsView
        // compose work is HIDDEN regardless of how long either takes.
        // The curtain is dropped by GameSession.finishMatch one runloop
        // tick after `route = .results` so ResultsView gets a frame to
        // paint underneath.
        if nowComplete {
            withAnimation(.easeIn(duration: 0.18)) {
                session.routeTransitionFading = true
            }
        }

        let landedShotID = shot.id
        // For the completed-match path, route to .results IMMEDIATELY
        // on the same runloop tick. The curtain is already up at this
        // point, so the SwiftUI rebuild + SceneKit teardown happen
        // behind black — no perceived delay, no "mostly black for 30s"
        // gap. Non-final shots keep the 0.6 s wait so the score popup
        // gets its full read.
        let postShotDelay: TimeInterval = nowComplete ? 0.0 : 0.6
        DispatchQueue.main.asyncAfter(deadline: .now() + postShotDelay) {
            if nowComplete {
                // **No more pre-teardown of shotEngine / SCN.** The earlier
                // implementation nilled shotEngine here to "pre-clear heavy
                // state before the route change" — but on Ridgeshot's
                // 850 m-radius scenery (15× Pinline's) that immediately
                // triggered SwiftUI to remove MarksmanSceneView IN PLACE,
                // and dismantleUIView ran synchronously on main BEFORE the
                // route swap could fire. Result was a static LOADING RANGE
                // splash + a frozen main thread for 15-20 s while the SCN
                // node tree shut down. We now leave the engine + display
                // link alone — only audio is stopped — and let
                // session.finishMatch swap the route. SwiftUI removes
                // GameView as part of the route swap, dismantleUIView runs
                // THEN (behind the ContentView-level curtain we raised at
                // recordShot time), and the off-main scene release inside
                // releaseSceneOffMain keeps the node-tree dealloc off main.
                audio.stopAmbient()
                // For online matches, submit the final turn to Game Center
                // BEFORE routing to results so the opponent gets the
                // final state via the listener. For iMessage matches,
                // stash the final payload + show the return CTA. Local
                // matches go straight to results.
                if isOnlineMatch {
                    let finalMatch = match
                    Task { @MainActor in
                        await session.submitOnlineTurn(finalMatch, shot: landedShot, script: recordedScript)
                        session.finishMatch(finalMatch)
                    }
                } else if isIMessageMatch {
                    // Save final payload + bounce to Messages. The
                    // JSON encode happens off-main so it doesn't
                    // contend with the route-swap compose.
                    let finalMatch = match
                    Task.detached(priority: .utility) {
                        IMessageMatchBridge.savePendingTurn(finalMatch)
                    }
                    pendingIMessageReturn = true
                } else {
                    DispatchQueue.main.async {
                        session.finishMatch(match)
                    }
                }
            } else if isEndBoundary {
                showEndSummary = true
            } else if isOnlineMatch {
                // ONE shot = ONE online turn. Hand off to opponent.
                // The opponent's response will arrive via the GK turn
                // listener, which decodes the updated match and re-routes
                // back to .game(updatedMatch).
                let landedMatch = match
                Task { @MainActor in
                    await session.submitOnlineTurn(landedMatch, shot: landedShot, script: recordedScript)
                    // Live (invite-by-link) match: keep the engine so the
                    // "Waiting for opponent" overlay shows instead of the
                    // loading splash; the opponent's shot re-seeds it.
                    if session.matchOrigin == .crossPlay { return }
                    // Drop the in-flight engine. The "Waiting for
                    // opponent" overlay shows because !isLocalTurn.
                    displayLink?.invalidate()
                    displayLink = nil
                    shotEngine = nil
                    lastShot = nil
                    scorePopup = nil
                }
            } else if isIMessageMatch {
                // ONE shot = ONE iMessage turn. Save the payload and
                // surface the "Send your turn" CTA. The actual bubble
                // send happens in the extension when the user re-opens
                // the conversation. The save runs through a
                // synchronous JSONEncoder — push it off-main so it
                // doesn't compete with the route-swap compose on the
                // main thread.
                let pendingMatch = match
                Task.detached(priority: .utility) {
                    IMessageMatchBridge.savePendingTurn(pendingMatch)
                }
                displayLink?.invalidate()
                displayLink = nil
                shotEngine = nil
                lastShot = nil
                scorePopup = nil
                pendingIMessageReturn = true
            } else if isLocalMatch {
                awaitingHandoffTo = match.currentShooter
            } else {
                setupNextShot()
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4.0) {
            // Recovery: if we're still stuck on this shot's landing (shotEngine still
            // points at the released engine, no new engine created), force-progress.
            let stillStuck: Bool
            if let stage = self.shotEngine?.stage, case .fired = stage {
                stillStuck = self.shotEngine?.completedShot?.id == landedShotID
            } else {
                stillStuck = false
            }
            if stillStuck {
                if self.match.isComplete {
                    self.session.finishMatch(self.match)
                } else if !self.showEndSummary {
                    self.setupNextShot()
                }
            }
        }
    }
}

// MARK: - Score popup model + view

struct ScorePopup: Identifiable {
    let id = UUID()
    let score: Int
    let isMax: Bool

    var label: String {
        if score == 0 { return String(localized: "MISS") }
        if score == 11 { return "X" }
        return "\(score)"
    }
    var color: Color {
        switch score {
        case 11, 10: return .yellow
        case 9, 8: return .red
        case 7, 6: return .blue
        case 0: return .gray
        default: return .white
        }
    }
}

struct ScorePopupView: View {
    let popup: ScorePopup
    // No internal animations — they were suspected to be holding the
    // main thread across many shots and contributing to the late freeze.
    // Popup just appears at its final position.
    private let lift: CGFloat = 40

    var body: some View {
        VStack {
            Text(popup.label)
                .accessibilityIdentifier("game.scorePopup")
                .font(.system(size: popup.isMax ? 140 : 96, weight: .black, design: .rounded))
                .foregroundStyle(popup.color)
                .shadow(color: popup.color.opacity(0.7), radius: popup.isMax ? 36 : 18)
                .offset(y: -lift)
            if popup.isMax {
                Text("BULLSEYE")
                    .font(.title3.bold())
                    .foregroundStyle(.yellow)
                    .padding(.top, -8)
                    .offset(y: -lift)
            }
        }
    }
}

// MARK: - Loading splash

/// Lightweight splash rendered during the moment between GameView mounting
/// and ShotEngine + MarksmanScene becoming ready. Pure SwiftUI — no SceneKit,
/// no heavy work — so it can paint instantly on the same frame as the
/// rematch / start-match button tap. Without this, the user perceives the
/// route change as a 1-2 second freeze while SwiftUI is busy allocating the
/// SCN scene tree before any pixel of the new screen is painted.
struct LoadingSplash: View {
    @State private var spin = false
    private let brass = Color(red: 0.78, green: 0.95, blue: 0.20)

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.06, green: 0.10, blue: 0.22),
                    Color(red: 0.15, green: 0.22, blue: 0.42)
                ],
                startPoint: .top, endPoint: .bottom
            )
            .ignoresSafeArea()

            VStack(spacing: 22) {
                // Reticle ring + spinning indicator — references the in-game scope.
                ZStack {
                    Circle()
                        .stroke(brass, lineWidth: 4)
                        .frame(width: 84, height: 84)
                        .shadow(color: brass.opacity(0.6), radius: 18)
                    Image(systemName: "arrow.up")
                        .font(.system(size: 32, weight: .heavy))
                        .foregroundStyle(.white)
                        .rotationEffect(.degrees(spin ? 360 : 0))
                }

                Text("LOADING RANGE")
                    .font(.system(size: 13, weight: .heavy, design: .rounded))
                    .tracking(5)
                    .foregroundStyle(.white.opacity(0.75))
                    .accessibilityIdentifier("game.loading")
            }
        }
        .onAppear {
            withAnimation(.linear(duration: 1.4).repeatForever(autoreverses: false)) {
                spin = true
            }
        }
    }
}

// MARK: - DisplayLink bridge

final class DisplayLinkBridge {
    private var link: CADisplayLink?
    private let target: BridgeTarget
    init(tick: @escaping () -> Void) {
        let t = BridgeTarget(block: tick)
        self.target = t
        let l = CADisplayLink(target: t, selector: #selector(BridgeTarget.fire))
        // Throttle to 30 fps. ShotEngine.tick publishes 3-4 properties
        // on every fire (sightOffset, aimAdjust, holdSeconds, stage)
        // and every SwiftUI view that observes the engine
        // (ReticleView, RifleControlOverlay, HUDView, MarksmanSceneView)
        // re-runs its body for each batch. At 60 fps that's ~240
        // body re-evaluations per second across the four observers,
        // which on a complex SceneKit-loaded main thread caused the
        // multi-second stalls the user reported ("freezes and then
        // recovers a couple seconds later"). 30 fps gives sway the
        // same animation cadence visually (the eye doesn't track
        // sub-30 Hz sway differences) and halves the SwiftUI cost.
        // SceneKit's own render loop still runs at the screen's
        // native refresh rate, so the scope picture itself stays
        // smooth — only the @Published thrash is throttled.
        l.preferredFrameRateRange = CAFrameRateRange(minimum: 20, maximum: 30, preferred: 30)
        l.add(to: .main, forMode: .common)
        self.link = l
    }
    func invalidate() { link?.invalidate(); link = nil }
}

private final class BridgeTarget: NSObject {
    private let block: () -> Void
    init(block: @escaping () -> Void) { self.block = block }
    @objc func fire() { block() }
}

// MARK: - Opponent shot replay banner

/// **Loud, full-width ribbon** shown while the opponent's previous
/// shot at this station is being cinematically replayed, plus a
/// translucent screen border tinted with the opponent's tracer
/// colour. The combination reads unmistakably as "you are watching,
/// not shooting" — the user explicitly asked for this to be obvious
/// after the earlier compact-chip version was too subtle and they
/// felt they could miss it and accidentally try to draw mid-replay.
///
/// The HUD-style top ribbon names the opponent and shows the score
/// they pulled. The bottom ribbon hammers home "WATCHING — controls
/// are locked." The screen border is the opponent's tracer hue with
/// a long-period pulse so the user reads the colour-coded "this is
/// their shot" cue at a glance.
struct OpponentReplayBanner: View {
    let opponentName: String
    let score: Int
    let opponentTint: Color

    @State private var pulse: Bool = false

    private var scoreLabel: String {
        if score == 0 { return String(localized: "MISS") }
        if score == 11 { return "X" }
        return "\(score)"
    }

    var body: some View {
        ZStack {
            // Letterbox-style border tinted with the opponent's colour
            // so the entire screen reads as "their replay". Corner
            // radius matches the device's display radius (notched /
            // Dynamic Island iPhones have ~55 pt rounded corners, the
            // iPad has ~25 pt) so the border tracks the screen edge
            // continuously instead of letting the device mask cut the
            // square corners off. The 1.4 s pulse is gentle enough to
            // read as "in progress" without strobing.
            RoundedRectangle(cornerRadius: DeviceScreenCorner.radius,
                             style: .continuous)
                .stroke(opponentTint.opacity(pulse ? 0.85 : 0.45), lineWidth: 6)
                .ignoresSafeArea()
                .animation(.easeInOut(duration: 1.4).repeatForever(autoreverses: true),
                           value: pulse)

            VStack(spacing: 0) {
                // Push the ribbon down past the HUD's top row (the
                // PlayerScoreChip + EndPill block) so it sits in a
                // dedicated horizontal band of its own. The earlier
                // build pinned the ribbon to the top edge and it
                // overlapped the score chips on every device.
                // Spacing tuned for iPhone safe-area top + HUD
                // chip height (~110 pt) — iPads have more
                // headroom so the visual gap reads as intentional.
                Spacer().frame(height: 130)
                // Pick black or white text dynamically so the
                // ribbon stays readable on any opponent tint —
                // white-fletching opponents would otherwise get
                // invisible "white-on-white" text on the gradient.
                let ribbonText = opponentTint.bestReadableForeground
                HStack(spacing: 12) {
                    Image(systemName: "play.rectangle.fill")
                        .font(.system(size: 22, weight: .bold))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("REPLAY — \(opponentName.uppercased())'S LAST SHOT")
                            .font(.system(size: 12, weight: .heavy, design: .rounded))
                            .tracking(2)
                            .foregroundStyle(ribbonText)
                        Text("Score: \(scoreLabel)")
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                            .foregroundStyle(ribbonText.opacity(0.85))
                    }
                    Spacer()
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
                .background(
                    LinearGradient(
                        colors: [opponentTint.opacity(0.95), opponentTint.opacity(0.7)],
                        startPoint: .leading, endPoint: .trailing
                    )
                )
                .foregroundStyle(ribbonText)
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .padding(.horizontal, 12)

                Spacer()

                // **"Watching" pill rendered DOWN where the aim bar
                // normally sits.** Earlier it floated above the
                // bottom HUD chips (StationInfoCard / WindReadout)
                // — the user explicitly asked to move it out of
                // that band. The RifleControlOverlay hides itself
                // during replay so the bottom is empty and the
                // perfect spot for the status pill.
                HStack(spacing: 10) {
                    Image(systemName: "eye.fill")
                        .font(.system(size: 14, weight: .bold))
                    Text("WATCHING — Controls locked")
                        .font(.system(size: 13, weight: .heavy, design: .rounded))
                        .tracking(1.5)
                        .accessibilityIdentifier("game.replayBanner")
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 22)
                .padding(.vertical, 10)
                .background(Color.black.opacity(0.7))
                .clipShape(Capsule())
                .overlay(Capsule().stroke(opponentTint.opacity(0.8), lineWidth: 1.5))
                .padding(.bottom, 28)
            }
        }
        .onAppear { pulse = true }
    }
}

// MARK: - Waiting-for-opponent overlay (Game Center turn-based)

/// Shown after the local player submits their shot over Game Center.
/// Blocks RifleControlOverlay until the opponent ends their turn — at
/// which point GKLocalPlayerListener fires and the game advances.
///
/// Provides a "Back to menu" CTA so the user can leave the waiting
/// screen without forfeiting the match; the match stays alive in
/// Game Center and they'll be pulled back via push when it's their
/// turn again.
struct WaitingForOpponentOverlay: View {
    let opponentName: String
    /// Live (invite-by-link) matches resume the moment the opponent fires and
    /// can't be left and resumed later, so the copy differs.
    var live: Bool = false
    let onBackToMenu: () -> Void

    private let brass = Color(red: 0.78, green: 0.95, blue: 0.20)

    var body: some View {
        ZStack {
            Color.black.opacity(0.82).ignoresSafeArea()

            VStack(spacing: 28) {
                Text("WAITING FOR OPPONENT")
                    .font(.system(size: 13, weight: .heavy, design: .rounded))
                    .tracking(5)
                    .foregroundStyle(.white.opacity(0.7))

                Image(systemName: "hourglass")
                    .font(.system(size: 64, weight: .bold))
                    .foregroundStyle(brass)
                    .shadow(color: brass.opacity(0.5), radius: 18)

                VStack(spacing: 6) {
                    Text(opponentName)
                        .font(.system(size: 28, weight: .black, design: .rounded))
                        .foregroundStyle(.white)
                        .accessibilityIdentifier("waiting.opponent")
                    Text("is taking their turn")
                        .font(.system(size: 15, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.7))
                    Text(live ? "Your turn starts the moment they fire."
                              : "You'll be notified when it's your shot.")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.55))
                        .padding(.top, 6)
                }

                Button(action: onBackToMenu) {
                    HStack(spacing: 8) {
                        Image(systemName: "chevron.left")
                        Text(live ? "Leave match" : "Back to menu")
                    }
                    .font(.system(size: 16, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 28)
                    .padding(.vertical, 14)
                    .background(Color.white.opacity(0.12))
                    .clipShape(Capsule())
                    .overlay(Capsule().stroke(Color.white.opacity(0.25), lineWidth: 1))
                }
                .accessibilityIdentifier("waiting.backToMenu")
                .padding(.top, 10)
            }
            .padding(40)
        }
        .transition(.opacity)
    }
}

// MARK: - iMessage return overlay

/// Shown after the local player completes their shot in an iMessage-
/// originated match. Tells them their turn is ready to send and routes
/// back to Messages so the extension can insert the new bubble.
struct IMessageReturnOverlay: View {
    let onSendBack: () -> Void

    private let brass = Color(red: 0.78, green: 0.95, blue: 0.20)

    var body: some View {
        ZStack {
            Color.black.opacity(0.82).ignoresSafeArea()

            VStack(spacing: 26) {
                Text("TURN COMPLETE")
                    .font(.system(size: 13, weight: .heavy, design: .rounded))
                    .tracking(5)
                    .foregroundStyle(.white.opacity(0.7))
                    .accessibilityIdentifier("imessageReturn.title")

                Image(systemName: "paperplane.fill")
                    .font(.system(size: 56, weight: .bold))
                    .foregroundStyle(brass)
                    .shadow(color: brass.opacity(0.55), radius: 18)

                VStack(spacing: 6) {
                    Text("Send your turn back")
                        .font(.system(size: 22, weight: .black, design: .rounded))
                        .foregroundStyle(.white)
                    Text("Open Messages, return to the conversation, and tap the Ridgeshot app to send your updated turn.")
                        .font(.footnote)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.white.opacity(0.7))
                        .padding(.horizontal, 18)
                }

                Button(action: onSendBack) {
                    HStack(spacing: 10) {
                        Image(systemName: "message.fill")
                        Text("Open Messages")
                    }
                    .font(.system(size: 18, weight: .heavy, design: .rounded))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 32)
                    .padding(.vertical, 14)
                    .background(
                        LinearGradient(colors: [brass, brass.opacity(0.75)],
                                       startPoint: .top, endPoint: .bottom)
                    )
                    .clipShape(Capsule())
                    .shadow(color: brass.opacity(0.55), radius: 14)
                }
                .accessibilityIdentifier("imessageReturn.openMessages")
                .padding(.top, 6)
            }
            .padding(40)
        }
        .transition(.opacity)
    }
}

// MARK: - Pass-and-play handoff overlay

/// Shown between shots in a local match — tells the device-holder to pass to
/// the next shooter, with a rifle-colour preview so it's instantly obvious who's
/// up. The "Ready" button advances the game (loads the next ShotEngine).
struct HandoffOverlay: View {
    let player: Player
    let onReady: () -> Void

    @State private var pulse: CGFloat = 1.0

    var body: some View {
        ZStack {
            // Dim the live game so the overlay reads as a "stop here" screen.
            Color.black.opacity(0.82)
                .ignoresSafeArea()

            VStack(spacing: 28) {
                Text("PASS THE DEVICE")
                    .font(.system(size: 14, weight: .heavy, design: .rounded))
                    .tracking(6)
                    .foregroundStyle(.white.opacity(0.7))

                // Big avatar circle in the next shooter's **trail
                // colour** (the customisable preference) so the user
                // sees their actual pick, not the slot-default rifle
                // hex. Avatar foreground picks black or white
                // dynamically so light tints (amber, white) don't
                // produce invisible white-on-white avatars.
                let trailColor = (BulletTrailColor(rawValue: player.trailColorRaw) ?? .amber).swiftUIColor
                ZStack {
                    Circle()
                        .fill(trailColor)
                        .frame(width: 132, height: 132)
                        .shadow(color: trailColor.opacity(0.55), radius: 28)
                    Image(systemName: player.avatarSymbol)
                        .font(.system(size: 70, weight: .black))
                        .foregroundStyle(trailColor.bestReadableForeground)
                }
                .scaleEffect(pulse)
                // Removed .repeatForever pulse animation — SwiftUI's
                // repeatForever animations have been causing main-thread
                // contention / freezes on iOS 26 (same pattern as the
                // MainMenu sun rotation). Avatar is now static. If we want
                // it pulsing back later, drive it with a CADisplayLink or
                // a TimelineView instead.

                VStack(spacing: 6) {
                    Text(player.displayName)
                        .font(.system(size: 30, weight: .black, design: .rounded))
                        .foregroundStyle(.white)
                        .accessibilityIdentifier("handoff.player")
                    Text("is up next")
                        .font(.system(size: 16, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.7))
                }

                Button(action: onReady) {
                    HStack(spacing: 10) {
                        Image(systemName: "scope")
                        Text("I'm Ready")
                    }
                    .font(.system(size: 18, weight: .heavy, design: .rounded))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 36)
                    .padding(.vertical, 16)
                    .background(
                        LinearGradient(
                            colors: [Color(red: 0.78, green: 0.95, blue: 0.20),
                                     Color(red: 0.55, green: 0.78, blue: 0.10)],
                            startPoint: .top, endPoint: .bottom
                        )
                    )
                    .clipShape(Capsule())
                    .shadow(color: Color(red: 0.78, green: 0.95, blue: 0.20).opacity(0.6), radius: 16)
                }
                .accessibilityIdentifier("handoff.ready")
                .padding(.top, 8)
            }
            .padding(40)
        }
        .transition(.opacity)
    }
}
