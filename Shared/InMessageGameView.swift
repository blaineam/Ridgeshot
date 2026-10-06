import SwiftUI
import SceneKit
import RidgeshotCore

/// Self-contained 3D marksman view for taking exactly ONE shot from
/// inside the iMessage extension. Uses the actual `MarksmanScene` +
/// `MarksmanSceneView` + `ReticleView` + `RifleControlOverlay` from the main
/// app (cross-compiled into RidgeshotMessages via project.yml `sources:`
/// directives), so what the recipient plays inside the bubble is the
/// real game — not a 2D approximation.
///
/// Differences from the main `GameView`:
///   * No `GameSession` / `HapticsManager` / `UnitsPreference`
///     dependencies. Music is skipped (the bubble's audio session is
///     too volatile to maintain a 24 s scheduled loop). SFX uses a
///     lightweight `InMessageAudio` that mirrors AudioManager's
///     prewarmed-buffer pool. Haptics use a direct
///     `UIImpactFeedbackGenerator`.
///   * Records ONE shot and hands the updated Match back via
///     `onTurnComplete`. The full match-flow / handoff / Game Center
///     wiring belongs to the host app.
///   * Mini HUD chips replace the full `HUDView` (which depends on
///     UnitsPreference).
///
/// Memory: MarksmanScene runs ~50-80 MB in steady-state. iMessage
/// expanded mode budget is ~120 MB, so we're within the envelope.
public struct InMessageGameView: View {

    public let match: Match
    public let localSlot: PlayerSlot
    public let onTurnComplete: (Match) -> Void
    public let onAbort: () -> Void

    public init(
        match: Match,
        localSlot: PlayerSlot,
        onTurnComplete: @escaping (Match) -> Void,
        onAbort: @escaping () -> Void
    ) {
        self.match = match
        self.localSlot = localSlot
        self.onTurnComplete = onTurnComplete
        self.onAbort = onAbort
    }

    public var body: some View {
        Content(
            match: match,
            localSlot: localSlot,
            onTurnComplete: onTurnComplete,
            onAbort: onAbort
        )
    }
}

// MARK: - Internal state-bearing view

private struct Content: View {
    let match: Match
    let localSlot: PlayerSlot
    let onTurnComplete: (Match) -> Void
    let onAbort: () -> Void

    @State private var shotEngine: ShotEngine?
    @State private var displayLink: InMessageDisplayLink?
    @State private var sightZoomed: Bool = false
    @State private var bulletFlying: Bool = false
    @State private var lastShot: Shot?
    @State private var resetNonce: Int = 0
    @State private var scorePopup: IMScorePopup?
    @State private var processedLandingForShot: UUID?

    /// Opponent's previous shot at this station, played back as a
    /// cinematic before the recipient takes their own turn. Mirrors
    /// the main-app `GameView` behaviour so users see the same instant
    /// replay regardless of which entry point (app vs bubble) they
    /// took the turn from.
    @State private var replayShot: Shot?

    /// SFX engine for the bubble. Held in @StateObject-equivalent
    /// `@State` so the AVAudioEngine isn't rebuilt on every view diff.
    /// Created on first body render via `audioRef` below; reused for
    /// the lifetime of this view.
    @State private var audio: InMessageAudio = InMessageAudio()

    private let shooterRifleColorHex: String
    private let shooterTrailColorRaw: String

    init(
        match: Match,
        localSlot: PlayerSlot,
        onTurnComplete: @escaping (Match) -> Void,
        onAbort: @escaping () -> Void
    ) {
        self.match = match
        self.localSlot = localSlot
        self.onTurnComplete = onTurnComplete
        self.onAbort = onAbort
        let shooter = match.player(at: match.currentShooter)
        self.shooterRifleColorHex = shooter.rifleColorHex
        self.shooterTrailColorRaw = shooter.trailColorRaw
    }

