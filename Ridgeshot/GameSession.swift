import Foundation
import Combine
import SwiftUI
@preconcurrency import GameKit
import RidgeshotCore

/// Top-level app state: which screen, who's the local player, current match.
@MainActor
final class GameSession: ObservableObject {

    enum Route: Equatable {
        case menu
        case lobby(MatchFormat)
        /// "Play with friends": the invite-by-link lobby (TetherKit relay).
        case friends(MatchFormat)
        case leaderboard
        case game(Match)
        case results(Match)
    }

    /// How the current match was originated. Drives the post-shot flow:
    ///   * `.local` — pass-and-play on one device. After each shot, show
    ///     handoff overlay between shooters.
    ///   * `.gameCenter` — turn-based online via GKTurnBasedMatch. After
    ///     each shot, call `endTurn` on the GK match and surface a
    ///     "Waiting on opponent" overlay.
    ///   * `.iMessage` — opened from a Ridgeshot bubble. After each shot,
    ///     stash the updated match in App Group storage and bounce the
    ///     user back to Messages to send the next bubble.
    enum MatchOrigin: Equatable {
        case local
        case gameCenter
        case iMessage
        /// Invite-by-link match over the Tether relay (iOS or web opponent).
        /// Post-shot flow mirrors `.gameCenter`; shots travel as re-simulatable scripts.
        case crossPlay
    }

    @Published var route: Route = .menu
    @Published var localPlayer: Player = .localGuest
    @Published var gameCenter = GameCenterManager()
    @Published var tutorialSeen: Bool = UserDefaults.standard.bool(forKey: "ridgeshot.tutorialSeen")

    /// True from the moment the final shot of a match lands until
    /// ResultsView has had a runloop tick to mount. Drives a ContentView-
    /// level black fade overlay that spans the route swap from
    /// `.game(_:)` → `.results(_:)`. Without this the overlay was
    /// inside GameView's body, so it disappeared the instant SwiftUI
    /// removed GameView — and any delay before ResultsView painted
    /// flashed the BackgroundGradient as a "mostly black for 30s" gap.
    /// Promoting the fade up to ContentView keeps the user looking at
    /// a solid black curtain through the entire transition.
    @Published var routeTransitionFading: Bool = false

    /// Origin of the currently-active match. Reset to `.local` whenever the
    /// user lands back on the main menu.
    @Published var matchOrigin: MatchOrigin = .local

    /// The live invite-by-link session (lobby + relay channel). Non-nil from
    /// "Play with friends" until the player leaves.
    @Published var crossPlay: CrossPlayModel?

    /// True when the screenshot capture wants the next shot to auto-drive
    /// the engine into the scope-picture (.holding) state. GameView reads
    /// this on engine creation and calls `engine.beginAim()` after a
    /// short delay so the DisplayLink can stabilise before the engine
    /// transitions raising → holding (~0.3 s).
    var screenshotAutoScope: Bool = false
    /// Pack-sheet artwork: hold the rifle mid-raise so its colours are visible.
    var screenshotShowsRig: Bool = false
    /// True iff the app was launched with `-ridgeshotScreenshotRoute`
    /// (i.e. the App Store capture script is running). Used to
    /// suppress the opponent-shot replay in gameplay routes —
    /// `game-olympic` / `game-animals` seed practice shots into
    /// `shotsByPlayer` so the HUD reads as a real mid-match, and
    /// without this gate `setupNextShot` would queue those seeded
    /// shots for cinematic replay and the capture would land on
    /// the WATCHING banner instead of the scope picture.
    var isScreenshotMode: Bool = false

    /// The Game Center match handle for the currently-active online match.
    /// Held strongly through the entire `.game` route so GameView can call
    /// `endTurn` on it after each shot. Nil for local / iMessage matches.
    var currentGKMatch: GKTurnBasedMatch?

    /// Age gate driving the animal-target content filter. Created here so
    /// every match-seeding path can consult it; RidgeshotApp injects it
    /// into the environment for the UI layer. Steel Plates / Bottle Blast /
    /// Olympic are NOT gated — only the hunting-style 3D animal mode.
    let ageGate: AgeGateService

    /// An incoming match (iMessage deep link or Game Center turn) that uses
    /// 3D animal targets while the local user is NOT adult-verified. We
    /// can't substitute targets — both clients derive identical stations
    /// from the shared seed + mode — so the match is held here and the UI
    /// surfaces a decline-or-verify alert instead of entering the game.
    /// The origin + GK handle ride along so a successful verification can
    /// resume the match exactly as it would have entered originally.
    struct BlockedAnimalMatch {
        let match: Match
        let origin: MatchOrigin
        let gkMatch: GKTurnBasedMatch?
    }
    @Published var blockedAnimalMatch: BlockedAnimalMatch?

