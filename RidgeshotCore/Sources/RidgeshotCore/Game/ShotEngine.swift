import Foundation
import Combine
import simd

/// Owns the live state for ONE shot: aim stage, sway, wind, and produces the final Shot record.
/// SwiftUI observes this and the SceneKit layer reads sway + aim to drive the visual.
@MainActor
public final class ShotEngine: ObservableObject {

    public let station: ShotStation
    public let endIndex: Int
    public let shotIndex: Int
    private let config: ShotConfig
    private let sway = SwayCalculator()

    @Published public private(set) var stage: ShotStage = .idle
    @Published public private(set) var holdSeconds: Double = 0
    @Published public private(set) var sightOffset: SIMD2<Double> = .zero
    @Published public private(set) var completedShot: Shot?
    /// Where the rifle is *actually* pointing right now — laggy follower of `aimAdjustTarget`.
    @Published public private(set) var aimAdjust: SIMD2<Double> = .zero
    /// What the player is *trying* to aim at via finger drag. The rifle follows this with inertia
    /// so the reticle feels heavy — you're settling a shouldered rifle, not nudging a cursor.
    public var aimAdjustTarget: SIMD2<Double> = .zero
    /// `nil` until the player explicitly taps a pin. Earlier this defaulted
    /// to 20yd which meant the 20yd pin always glowed as if it were the
    /// "correct" choice — but for a 40yd target the player needs the 40yd
    /// pin. With this Optional, no pin highlights on first draw; the player
    /// must read the HUD distance and tap the matching pin. Falls back to
    /// 20yd inside `finalizeShot` so a hot-trigger release still has a
    /// trajectory (which will almost certainly miss).
    @Published public var chosenHoldoverYards: Int?

    private var aimProgress: Double = 0
    private var lastTick: Date?

    // MARK: Deterministic (cross-play) mode
    //
    // With a `deterministicSeed` the engine does not integrate sway / aim lag
    // itself. It feeds the pure fixed-step `ShotSim` (shared bit-for-bit with the
    // Rust core the web client runs) and mirrors its state into the same published
    // properties, so SwiftUI / SceneKit are unchanged. Every input is recorded as
    // a run-length `ShotSegment` script the opponent re-simulates to verify the Shot.
    private var sim: ShotSim?
    private let deterministicSeed: UInt64?
    private var accumulator: Double = 0
    private var simSteps = 0
    private var sampledAim: SIMD2<Double> = .zero
    private var pendingAction = 0
    /// The recorded input script of the in-flight / completed shot (deterministic mode only).
    public private(set) var recordedScript: [ShotSegment] = []
    public var isDeterministic: Bool { deterministicSeed != nil }

    public init(
        station: ShotStation,
        endIndex: Int,
        shotIndex: Int,
        config: ShotConfig = .default,
        deterministicSeed: UInt64? = nil
    ) {
        self.deterministicSeed = deterministicSeed
        self.station = station
        self.endIndex = endIndex
        self.shotIndex = shotIndex
        self.config = config
        // Pin starts UNSELECTED. The player must read the HUD distance
        // and tap the matching pin on the on-screen picker. No pin gets
        // an auto-highlight, so the player can't just trust whatever's
        // glowing — they have to make the call themselves.
        self.chosenHoldoverYards = nil
    }

    // MARK: - Input

    public func beginAim() {
        guard case .idle = stage else { return }
        if let seed = deterministicSeed {
            sim = ShotSim(station: station, endIndex: endIndex, shotIndex: shotIndex, seed: seed)
            accumulator = 0; simSteps = 0; sampledAim = .zero; pendingAction = 1
            recordedScript = []
            holdSeconds = 0
            stage = .raising(power: 0)
            lastTick = Date()
            return
        }
        aimProgress = 0
        holdSeconds = 0
        sway.reset(forDistanceMeters: station.distanceMeters)
        // Seed sightOffset to the sway's anchor offset RIGHT NOW so that an
        // instant tap-release shot has the random anchor offset applied —
        // sway.step() only runs during .holding ticks, and the player can
        // release on the .raising → .holding transition tick BEFORE any
        // .holding tick happens. Previously sightOffset stayed at .zero
        // in that case → bullet lands at exact bullseye every time, which
        // is what reproduced "tap and immediate release = bullseye" in
        // the user's testing.
        sightOffset = sway.currentOffset
        stage = .raising(power: 0)
        lastTick = Date()
    }

    @discardableResult
    public func fire() -> Shot? {
        defer { lastTick = nil }
        if deterministicSeed != nil { return fireDeterministic() }
        switch stage {
        case .holding, .overheld:
            let shot = finalizeShot()
            completedShot = shot
            return shot
        case .raising:
            stage = .idle
            return nil
        case .idle, .fired:
            return nil
        }
    }

    /// Drive the simulation forward — called from a CADisplayLink or Timer.
    public func tick() {
        if deterministicSeed != nil { tickDeterministic(); return }
        let now = Date()
        guard let last = lastTick else { lastTick = now; return }
        let dt = now.timeIntervalSince(last)
        lastTick = now
        switch stage {
        case .idle, .fired:
            break
        case .raising:
            aimProgress = min(1.0, aimProgress + dt / config.aimRampDuration)
            stage = aimProgress >= 1.0
                ? .holding(holdSeconds: 0)
                : .raising(power: aimProgress)
        case .holding:
            holdSeconds += dt
            sightOffset = sway.step(dt: dt, holdSeconds: holdSeconds)
            applyAimLag(dt: dt)
            if holdSeconds >= config.holdToOverheld {
                stage = .overheld
            } else {
                stage = .holding(holdSeconds: holdSeconds)
            }
        case .overheld:
            holdSeconds += dt
            sightOffset = sway.step(dt: dt, holdSeconds: holdSeconds)
            applyAimLag(dt: dt)
            // Auto-release after 1.0s of overdraw.
            if holdSeconds >= config.holdToOverheld + 1.0 {
                completedShot = finalizeShot()
            }
        }
    }