    var body: some View {
        ZStack {
            // Loading splash until the engine is set up. Same pattern
            // GameView uses so the user sees SOMETHING the moment they
            // tap "Take my turn".
            if shotEngine == nil {
                IMLoadingSplash()
            }

            if let engine = shotEngine {
                MarksmanSceneView(
                    engine: engine,
                    fireTrigger: bulletFlying,
                    shot: lastShot,
                    resetNonce: resetNonce,
                    shooterRifleColorHex: shooterRifleColorHex,
                    shooterTrailColorRaw: shooterTrailColorRaw,
                    onImpactSFX: { score, target in
                        audio.playImpact(score: score, target: target)
                    },
                    onShotLanded: handleShotLanded,
                    replayShot: replayShot,
                    opponentTrailColorRaw: match.player(at: match.currentShooter.opponent).trailColorRaw,
                    onReplayReleaseSFX: { audio.playRelease() },
                    onReplayDone: { replayShot = nil }
                )
                .ignoresSafeArea()

                miniHUD(engine: engine)

                ReticleView(engine: engine)

                RifleControlOverlay(
                    engine: engine,
                    sightZoomed: $sightZoomed,
                    onFire: handleFire
                )
                .allowsHitTesting(replayShot == nil)
                .opacity(replayShot == nil ? 1 : 0)
                .onChange(of: engine.stage) { _, newStage in
                    handleStageChange(newStage)
                }

                if let popup = scorePopup {
                    IMScorePopupView(popup: popup)
                        .allowsHitTesting(false)
                        .transition(.identity)
                }

                if let replay = replayShot {
                    InMessageReplayBanner(
                        opponentName: match.player(at: match.currentShooter.opponent).displayName,
                        score: replay.score,
                        opponentTint: Color(BulletTrailColor(rawValue: match.player(at: match.currentShooter.opponent).trailColorRaw)?.uiColor ?? UIColor.systemYellow)
                    )
                    .allowsHitTesting(false)
                    .transition(.identity)
                }
            }

            // Top-right dismiss button — lets the user back out of a
            // turn without recording it.
            VStack {
                HStack {
                    Spacer()
                    Button(action: onAbort) {
                        Image(systemName: "xmark")
                            .font(.body.bold())
                            .frame(width: 32, height: 32)
                            .background(Color.black.opacity(0.55))
                            .clipShape(Circle())
                            .foregroundStyle(.white)
                    }
                    .accessibilityIdentifier("im.game.abort")
                    .padding(.trailing, 12)
                    .padding(.top, 6)
                }
                Spacer()
            }
        }
        .onAppear { setupShot() }
        .onDisappear { teardown() }
    }

    // MARK: - Setup / teardown