    /// Outcome of the most recently completed SOLO round — score, the
    /// stored personal best after recording, and whether this round set
    /// it. Published so ResultsView can render the solo summary. Nil
    /// whenever the last completed match wasn't solo.
    struct SoloResult: Equatable {
        let score: Int
        let best: Int
        let isNewBest: Bool
    }
    @Published var lastSoloResult: SoloResult?

    /// Local personal-best store for solo rounds, keyed per format +
    /// target mode. Solo scores deliberately do NOT feed the Game Center
    /// season-score (single-match) leaderboard: 1v1 matches end early at
    /// the win threshold so their totals top out just past it, while a
    /// solo round plays the full shot count — the scores aren't
    /// comparable.
    private let soloBests: SoloPersonalBests

    /// Local preference for what kind of targets new matches use. Saved to
    /// UserDefaults so it sticks across launches; the actual mode of an
    /// in-flight match lives on `Match.targetMode` so both clients agree.
    @Published var preferredTargetMode: TargetMode {
        didSet {
            UserDefaults.standard.set(preferredTargetMode.rawValue, forKey: Self.targetModeKey)
        }
    }
    private static let targetModeKey = "ridgeshot.preferredTargetMode"

    /// The target mode every NEW match actually uses: the stored preference
    /// run through the age gate, so a non-verified user always seeds a
    /// non-animal mode regardless of what an old install left in
    /// UserDefaults.
    var effectiveTargetMode: TargetMode {
        ContentGate.sanitizedTargetMode(preferredTargetMode, isAdultVerified: ageGate.isAdultVerified)
    }

    /// The curated range the player picked for NEW matches, or nil for the
    /// free random range. Only used when the pack is unlocked and any age
    /// gate allows it (`effectiveRange`); the saved pick is never rewritten
    /// when a pack locks, so it comes back with the pack.
    @Published var preferredRange: PackID? {
        didSet {
            if let preferredRange {
                UserDefaults.standard.set(preferredRange.rawValue, forKey: Self.rangeKey)
            } else {
                UserDefaults.standard.removeObject(forKey: Self.rangeKey)
            }
        }
    }
    private static let rangeKey = "ridgeshot.preferredRange"

    /// Pack source the range check reads; injectable for tests.
    var packStore: PackStore = .shared

    /// Range pack every NEW match started here uses: the saved pick, run
    /// through the age gate and the pack check. Only the player who CREATES
    /// a match needs the pack; incoming matches never call this.
    var effectiveRange: PackID? {
        let allowed = ContentGate.sanitizedRange(preferredRange, isAdultVerified: ageGate.isAdultVerified)
        guard PackAccess.canStartMatch(onRange: allowed, unlocked: packStore.unlocked) else { return nil }
        return allowed
    }

    /// Local bests for curated ranges, one per pack and format.
    static func rangeBests(for slug: String) -> SoloPersonalBests {
        SoloPersonalBests(keyPrefix: "ridgeshot.rangeBest.\(slug)")
    }

    /// The range a rematch may keep: the old one when it is still allowed for
    /// the local player, else the free random range.
    func rangeForNewMatch(from match: Match) -> String? {
        let pack = match.rangePack.flatMap(PackID.init(rawValue:))
        let allowed = ContentGate.sanitizedRange(pack, isAdultVerified: ageGate.isAdultVerified)
        return PackAccess.canStartMatch(onRange: allowed, unlocked: packStore.unlocked) ? allowed?.rawValue : nil
    }

    init(
        ageGate: AgeGateService? = nil,
        soloBests: SoloPersonalBests = SoloPersonalBests(keyPrefix: "ridgeshot.solo.personalBest")
    ) {
        // Default created here (not as a default argument) so the
        // MainActor-isolated AgeGateService init runs in this isolated
        // context; tests/previews can still inject a mocked service.
        self.ageGate = ageGate ?? AgeGateService()
        self.soloBests = soloBests
        let raw = UserDefaults.standard.string(forKey: Self.targetModeKey)
        // Legacy stored value "standard" (from earlier mixed-mode versions)
        // and an absent setting both default to .olympic — the new "classic"
        // default.
        let resolved = TargetMode(rawValue: raw ?? "")
        let stored = (resolved == nil || raw == "standard") ? TargetMode.olympic : resolved!
        // Age-gate coercion: a stored 3D-Animals preference from before the
        // gate existed (or from a previously-verified state that no longer
        // holds) must not survive into a non-verified session.
        self.preferredTargetMode = ContentGate.sanitizedTargetMode(
            stored, isAdultVerified: self.ageGate.isAdultVerified)
        self.preferredRange = UserDefaults.standard.string(forKey: Self.rangeKey).flatMap(PackID.init(rawValue:))
    }