    /// Inertia model: actual aim is a critically-damped follower of the
    /// target. Stiffness decreases with hold time, so adjustments take
    /// noticeably longer the more fatigued the shooter gets.
    ///
    /// Stiffness 2.5 fresh → 0.9 at overdraw. The previous 4.0 starting
    /// value snapped to the player's drag too aggressively — a rifle's
    /// weight + the shoulder pocket mean the muzzle takes meaningful
    /// time to track even when the shooter is fresh, and the prior
    /// behavior felt more like a cursor than a shouldered rifle. Lower
    /// stiffness here = heavier-feeling initial pull, more deliberate
    /// micro-corrections at the end of the hold.
    private func applyAimLag(dt: Double) {
        let normalized = holdSeconds / config.holdToOverheld
        let fatigue = normalized < 1 ? normalized : (1 + (normalized - 1) * 2.0)
        let stiffness = max(0.7, 2.5 - fatigue * 1.6)
        let dx = aimAdjustTarget.x - aimAdjust.x
        let dy = aimAdjustTarget.y - aimAdjust.y
        let k = 1 - exp(-stiffness * dt)
        aimAdjust = SIMD2<Double>(
            x: aimAdjust.x + dx * k,
            y: aimAdjust.y + dy * k
        )
    }

    // MARK: - Deterministic stepping

    private func tickDeterministic() {
        let now = Date()
        guard let last = lastTick else { lastTick = now; return }
        accumulator = min(accumulator + now.timeIntervalSince(last), 0.25)
        lastTick = now
        guard sim != nil else { return }
        while accumulator >= ShotNet.dt, completedShot == nil, sim != nil {
            accumulator -= ShotNet.dt
            stepSim(action: pendingAction)
            pendingAction = 0
        }
    }

    private func fireDeterministic() -> Shot? {
        guard let s = sim else { return nil }
        switch s.stage {
        case .holding, .overheld:
            stepSim(action: 2)
            return completedShot
        default:
            // Released while still shouldering (or before the first step): no shot.
            sim = nil; recordedScript = []; pendingAction = 0
            stage = .idle
            return nil
        }
    }

    /// One fixed step: sample aim at 20 Hz (1 mm), record the segment, advance the sim, mirror state.
    private func stepSim(action: Int) {
        guard let s = sim else { return }
        if simSteps % 3 == 0 {
            sampledAim = SIMD2(ShotNet.quantise(aimAdjustTarget.x), ShotNet.quantise(aimAdjustTarget.y))
        }
        simSteps += 1
        let aid = chosenHoldoverYards ?? 0
        if action == 0, var l = recordedScript.last, l.action == 0, l.ax == sampledAim.x, l.ay == sampledAim.y, l.aid == aid {
            l.n += 1
            recordedScript[recordedScript.count - 1] = l
        } else {
            recordedScript.append(ShotSegment(n: 1, ax: sampledAim.x, ay: sampledAim.y, action: action, aid: aid))
        }
        s.step(ax: sampledAim.x, ay: sampledAim.y, action: action, aid: aid)
        holdSeconds = s.hold
        sightOffset = SIMD2(s.sight.x, s.sight.y)
        aimAdjust = SIMD2(s.aimAdjust.x, s.aimAdjust.y)
        switch s.stage {
        case .idle: stage = .idle
        case .raising: stage = .raising(power: s.raisePower)
        case .holding: stage = .holding(holdSeconds: s.hold)
        case .overheld: stage = .overheld
        case .fired:
            stage = .fired
            completedShot = s.shot
        }
    }

    // MARK: - Resolution

    private func finalizeShot() -> Shot {
        let aim = AimOffset(
            xMeters: aimAdjust.x + sightOffset.x,
            yMeters: aimAdjust.y + sightOffset.y
        )
        // chosenHoldoverYards is metadata only now — the rifle is
        // permanently zeroed at 200 yd and the Christmas-tree reticle's
        // hash positions show the bullet's REAL drop at each distance.
        // Default the recorded value to the nearest hash so the
        // results screen reads sensibly even when the player never
        // tapped one.
        let effectiveHoldover = chosenHoldoverYards
            ?? BulletPhysics.nearestHoldoverYards(forDistanceMeters: station.distanceMeters)
        let hit = BulletPhysics.computeHit(
            aimOffset: aim,
            chosenHoldoverYards: effectiveHoldover,
            targetDistanceMeters: station.distanceMeters,
            wind: station.wind
        )
        let score = Scoring.score(hit: hit, target: station.target)
        let shot = Shot(
            endIndex: endIndex,
            shotIndex: shotIndex,
            station: station,
            chosenHoldoverYards: effectiveHoldover,
            aimOffset: aim,
            hitPoint: hit,
            score: score,
            holdSeconds: holdSeconds
        )
        stage = .fired
        return shot
    }
}