    private func setupShot() {
        guard let station = MatchEngine.currentStation(for: match) else {
            // Nothing to shoot — match is exhausted. Just bail.
            onAbort()
            return
        }
        // Screenshot captures hold the scope picture indefinitely with a
        // near-still reticle, so a slow simulator can't miss the window and
        // capture the post-shot lane view instead.
        let engine = ShotEngine(
            station: station,
            endIndex: match.endIndex,
            shotIndex: match.shotIndex,
            config: IMessageScreenshotStub.current == .expandedGameplay
                ? ShotConfig(holdToOverheld: 600, baseSwayRadiusMeters: 0, swayGrowthPerSecond: 0)
                : .default
        )
        shotEngine = engine
        lastShot = nil
        bulletFlying = false
        sightZoomed = false
        scorePopup = nil
        processedLandingForShot = nil

        displayLink?.invalidate()
        displayLink = InMessageDisplayLink { engine.tick() }
        resetNonce += 1

        // Queue the opponent's most-recent shot for cinematic replay
        // before the recipient takes their turn. The replayed shot
        // may be at a different station than the current one —
        // Coordinator handles the temporary station swap.
        let oppSlot = match.currentShooter.opponent
        if IMessageScreenshotStub.current != .expandedGameplay,
           let candidate = match.shotsByPlayer[oppSlot]?.last {
            replayShot = candidate
        } else {
            replayShot = nil
        }

        // Screenshot-mode hook: auto-trigger the draw so the App Store
        // capture script gets a deterministic "reticle on bullseye"
        // composition without having to simulate a touch. The engine
        // ticks to .holding in ~0.3s and holds there until
        // holdToOverheld (~6s) — plenty of buffer for the capture
        // window. Aim stays at zero so the pin sits on the bullseye.
        if IMessageScreenshotStub.current == .expandedGameplay {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                engine.beginAim()
                // Cancel the per-shot anchor offset so the crosshair sits
                // on the target (sway is zeroed in screenshot mode).
                engine.aimAdjustTarget = -engine.sightOffset
            }
        }
    }

    private func teardown() {
        displayLink?.invalidate()
        displayLink = nil
        shotEngine = nil
        lastShot = nil
        scorePopup = nil
    }

    // MARK: - Touch / engine transitions

    private func handleStageChange(_ stage: ShotStage) {
        switch stage {
        case .idle, .fired, .raising:
            if sightZoomed { withAnimation(.easeInOut(duration: 0.18)) { sightZoomed = false } }
        case .holding, .overheld:
            if !sightZoomed { withAnimation(.easeInOut(duration: 0.25)) { sightZoomed = true } }
        }
        // Overdraw auto-release safety: if the engine fired on its own,
        // pick up the shot here. Same pattern as GameView.handleStageChange.
        if case .fired = stage,
           !bulletFlying,
           let engine = shotEngine,
           let auto = engine.completedShot,
           lastShot?.id != auto.id {
            startBulletFlight(for: auto)
        }
    }

    private func handleFire() {
        guard let engine = shotEngine else { return }
        let shot: Shot
        if let already = engine.completedShot, lastShot?.id != already.id, !bulletFlying {
            shot = already
        } else if let manual = engine.fire() {
            shot = manual
        } else {
            return
        }
        startBulletFlight(for: shot)
    }

    private func startBulletFlight(for shot: Shot) {
        InMessageHaptics.fire()
        audio.playRelease()
        bulletFlying = true
        lastShot = shot
        // Safety fallback in case SCNAction completion never fires.
        let snapshot = shot
        DispatchQueue.main.asyncAfter(deadline: .now() + 7.5) {
            if self.bulletFlying && self.lastShot?.id == snapshot.id {
                self.handleShotLanded()
            }
        }
    }

    private func handleShotLanded() {
        guard let shot = lastShot else { return }
        guard processedLandingForShot != shot.id else { return }
        processedLandingForShot = shot.id

        InMessageHaptics.impact(score: shot.score)
        // Cinematic shots (score >= 8) had the impact SFX fire at the
        // bullet's arrival moment via onImpactSFX. Non-cinematic shots
        // play here so it lands with the score popup.
        if shot.score < 8 {
            audio.playImpact(score: shot.score, target: shot.station.target)
        }

        let advanced = MatchEngine.recordShot(shot, in: match)
        let popupScore = shot.score
        DispatchQueue.main.async {
            scorePopup = IMScorePopup(score: popupScore, isMax: popupScore >= 10)
        }
        // Give the popup ~0.4 s to read (snappy — long enough to register
        // the score, short enough that the bubble + drawer collapse feel
        // immediate). The earlier 0.9 s value made the post-shot pause
        // feel like the extension was hung.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            onTurnComplete(advanced)
        }
    }

    // MARK: - Mini HUD (replaces HUDView, which depends on UnitsPreference)

    private func miniHUD(engine: ShotEngine) -> some View {
        let station = engine.station
        // Locale-based units. The iMessage extension doesn't have its
        // own Settings sheet, so we follow the system locale here too —
        // a US sim/device shows yards + mph, everywhere else shows
        // metres + m/s. Matches the main app's first-launch default
        // and keeps the in-bubble HUD consistent with what the player
        // expects from the rest of the system.
        let imperial = InMessageUnits.useImperial
        let distanceText: String = {
            if imperial {
                let yards = Int((station.distanceMeters / 0.9144).rounded())
                return "\(yards) yd"
            }
            return "\(Int(station.distanceMeters.rounded())) m"
        }()
        let windSpeed = abs(station.wind.lateralComponent)
        let windText: String = imperial
            ? String(format: "%.1f mph", windSpeed * 2.2369362921)
            : String(format: "%.1f m/s", windSpeed)
        return VStack {
            // Top chip — distance + target type
            HStack {
                infoChip(
                    icon: "scope",
                    title: distanceText,
                    subtitle: station.target.displayName
                )
                Spacer()
                Text("END \(match.endIndex + 1)/\(match.format.endsCount) · SHOT \(match.shotIndex + 1)/\(match.format.shotsPerEnd)")
                    .accessibilityIdentifier("im.game.hud")
                    .font(.system(size: 10, weight: .heavy, design: .rounded))
                    .tracking(1.3)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color.black.opacity(0.55))
                    .clipShape(Capsule())
                Spacer()
                // Spacer for the dismiss button (rendered above)
                Color.clear.frame(width: 32, height: 32)
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)
            Spacer()
            // Bottom chip — wind
            HStack {
                Spacer()
                infoChip(
                    icon: windIcon(for: station.wind),
                    title: windText,
                    subtitle: windDirectionLabel(for: station.wind)
                )
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 12)
        }
        .allowsHitTesting(false)
    }

    private func infoChip(icon: String, title: String, subtitle: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(Color(red: 0.78, green: 0.95, blue: 0.20))
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 15, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
                Text(subtitle)
                    .font(.system(size: 9, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.7))
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(Color.black.opacity(0.55))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private func windIcon(for wind: Wind) -> String {
        if abs(wind.lateralComponent) < 0.4 { return "wind" }
        return wind.lateralComponent > 0 ? "arrow.right" : "arrow.left"
    }

    private func windDirectionLabel(for wind: Wind) -> String {
        if abs(wind.lateralComponent) < 0.4 { return String(localized: "CALM") }
        return wind.lateralComponent > 0 ? String(localized: "RIGHT") : String(localized: "LEFT")
    }
}