    func completeTutorial() {
        tutorialSeen = true
        UserDefaults.standard.set(true, forKey: "ridgeshot.tutorialSeen")
    }

    func resetTutorial() {
        tutorialSeen = false
        UserDefaults.standard.set(false, forKey: "ridgeshot.tutorialSeen")
    }

    func bootstrap() async {
        #if DEBUG
        // XCUITest launch: no Game Center auth, no turn listener — straight
        // to the requested deterministic route (GameSession+UITestMode.swift).
        if UITestMode.isActive {
            applyUITestLaunch()
            return
        }
        #endif
        // Screenshot-mode short circuit. The Tools/capture_screenshots.sh
        // script launches the app with `-ridgeshotScreenshotRoute <name>` so
        // we can fly directly to a specific screen for an App Store
        // capture, skipping the user-interaction needed to get there.
        // Recognised values: menu, lobby, game-olympic, game-animals,
        // results, waiting. If unset, this falls through to the normal
        // bootstrap path.
        if let screenshotRoute = UserDefaults.standard.string(forKey: "ridgeshotScreenshotRoute") {
            tutorialSeen = true   // suppress first-launch coachmarks
            applyScreenshotRoute(screenshotRoute)
            return
        }

        await gameCenter.authenticate()
        if let player = gameCenter.localPlayer {
            self.localPlayer = player
        }
        // Register the GameCenter turn-event listener once auth completes
        // so we can react when opponents end their turn (or when the user
        // launches the app from a Game Center push). The listener also
        // delivers "match removed" events so we can drop stale GK refs.
        // Events route through the scene-phase gate, NOT straight into
        // handling: GameKit delivers turn events while the app is
        // backgrounded, and handling one there started the opponent-shot
        // replay (SceneKit transactions + SFX) without foreground GPU
        // access — the background crash the user reported. The gate
        // defers them to the next didBecomeActive.
        gameCenter.registerTurnListener(onEvent: { [weak self] event in
            self?.turnEventGate.submit(event)
        })
    }

    // MARK: - Match lifecycle

    func startLocalMatch(format: MatchFormat) {
        // Stamp distinct trail colors on the two players so the
        // tracers + bullet holes are visually distinguishable. In
        // pass-and-play both players otherwise read the same device
        // SharedDefaults and would end up identical — the helper
        // forces P2 to contrast.
        var p1 = localPlayer
        var p2 = Player.localChallenger
        BulletTrailColor.stampDistinctColors(p1: &p1, p2: &p2)
        let match = Match(
            format: format,
            player1: p1,
            player2: p2,
            targetMode: effectiveTargetMode,
            rangePack: effectiveRange?.rawValue
        )
        matchOrigin = .local
        currentGKMatch = nil
        route = .game(match)
    }

    /// Start a single-player SOLO round: one local shooter, the same
    /// formats and deterministic station rotation as any match (run
    /// through the age gate like every other seeding path), no opponent,
    /// no networking. Completion records a local personal best per
    /// format + target mode.
    func startSoloMatch(format: MatchFormat) {
        var p1 = localPlayer
        p1.trailColorRaw = BulletTrailColor.current().rawValue
        RifleFinish.stamp(&p1)
        let match = Match(
            format: format,
            player1: p1,
            player2: .soloGhost,
            targetMode: effectiveTargetMode,
            rangePack: effectiveRange?.rawValue
        )
        matchOrigin = .local
        currentGKMatch = nil
        route = .game(match)
    }

    func startOnlineMatch(format: MatchFormat) async {
        do {
            let match = try await gameCenter.findMatch(format: format, localPlayer: localPlayer, targetMode: effectiveTargetMode)
            // Joining an existing auto-match seeded as 3D Animals (e.g. a
            // legacy pre-playerGroup match) while not adult-verified:
            // decline rather than render animal targets.
            guard ContentGate.isMatchPlayable(match, isAdultVerified: ageGate.isAdultVerified) else {
                blockedAnimalMatch = BlockedAnimalMatch(match: match, origin: .gameCenter, gkMatch: nil)
                return
            }
            matchOrigin = .gameCenter
            // findMatch via the no-UI quick-match path doesn't currently
            // surface the underlying GKTurnBasedMatch; for the lobby path
            // (TurnBasedLobbyView) we capture the GK match separately via
            // `enterOnlineMatch`.
            route = .game(match)
        } catch {
            // Fallback to local on auth/matchmaking failure.
            startLocalMatch(format: format)
        }
    }

    /// Entry point used by TurnBasedLobbyView when the matchmaker hands us
    /// both a domain Match and the underlying GKTurnBasedMatch. Captures
    /// the GK reference so GameView can submit `endTurn` after each shot.
    func enterOnlineMatch(_ match: Match, gkMatch: GKTurnBasedMatch) {
        guard ContentGate.isMatchPlayable(match, isAdultVerified: ageGate.isAdultVerified) else {
            blockedAnimalMatch = BlockedAnimalMatch(match: match, origin: .gameCenter, gkMatch: gkMatch)
            return
        }
        matchOrigin = .gameCenter
        currentGKMatch = gkMatch
        route = .game(match)
    }

    /// Entry point used by the URL-scheme handler when the user taps "Take
    /// my turn" from an iMessage bubble. Routes directly to .game(match)
    /// with iMessage origin so GameView knows to bounce back to Messages
    /// instead of advancing locally after the shot lands.
    func enterIMessageMatch(_ match: Match) {
        // Content gate: an animal-targets challenge can't be played without
        // adult verification. Hold it and let the UI offer verify/decline —
        // substitution isn't an option because both clients derive the same
        // stations from the shared seed + mode.
        guard ContentGate.isMatchPlayable(match, isAdultVerified: ageGate.isAdultVerified) else {
            blockedAnimalMatch = BlockedAnimalMatch(match: match, origin: .iMessage, gkMatch: nil)
            return
        }
        matchOrigin = .iMessage
        currentGKMatch = nil
        route = .game(match)
    }

    /// Retry a previously-blocked animal-targets match after the user
    /// completed age verification from the blocked-match alert. Re-enters
    /// through the same origin the match originally arrived on.
    ///
    /// `pending` is the blocked match captured when the alert's "Verify
    /// Age" button was tapped: tapping any alert button dismisses the
    /// alert, and its binding clears `blockedAnimalMatch` BEFORE the async
    /// verification returns — so reading the property here alone meant a
    /// successful verification never entered the match.
    func retryBlockedAnimalMatch(_ pending: BlockedAnimalMatch? = nil) {
        guard let blocked = pending ?? blockedAnimalMatch,
              ContentGate.isMatchPlayable(blocked.match, isAdultVerified: ageGate.isAdultVerified) else {
            return
        }
        blockedAnimalMatch = nil
        switch blocked.origin {
        case .iMessage:
            enterIMessageMatch(blocked.match)
        case .gameCenter:
            if let gk = blocked.gkMatch {
                enterOnlineMatch(blocked.match, gkMatch: gk)
            } else {
                matchOrigin = .gameCenter
                currentGKMatch = nil
                route = .game(blocked.match)
            }
        case .local, .crossPlay:
            matchOrigin = .local
            route = .game(blocked.match)
        }
    }