// MARK: - Opponent replay banner

/// In-bubble equivalent of the main app's `OpponentReplayBanner`.
/// Shown while the recipient watches the opponent's previous-turn
/// shot play back. Loud, opponent-tinted, with a pulsing screen
/// border so the user can't mistake the replay for their own turn.
private struct InMessageReplayBanner: View {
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
            RoundedRectangle(cornerRadius: DeviceScreenCorner.radius,
                             style: .continuous)
                .stroke(opponentTint.opacity(pulse ? 0.85 : 0.45), lineWidth: 5)
                .ignoresSafeArea()
                .animation(.easeInOut(duration: 1.4).repeatForever(autoreverses: true),
                           value: pulse)

            VStack(spacing: 0) {
                Spacer().frame(height: 95)
                let ribbonText = opponentTint.bestReadableForeground
                HStack(spacing: 10) {
                    Image(systemName: "play.rectangle.fill")
                        .font(.system(size: 18, weight: .bold))
                    VStack(alignment: .leading, spacing: 1) {
                        Text("REPLAY — \(opponentName.uppercased())'S LAST SHOT")
                            .font(.system(size: 11, weight: .heavy, design: .rounded))
                            .tracking(1.5)
                        Text("Score: \(scoreLabel)")
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .foregroundStyle(ribbonText.opacity(0.9))
                    }
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(
                    LinearGradient(
                        colors: [opponentTint.opacity(0.95), opponentTint.opacity(0.7)],
                        startPoint: .leading, endPoint: .trailing
                    )
                )
                .foregroundStyle(ribbonText)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .padding(.horizontal, 10)

                Spacer()

                HStack(spacing: 8) {
                    Image(systemName: "eye.fill")
                        .font(.system(size: 12, weight: .bold))
                    Text("WATCHING")
                        .font(.system(size: 11, weight: .heavy, design: .rounded))
                        .tracking(1.5)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(Color.black.opacity(0.7))
                .clipShape(Capsule())
                .overlay(Capsule().stroke(opponentTint.opacity(0.8), lineWidth: 1.2))
                .padding(.bottom, 130)
            }
        }
        .onAppear { pulse = true }
    }
}