    func finishMatch(_ match: Match) {
        // Drop the GK match reference once we hit results — the match is
        // closed out and any further updates from Game Center for this
        // match aren't actionable.
        currentGKMatch = nil

        // SOLO round complete: record the local personal best, then push
        // only the boards a solo round semantically fits — accuracy
        // (average closeness per shot, "across all play") still counts;
        // season-score is SKIPPED (a full solo round's total would dwarf
        // threshold-capped 1v1 totals) and wins stays online-only. The
        // per-shot boards (longest shot, ten-ring count) already fired
        // from GameView as each shot landed.
        // A curated range pack (distances and wind are fixed, so scores are
        // not comparable with the free random range) never touches Game
        // Center or the cumulative stats that roll up to it. A solo round
        // keeps a local best for that range; everything else just ends.
        if !match.countsForGlobalBoards {
            if match.isSolo, let slug = match.rangePack {
                let bests = Self.rangeBests(for: slug)
                let score = match.score(for: .one)
                let isNewBest = bests.record(score: score, format: match.format, targetMode: .olympic)
                lastSoloResult = SoloResult(score: score,
                                            best: bests.best(format: match.format, targetMode: .olympic) ?? score,
                                            isNewBest: isNewBest)
            } else {
                lastSoloResult = nil
            }
            route = .results(match)
            DispatchQueue.main.async {
                withAnimation(.easeOut(duration: 0.20)) { self.routeTransitionFading = false }
            }
            return
        }

        if match.isSolo {
            let score = match.score(for: .one)
            let isNewBest = soloBests.record(
                score: score, format: match.format, targetMode: match.targetMode)
            lastSoloResult = SoloResult(
                score: score,
                best: soloBests.best(format: match.format, targetMode: match.targetMode) ?? score,
                isNewBest: isNewBest
            )
            let gc = gameCenter
            Task.detached(priority: .utility) {
                await gc.submitMatchEnd(
                    match,
                    localSlot: .one,
                    wasLocalWin: false,
                    includeSeasonScore: false
                )
                // Dedicated SOLO board: full-round total. Gated inside
                // (auth + eligible target mode) — see SoloLeaderboard.
                await gc.submitSoloRound(match)
            }
            route = .results(match)
            DispatchQueue.main.async {
                withAnimation(.easeOut(duration: 0.20)) {
                    self.routeTransitionFading = false
                }
            }
            return
        }
        lastSoloResult = nil

        // Roll the just-completed match into the persisted leaderboard
        // stats (best match score, total bullseyes, win streak, etc.) and
        // push the resulting bag of values to Game Center.
        //
        // wasLocalWin is only meaningful for online matches — pass-and-play
        // and iMessage matches pass nil so the streak counter isn't touched
        // (those wins aren't competitive against the global pool).
        let localId = gameCenter.localPlayer?.id ?? localPlayer.id
        // `wasLocalWin` only counts for the wins leaderboard if this was
        // an online (Game Center) match. Pass-and-play and iMessage
        // wins aren't competitive against the global pool.
        let wasLocalWin: Bool
        switch matchOrigin {
        case .gameCenter:
            switch match.outcome {
            case .player1Won: wasLocalWin = match.player1.id == localId
            case .player2Won: wasLocalWin = match.player2.id == localId
            default:          wasLocalWin = false
            }
        case .local, .iMessage, .crossPlay:
            wasLocalWin = false
        }
        let localSlot = match.localPlayerSlot(matching: localId)
        // Fire-and-forget the Game Center post — pushed through
        // `Task.detached` so it absolutely cannot contend with the
        // route-swap compose on the main actor, even though the
        // GameCenterManager methods are @MainActor isolated.
        let gc = gameCenter
        Task.detached(priority: .utility) {
            await gc.submitMatchEnd(
                match,
                localSlot: localSlot,
                wasLocalWin: wasLocalWin
            )
        }

        route = .results(match)
        // Drop the route-transition fade on the NEXT runloop tick so
        // ResultsView has one full frame to paint underneath the black
        // overlay before it fades away. Without the delay the overlay
        // disappears the same tick the route changes and the user
        // sees a brief gradient flicker as ResultsView's geometry
        // settles.
        DispatchQueue.main.async {
            withAnimation(.easeOut(duration: 0.20)) {
                self.routeTransitionFading = false
            }
        }
    }

    // MARK: - Play with friends (invite by link)

    /// Open the invite-by-link lobby. The host's menu picks (format, target mode) seed the match.
    func openFriends(format: MatchFormat) {
        let model = CrossPlayModel(
            displayName: gameCenter.localPlayer?.displayName ?? String(localized: "Player"),
            localPlayer: localPlayer,
            format: format,
            targetMode: effectiveTargetMode,
            isAdultVerified: { [weak self] in self?.ageGate.isAdultVerified ?? false })
        // Evaluated at every host start (including rematches): the host needs the pack, a guest never does.
        model.rangeProvider = { [weak self] in self?.effectiveRange?.rawValue }
        model.onMatchStarted = { [weak self] m in
            guard let self else { return }
            self.matchOrigin = .crossPlay
            self.currentGKMatch = nil
            self.lastSoloResult = nil
            self.route = .game(m)
            DispatchQueue.main.async {
                withAnimation(.easeOut(duration: 0.20)) { self.routeTransitionFading = false }
            }
        }
        model.onMatchUpdated = { [weak self] m in
            guard let self, self.matchOrigin == .crossPlay else { return }
            if m.isComplete { self.finishMatch(m) } else { self.route = .game(m) }
        }
        crossPlay = model
        route = .friends(format)
    }

    /// Tear down the relay session (leaving the lobby, a finished match, or returning to the menu).
    func closeCrossPlay() {
        guard let model = crossPlay else { return }
        crossPlay = nil
        Task { await model.leave() }
    }

    func returnToMenu() {
        closeCrossPlay()
        matchOrigin = .local
        currentGKMatch = nil
        route = .menu
        // Drop the curtain one runloop tick after the route change so
        // MainMenuView has a frame to paint underneath. ResultsView's
        // Main-menu button (and any other future caller) can raise the
        // curtain right at the tap without the menu reading as a
        // surprise flash on arrival.
        DispatchQueue.main.async {
            withAnimation(.easeOut(duration: 0.20)) {
                self.routeTransitionFading = false
            }
        }
    }

    func rematch(from match: Match) {
        if matchOrigin == .crossPlay {
            // Only the host can seed a new cross-play match; guests get its `start`.
            crossPlay?.hostRematch()
            return
        }
        // Preserve the original match's targetMode so a rematch always uses
        // the same target style (changing it mid-series would be jarring) —
        // unless the age gate forbids animal targets, in which case the
        // fresh match is coerced to Olympic (a rematch is a NEW match, so
        // substitution is clean here).
        let rematch = Match(
            format: match.format,
            player1: match.player1,
            player2: match.player2,
            targetMode: ContentGate.sanitizedTargetMode(
                match.targetMode, isAdultVerified: ageGate.isAdultVerified),
            // Same range if the pack is still unlocked here; the rematch is a
            // NEW game, so the creator needs the pack (never a joiner).
            rangePack: rangeForNewMatch(from: match)
        )
        // Rematch is always a local match — pulling the opponent back into
        // a fresh online series requires another lobby trip.
        matchOrigin = .local
        currentGKMatch = nil
        route = .game(rematch)
        // Drop the route-transition fade one runloop tick after the
        // route change so GameView gets a frame to paint the LoadingSplash
        // beneath the curtain before it fades away. Without this delay
        // the curtain disappears the same tick the route changes and
        // the user sees a brief flash of empty ContentView gradient
        // before the splash appears.
        DispatchQueue.main.async {
            withAnimation(.easeOut(duration: 0.20)) {
                self.routeTransitionFading = false
            }
        }
    }

    // MARK: - Deep links

    /// Handle `ridgeshot://match?payload=<codec>` from the iMessage
    /// extension's "Take my turn" button. Routes through
    /// MatchPayloadCodec so both compressed (current) and legacy
    /// raw-JSON-base64 payloads decode, then enters the match with
    /// iMessage origin. Returns false (and does nothing) for any other
    /// URL or an undecodable payload.
    @discardableResult
    func handleDeepLink(_ url: URL) -> Bool {
        guard url.scheme == "ridgeshot" else { return false }
        guard url.host == "match" else { return false }
        guard let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let payload = comps.queryItems?.first(where: { $0.name == "payload" })?.value,
              let match = MatchPayloadCodec.decode(payload) else {
            return false
        }
        enterIMessageMatch(match)
        return true
    }

    // MARK: - Scene-phase gate (background-replay crash fix)

    /// Queue-until-active gate for Game Center turn events. Events that
    /// arrive while the app is backgrounded (push-delivered opponent
    /// turns) used to start the SceneKit replay + SFX immediately — iOS
    /// kills background GPU access, which crashed the app during the
    /// opponent's replay animation (the reported "sound played from the
    /// background, then crash"). ALL turn events now funnel through this
    /// gate: handled inline when active, queued and replayed in arrival
    /// order on the next didBecomeActive otherwise.
    // Internal (not private) so tests can drive the gate directly.
    lazy var turnEventGate = ScenePhaseGate<GameCenterManager.TurnEvent>(
        isActive: true
    ) { [weak self] event in
        self?.handleGameCenterTurnEvent(event)
    }

    /// Scene-phase hook (RidgeshotApp observes `\.scenePhase`). Only
    /// `.active` opens the gate — `.inactive` and `.background` both
    /// defer turn-event handling.
    func setScenePhaseActive(_ active: Bool) {
        turnEventGate.setActive(active)
    }

    /// Diagnostic surface: number of turn events deferred while inactive.
    var pendingTurnEventCount: Int { turnEventGate.pendingCount }

    // MARK: - Online turn submission

    /// Submit a single-shot turn over Game Center. Called by GameView
    /// after `handleArrowLanded` records the shot, but only when the
    /// match origin is `.gameCenter` and the match isn't yet complete.
    /// Returns once GameKit has accepted the turn so the caller can
    /// transition to a "Waiting for opponent" state.
    func submitOnlineTurn(_ match: Match, shot: Shot? = nil, script: [ShotSegment] = []) async {
        if matchOrigin == .crossPlay {
            if let shot { crossPlay?.sendShot(shot, script: script, resulting: match) }
            return
        }
        guard let gk = currentGKMatch else { return }
        do {
            try await gameCenter.endTurn(gk, match: match)
        } catch {
            // Surface failure as a banner — the user's next attempt at the
            // back button will get them out cleanly.
            gameCenter.lastError = error.localizedDescription
        }
    }