// MARK: - Score popup

private struct IMScorePopup: Identifiable {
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
        case 9, 8:   return .red
        case 7, 6:   return .blue
        case 0:      return .gray
        default:     return .white
        }
    }
}

private struct IMScorePopupView: View {
    let popup: IMScorePopup
    private let lift: CGFloat = 30
    var body: some View {
        VStack {
            Text(popup.label)
                .font(.system(size: popup.isMax ? 110 : 80, weight: .black, design: .rounded))
                .foregroundStyle(popup.color)
                .shadow(color: popup.color.opacity(0.7), radius: popup.isMax ? 30 : 15)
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

private struct IMLoadingSplash: View {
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
            VStack(spacing: 18) {
                ZStack {
                    Circle()
                        .stroke(brass, lineWidth: 4)
                        .frame(width: 70, height: 70)
                        .shadow(color: brass.opacity(0.6), radius: 14)
                    Image(systemName: "arrow.up")
                        .font(.system(size: 28, weight: .heavy))
                        .foregroundStyle(.white)
                        .rotationEffect(.degrees(spin ? 360 : 0))
                }
                Text("LOADING RANGE")
                    .accessibilityIdentifier("im.game.loading")
                    .font(.system(size: 11, weight: .heavy, design: .rounded))
                    .tracking(4)
                    .foregroundStyle(.white.opacity(0.75))
            }
        }
        .onAppear {
            withAnimation(.linear(duration: 1.4).repeatForever(autoreverses: false)) {
                spin = true
            }
        }
    }
}

// MARK: - DisplayLink bridge (extension-local copy)

/// Renamed copy of GameView's DisplayLinkBridge so the extension
/// doesn't collide with the host app's symbol. Drives ShotEngine.tick()
/// at the display's refresh rate.
private final class InMessageDisplayLink {
    private var link: CADisplayLink?
    // The bubble's SwiftUI compose budget is even tighter than the
    // main app's (we share a 120 MB sandbox), so we cap the engine
    // tick at 30 Hz like the host. The reduction halves SwiftUI body
    // re-evaluations during the holding stage.
    private let target: BridgeTarget
    init(tick: @escaping () -> Void) {
        let t = BridgeTarget(block: tick)
        self.target = t
        let l = CADisplayLink(target: t, selector: #selector(BridgeTarget.fire))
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

// MARK: - Lightweight units

/// Locale-driven imperial-vs-metric decision for the in-bubble HUD.
///
/// The iMessage extension doesn't ship the main app's `UnitsPreference`
/// (it's @MainActor + ObservableObject + SwiftUI-bound — too heavy for
/// the extension target) and it can't share the user's Settings choice
/// without App Group entitlement, which we don't ship right now. The
/// system locale's `measurementSystem` is consistent across both
/// processes on the same device, so checking it from the extension
/// matches the main app's first-launch behaviour: a US user sees yards
/// + mph in the in-bubble HUD; everywhere else sees metres + m/s.
///
/// When App Group is eventually re-enabled this should switch to
/// reading the shared `ridgeshot.distanceUnits` key so the user's
/// override carries into the iMessage HUD too.
private enum InMessageUnits {
    static var useImperial: Bool {
        switch Locale.current.measurementSystem {
        case .us, .uk: return true
        default:       return false
        }
    }
}

// MARK: - Lightweight haptics

/// Extension-local haptic feedback. Doesn't need the @MainActor
/// HapticsManager since UIImpactFeedbackGenerator is cheap to create
/// on demand and the call sites are sparse.
private enum InMessageHaptics {
    static func fire() {
        let gen = UIImpactFeedbackGenerator(style: .medium)
        gen.prepare()
        gen.impactOccurred()
    }
    static func impact(score: Int) {
        let style: UIImpactFeedbackGenerator.FeedbackStyle = score >= 10 ? .heavy
                                                           : score >= 6  ? .medium
                                                           :               .light
        let gen = UIImpactFeedbackGenerator(style: style)
        gen.prepare()
        gen.impactOccurred()
    }
}