    /// Called by the scene-phase gate when a GameCenter turn event is
    /// released for handling (immediately while active; deferred to the
    /// next didBecomeActive when the event arrived in the background).
    /// Handles three cases:
    ///   1. Opponent ended their turn — update the in-flight match if it's
    ///      the same GK match we're already viewing, else surface as a
    ///      new active match (route to .game).
    ///   2. Match was completed by the opponent — route to .results.
    ///   3. Match was deleted — drop the local ref.
    private func handleGameCenterTurnEvent(_ event: GameCenterManager.TurnEvent) {
        switch event {
        case .turnEnded(let gkMatch):
            guard let data = gkMatch.matchData, !data.isEmpty,
                  let updated = try? JSONDecoder().decode(Match.self, from: data) else { return }
            // Content gate: never route a non-verified user into an
            // animal-targets game, even via a Game Center push. (Results
            // screens are fine — they show scores, not targets.)
            guard ContentGate.isMatchPlayable(updated, isAdultVerified: ageGate.isAdultVerified) else {
                blockedAnimalMatch = BlockedAnimalMatch(match: updated, origin: .gameCenter, gkMatch: gkMatch)
                return
            }
            currentGKMatch = gkMatch
            matchOrigin = .gameCenter
            if updated.isComplete {
                finishMatch(updated)
            } else {
                route = .game(updated)
            }
        case .matchEnded(let gkMatch):
            guard let data = gkMatch.matchData, !data.isEmpty,
                  let final = try? JSONDecoder().decode(Match.self, from: data) else { return }
            finishMatch(final)
        case .matchRemoved:
            currentGKMatch = nil
            if case .game = route { route = .menu }
        }
    }

    // MARK: - Screenshot routing

    /// Route the app to a specific screen for App Store screenshot capture.
    /// Used by Tools/capture_screenshots.sh. Read from UserDefaults so the
    /// caller can set it once via `-ridgeshotScreenshotRoute <name>` launch
    /// argument and we pick it up at bootstrap time.
    /// Screenshot route "packs": the menu presents the pack sheet on appear.
    var screenshotShowsPacks = false

    private func applyScreenshotRoute(_ name: String) {
        // Mark the session as screenshot-driven for ANY route — the
        // GameView's replay queue checks this and skips queuing the
        // opponent-shot cinematic so the capture lands on the
        // intended UI state (scope picture / mid-match HUD / etc.)
        // instead of the WATCHING banner.
        isScreenshotMode = true
        // Deterministic players so the framing reads the same across runs.
        // Trail colors are hard-coded here (rather than derived through
        // SharedDefaults) so the App Store screenshots show the same
        // amber / green pairing regardless of any local preference.
        let hero = Player(
            id: "screenshot.local",
            displayName: String(localized: "You"),
            rifleColorHex: "FF6D2A",
            trailColorRaw: "amber"
        )
        let villain = Player(
            id: Player.localChallenger.id,
            displayName: String(localized: "Challenger"),
            rifleColorHex: "2E63C8",
            trailColorRaw: "green"
        )

        switch name {
        case "menu":
            route = .menu

        case "packs":
            // The pack sheet over the menu (IAP review screenshots).
            route = .menu
            screenshotShowsPacks = true

        case "pack-ladder", "pack-crosswind", "pack-steelrun", "pack-nightfall":
            // A real round on each paid range, for the pack-sheet artwork.
            let slug = String(name.dropFirst("pack-".count))
            let match = Match(format: .classic, player1: hero, player2: villain,
                              targetMode: .olympic, rangeSeed: 4242, rangePack: slug)
            matchOrigin = .local
            route = .game(match)

        case "pack-stocks", "pack-tracers":
            // The rifle raised, with the paid stock finish / tracer colour on the hero.
            var star = hero
            if name == "pack-stocks" { star.rifleColorHex = GearCatalog.StockFinish.gold.hex ?? "C9A227" }
            else { star.trailColorRaw = "pink" }
            let match = Match(format: .classic, player1: star, player2: villain,
                              targetMode: .olympic, rangeSeed: 4242)
            matchOrigin = .local
            screenshotShowsRig = true
            route = .game(match)

        case "lobby":
            route = .lobby(.classic)

        case "game-olympic":
            // Mid-match Olympic shot. A few shots recorded so the
            // HUD shows a real-looking running score. `screenshotAutoScope`
            // drives the engine into .holding so the capture shows
            // the zoomed scope picture, not the idle lane view.
            var match = Match(
                format: .classic,
                player1: hero,
                player2: villain,
                targetMode: .olympic,
                rangeSeed: 4242
            )
            match = seedPracticeShots(into: match, p1Total: 25, p2Total: 22)
            matchOrigin = .local
            screenshotAutoScope = true
            route = .game(match)

        case "game-animals":
            // 3D Animals shot framed for the App Store preview. Seed 100
            // locks in alpineMeadow at sunrise — bright daytime backdrop
            // with a foam whitetail at 144 yd as the first station. The
            // earlier rangeSeed 9999 happened to roll Desert Canyon at
            // night, which paints the bottom 2/3 of the screen flat black
            // and is unusable for marketing.
            var match = Match(
                format: .classic,
                player1: hero,
                player2: villain,
                targetMode: .animalsOnly,
                rangeSeed: 100
            )
            match = seedPracticeShots(into: match, p1Total: 18, p2Total: 15)
            matchOrigin = .local
            screenshotAutoScope = true
            route = .game(match)

        case "scope-aim-bottle":
            // Same auto-scope behaviour as scope-aim but the match
            // runs in bottleBlast mode so we can verify the bottle-
            // mode zoom boost reads the small bottles as visible.
            var match = Match(
                format: .classic,
                player1: hero,
                player2: villain,
                targetMode: .bottleBlast,
                rangeSeed: 12345
            )
            match = seedPracticeShots(into: match, p1Total: 22, p2Total: 18)
            matchOrigin = .local
            screenshotAutoScope = true
            route = .game(match)

        case "scope-aim":
            // Mid-match Olympic shot, but engine auto-driven into the
            // scope-picture state so the App Store screenshot actually
            // shows the reticle on the target. Seed picked so the
            // station lands in alpineMeadow / forestClearing — the
            // white-card boss pops against green grass, where it
            // disappeared against sand on the coastalBluff seed.
            var match = Match(
                format: .classic,
                player1: hero,
                player2: villain,
                targetMode: .olympic,
                rangeSeed: 12345
            )
            match = seedPracticeShots(into: match, p1Total: 22, p2Total: 18)
            matchOrigin = .local
            screenshotAutoScope = true
            route = .game(match)

        case "results":
            // A completed Classic match with the hero winning. Lets the
            // capture frame the results screen with realistic totals.
            var match = Match(
                format: .classic,
                player1: hero,
                player2: villain,
                targetMode: .olympic,
                rangeSeed: 1337
            )
            match = seedPracticeShots(into: match, p1Total: 30, p2Total: 27)
            match.outcome = .player1Won
            matchOrigin = .local
            route = .results(match)

        default:
            route = .menu
        }
    }

    /// Manufacture a small number of recorded shots so the HUD and Results
    /// screens have realistic numbers during screenshot capture. Distributes
    /// totals roughly evenly across the format's shots-per-end.
    private func seedPracticeShots(into match: Match, p1Total: Int, p2Total: Int) -> Match {
        var m = match
        let endsTaken = 2
        let perEnd = m.format.shotsPerEnd
        m.endIndex = endsTaken
        m.shotIndex = 0
        m.currentShooter = .one
        var p1: [Shot] = []
        var p2: [Shot] = []
        var p1Remaining = p1Total
        var p2Remaining = p2Total
        for endIdx in 0..<endsTaken {
            for shotIdx in 0..<perEnd {
                let p1Score = min(p1Remaining, max(0, p1Total / (endsTaken * perEnd) + (shotIdx.isMultiple(of: 2) ? 1 : 0)))
                let p2Score = min(p2Remaining, max(0, p2Total / (endsTaken * perEnd) + (shotIdx == 1 ? 1 : 0)))
                p1Remaining -= p1Score
                p2Remaining -= p2Score
                let station = ShotStation(
                    distanceMeters: 30,
                    target: .olympic,
                    wind: Wind(headingRadians: 0, speedMetersPerSecond: 0),
                    sceneTheme: .forestClearing,
                    timeOfDay: .noon,
                    weather: .clear
                )
                p1.append(Shot(
                    endIndex: endIdx, shotIndex: shotIdx,
                    station: station,
                    chosenHoldoverYards: 30,
                    aimOffset: AimOffset(xMeters: 0, yMeters: 0),
                    hitPoint: HitPoint(xMeters: 0, yMeters: 0),
                    score: p1Score,
                    holdSeconds: 2.0
                ))
                p2.append(Shot(
                    endIndex: endIdx, shotIndex: shotIdx,
                    station: station,
                    chosenHoldoverYards: 30,
                    aimOffset: AimOffset(xMeters: 0, yMeters: 0),
                    hitPoint: HitPoint(xMeters: 0, yMeters: 0),
                    score: p2Score,
                    holdSeconds: 2.0
                ))
            }
        }
        m.shotsByPlayer = [.one: p1, .two: p2]
        return m
    }
}
