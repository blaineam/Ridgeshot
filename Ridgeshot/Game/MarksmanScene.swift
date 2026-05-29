import Foundation
import SceneKit
import simd
import UIKit
import RidgeshotCore

/// Low-poly marksman range. Flat-shaded geometry, palette-driven colors, no PBR.
/// Distant objects fade toward the horizon haze for atmospheric depth.
///
/// Built once per match. Per-shot updates go through `updateForStation(_:)` —
/// rebuilding the entire scene every shot was freezing devices because of the
/// ~200-node allocation cost (trees, grass, mountains, snow drifts, etc.).
final class MarksmanScene: SCNScene {

    /// Mutable on purpose: `updateForStation` swaps fields that depend on it.
    /// Theme/timeOfDay/weather stay at the initial values for the whole match
    /// (locked at build time) — only distance/target/wind are repositioned.
    private(set) var station: ShotStation
    let palette: Palette

    let cameraNode = SCNNode()
    let rig: FirstPersonRig
    private let flyingBullet = SCNNode()
    private let targetNode = SCNNode()
    private let windFlagNode = SCNNode()
    private let rangeMarkersGroup = SCNNode()   // re-built per shot, cheap (≤5 markers)
    private var targetFaceNode: SCNNode?         // replaced when target kind changes
    private var windFlagVisualNode: SCNNode?     // re-oriented when wind changes

    /// Live reference to the flying-bullet's tracer-streak material so the
    /// host can update the tracer colour mid-match without rebuilding the
    /// bullet (the player switches between P1 and P2 in pass-and-play, and
    /// online/iMessage matches stamp distinct per-player colours at
    /// creation time).
    private var tracerMaterial: SCNMaterial?

    /// The colour to draw the next bullet hole in. Updated alongside
    /// `tracerMaterial` so the tracer and the hole always match for the
    /// active shooter. Defaults to the local SharedDefaults preference
    /// for the rare path where `setTrailColor(_:)` never gets called
    /// (e.g. the first-frame paint before the host wires up the
    /// per-shooter colour).
    private var currentTrailColor: UIColor = BulletTrailColor.current().uiColor

    /// The distance the heavy scenery (trees, mountains, grass) was built for.
    /// Always the match's MAX possible station distance so longer shots don't
    /// reveal a gap where trees stop. Doesn't change per-shot.
    private let sceneryDistanceMeters: Double

    // First-person defaults — cached so we can restore them from anywhere
    // (follow-cam completion, reloadNextShot safety net, etc.).
    private var fpCameraPosition = SCNVector3(0, 1.65, 0)
    private var fpCameraEuler = SCNVector3(0, 0, 0)
    private var fpFOV: CGFloat = 60

    /// True once `decorate()` has finished adding the heavy scenery (trees,
    /// grass, snow drifts, mountains, clouds, weather). Init only builds the
    /// minimum the player sees first frame (sky/fog/lights/camera/ground/
    /// target/rifle/rangemarkers/flag) so rematch isn't a multi-second freeze.
    private(set) var decorated = false

    init(station: ShotStation) {
        self.station = station
        self.palette = Palette.forStation(theme: station.sceneTheme, timeOfDay: station.timeOfDay)
        self.rig = FirstPersonRig(palette: self.palette)
        // Build all distance-independent scenery for the longest possible
        // shot (matches the 800 yd / ~732 m clamp in DeterministicRange).
        // The mountain rings and far tree wall are laid out RELATIVE to
        // sceneryDistanceMeters, so it has to sit BEYOND the longest shot
        // — otherwise a 600+ yd target ends up behind the mountains and
        // the player can't see it at all. 850 m clears the 731 m max
        // with comfortable margin.
        self.sceneryDistanceMeters = 850.0
        super.init()

        background.contents = SkyMaker.skyImage(palette: palette)
        fogColor = palette.atmosphere
        fogStartDistance = 30
        // Fog ramp ends well PAST the target so the target itself
        // doesn't sit in heavy haze. Pinline used target + 80 m which
        // worked for 50 m Pinline archery shots but at 600 yd put the boss in
        // ~85% fog — invisible.
        fogEndDistance = CGFloat(station.distanceMeters) * 2.0 + 400
        fogDensityExponent = 1.6

        // CORE — visible foreground props the player MUST see the moment
        // the LoadingSplash dismisses (lights, camera, ground, rifle rig,
        // target, range markers, wind flag). Total under 100 nodes. The
        // heavy backdrop (trees, grass, mountains, snow drifts, clouds,
        // weather — 400+ nodes worst case) is deferred to decorate() which
        // runs one runloop tick later so the rematch tap feels snappy.
        buildLights()
        buildCamera()
        buildGround()
        if station.sceneTheme == .coastalBluff {
            buildOcean()
        }
        rootNode.addChildNode(rangeMarkersGroup)
        buildRangeMarkers()
        buildFirstPersonRig()
        buildTarget()
        buildWindFlag()
        // buildFlyingBullet is deferred to decorate() — the bullet node
        // is hidden until the first shot is fired so it's invisible at
        // first frame, no need to spend init-time allocating the brass
        // capsule + tracer cylinder + their materials on the cold-start
        // critical path.
    }

    /// Add the heavy backdrop scenery (trees, grass, mountains, snow drifts,
    /// clouds, weather) — 400+ nodes worst case. Deferred to a runloop tick
    /// after init so the SwiftUI route swap to GameView can render the
    /// LoadingSplash → core scene transition smoothly before the main thread
    /// is taxed.
    ///
    /// **Staggered across runloop ticks.** Originally this ran every builder
    /// in one SCNTransaction — minimal render-tree rebuild overhead, but the
    /// main thread froze for the duration of GrassField (6 000-blade vertex
    /// build) + buildScenery (~100 TreeMaker.vegetation calls, each with
    /// 6 nodes). On a cold-start simulator that easily blew through a
    /// second. The new chunked pass yields control between each chunk via
    /// `DispatchQueue.main.async` so SwiftUI gets a paint tick in
    /// between — the player sees the scenery FADE in instead of staring
    /// at a frozen pre-decorated lane. Each chunk wraps in its own
    /// SCNTransaction so SceneKit batches the inserts within the chunk.
    ///
    /// Idempotent; safe to call once per scene lifetime.
    func decorate() {
        guard !decorated else { return }
        decorated = true

        // Chunk 1: cheap items + the bullet node. Yields immediately so
        // the route's first paint is unblocked.
        SCNTransaction.begin()
        SCNTransaction.disableActions = true
        SCNTransaction.animationDuration = 0
        buildFlyingBullet()
        buildSnowDrifts()   // only does work when station.weather == .snow
        SCNTransaction.commit()

        // Chunk 2: grass (6 000-blade vertex build is the single biggest
        // CPU cost in decorate). Pushed to the next runloop tick so the
        // route's first paint comes BEFORE we eat the grass build.
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            SCNTransaction.begin()
            SCNTransaction.disableActions = true
            SCNTransaction.animationDuration = 0
            self.buildGrass()
            SCNTransaction.commit()

            // Chunk 3: mountains (concentric rings of peaks — moderate).
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                SCNTransaction.begin()
                SCNTransaction.disableActions = true
                SCNTransaction.animationDuration = 0
                self.buildMountains()
                SCNTransaction.commit()

                // Chunk 4: scenery (the densest layer — ~100 tree composites,
                // each with 6 child nodes). Splitting this off lets SwiftUI
                // present the user with grass + mountains FIRST, then the
                // tree wall settles in.
                DispatchQueue.main.async { [weak self] in
                    guard let self = self else { return }
                    SCNTransaction.begin()
                    SCNTransaction.disableActions = true
                    SCNTransaction.animationDuration = 0
                    self.buildScenery()
                    SCNTransaction.commit()

                    // Chunk 5: sky/clouds + weather. Visually least
                    // critical — most stations either run on a clear day
                    // or with very few precipitation particles, so the
                    // user almost never notices this chunk arrive last.
                    DispatchQueue.main.async { [weak self] in
                        guard let self = self else { return }
                        SCNTransaction.begin()
                        SCNTransaction.disableActions = true
                        SCNTransaction.animationDuration = 0
                        if self.station.timeOfDay == .night {
                            self.rootNode.addChildNode(CelestialMaker.nightSky(distance: Float(self.sceneryDistanceMeters)))
                        } else {
                            self.buildClouds()
                        }
                        if let weather = WeatherMaker.node(for: self.station.weather, wind: self.station.wind) {
                            self.rootNode.addChildNode(weather)
                        }
                        SCNTransaction.commit()
                    }
                }
            }
        }
    }

    /// Reposition the per-shot elements (target, camera, wind flag, range
    /// markers, fog) without rebuilding the heavy parts of the scene. Called
    /// every time the player advances to a new station. Cheap — typically a
    /// few node mutations and one face-geometry swap when the target kind changes.
    func updateForStation(_ newStation: ShotStation) {
        let distChanged   = newStation.distanceMeters != station.distanceMeters
        let targetChanged = newStation.target != station.target
        let bullseyeYChanged = newStation.target.bullseyeHeightMeters != station.target.bullseyeHeightMeters
        let windChanged   = newStation.wind.headingRadians != station.wind.headingRadians
            || newStation.wind.speedMetersPerSecond != station.wind.speedMetersPerSecond

        station = newStation

        if distChanged || bullseyeYChanged {
            let bullseyeY = Float(newStation.target.bullseyeHeightMeters)
            // Move the boss to the new distance AND height. For animals the
            // bullseye = heart (e.g. 0.95m for whitetail, 0.62m for boar);
            // for Olympic it stays at 1.30m boss centre.
            targetNode.position = SCNVector3(0, bullseyeY, -Float(newStation.distanceMeters))
            // Re-aim the first-person camera at the new bullseye Y so the
            // SwiftUI peep overlay (screen centre) always lines up with the
            // actual scoring centre.
            SCNTransaction.begin()
            SCNTransaction.animationDuration = 0
            SCNTransaction.disableActions = true
            cameraNode.position = SCNVector3(0, 1.65, 0)
            cameraNode.look(at: SCNVector3(0, bullseyeY, -Float(newStation.distanceMeters)))
            SCNTransaction.commit()
            fpCameraPosition = cameraNode.position
            fpCameraEuler = cameraNode.eulerAngles

            // Fog depth follows target distance, with the SAME formula the
            // init() uses (`distance * 2.0 + 400`). The earlier tight
            // formula (`+ 80`) wasn't a problem on the initial station —
            // init() uses the wider ramp — but on EVERY station change
            // after the first, the fog clamped to `target + 80 m`. At
            // 300 yd + the bottle / animal / Olympic boss sat in 70 %+
            // fog and effectively disappeared. This was the user-reported
            // "the bottle position changes between rounds and the bottle
            // doesn't load" — it's there, just buried in fog.
            fogEndDistance = CGFloat(newStation.distanceMeters) * 2.0 + 400

            // Wind flag pole always sits halfway down the lane.
            windFlagNode.position = SCNVector3(3.0, 1.5, -Float(newStation.distanceMeters) / 2)

            // Range markers depend on station distance — rebuild (≤5 nodes).
            rangeMarkersGroup.childNodes.forEach { $0.removeFromParentNode() }
            buildRangeMarkers()
        }

        // **Force-rebuild the face when the new station needs a fresh
        // target, not just when the target KIND changes.** The original
        // `if targetChanged` only rebuilt on bottleSmall → bottleMedium
        // style transitions; same-kind transitions (bottleSmall@100yd →
        // bottleSmall@200yd) kept the existing face, which
        // `shatterTargetIfBottle` had set to isHidden=true. The next
        // bottle then never appeared on the lane — exactly the bug the
        // user reported. The check is broadened to: rebuild if the kind
        // changed, OR if the face we have is currently hidden (someone
        // shattered it on the prior shot and we need a clean one).
        let needsFreshFace = targetChanged
            || (targetFaceNode?.isHidden ?? false)
        if needsFreshFace {
            // Swap the visible target body (animal silhouette vs olympic
            // disc vs bottle). Stands stay; only the body geometry node
            // changes.
            targetFaceNode?.removeFromParentNode()
            let face = TargetGeometry.node(for: newStation.target)
            targetNode.addChildNode(face)
            targetFaceNode = face
            // Animals get a slow lateral wander + gait bob. Olympic /
            // steel / bottle targets are no-ops in TargetMover.
            TargetMover.applyWalk(to: face, kind: newStation.target)
        }

        if windChanged, let flagVisual = windFlagVisualNode {
            // Re-orient the existing flag node + re-trigger the wave
            // animation for the new wind speed. Same yaw/position math as
            // buildWindFlag — flag extends downwind from the pole.
            let h = Float(newStation.wind.headingRadians)
            let halfWidth: Float = 0.3
            flagVisual.position = SCNVector3(
                halfWidth * sin(h),
                0,
                halfWidth * cos(h)
            )
            flagVisual.eulerAngles = SCNVector3(0, h - .pi / 2, 0)
            flagVisual.removeAllAnimations()
            if newStation.wind.speedMetersPerSecond > 0.5 {
                let wave = CABasicAnimation(keyPath: "eulerAngles.x")
                wave.fromValue = 0
                wave.toValue = 0.20
                wave.duration = max(0.4, 1.5 - newStation.wind.speedMetersPerSecond / 10)
                wave.autoreverses = true
                wave.repeatCount = .infinity
                flagVisual.addAnimation(wave, forKey: "wave")
            }
        }
    }

    private func buildGrass() {
        // Skip grass for desert (sand) and for snow (snowpack covers the grass).
        guard station.sceneTheme != .desertCanyon else { return }
        guard station.weather != .snow else { return }

        let grass = GrassField.make(
            palette: palette,
            wind: station.wind,
            rangeMeters: Float(sceneryDistanceMeters) + 20
        )
        rootNode.addChildNode(grass)
    }

    private func buildClouds() {
        rootNode.addChildNode(CloudLayer.make(
            palette: palette,
            wind: station.wind,
            anchorY: 70,
            timeOfDay: station.timeOfDay
        ))
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not used") }

    // MARK: - Lights & Camera

    private func buildLights() {
        var cfg = lightingConfig(for: station.timeOfDay)

        // Snow scenes: shift the sun cooler and crank ambient. Snow scatters
        // light everywhere — flat shading under a warm sun reads as dirt.
        if station.weather == .snow {
            cfg = LightingConfig(
                sunColor: UIColor(red: 0.95, green: 0.97, blue: 1.0, alpha: 1),
                sunIntensity: max(cfg.sunIntensity, 900),
                sunAngle: cfg.sunAngle,
                ambient: max(cfg.ambient, 0.70)
            )
        }

        let sun = SCNLight()
        sun.type = .directional
        sun.color = cfg.sunColor
        sun.intensity = cfg.sunIntensity
        // Shadows OFF. The shadow pass was:
        //   * an extra Metal render pass (sun POV → shadow depth map)
        //   * a 768² depth texture allocation + GPU sync on every route
        //     change (suspected SIGKILL cause when results→menu held the
        //     ~2MB texture in flight)
        //   * shadow lookup in the main pass for every fragment
        // Removing it is the single biggest GPU win — and the low-poly,
        // flat-shaded art style genuinely does not need cast shadows. The
        // ambient + sun lambert lighting already gives objects volume.
        sun.castsShadow = false
        let sunNode = SCNNode()
        sunNode.light = sun
        sunNode.eulerAngles = cfg.sunAngle
        rootNode.addChildNode(sunNode)

        let ambient = SCNLight()
        ambient.type = .ambient
        // Snow has a cool-blue ambient (skylight bounce off snow). Otherwise
        // the ambient is a neutral grey tied to the time of day.
        if station.weather == .snow {
            ambient.color = UIColor(red: 0.80, green: 0.84, blue: 0.90, alpha: 1)
        } else {
            ambient.color = UIColor(white: cfg.ambient, alpha: 1)
        }
        let ambientNode = SCNNode()
        ambientNode.light = ambient
        rootNode.addChildNode(ambientNode)

        // Night gets a soft moon-direction fill so silhouettes don't go pure black.
        if station.timeOfDay == .night {
            let moon = SCNLight()
            moon.type = .directional
            moon.color = UIColor(red: 0.65, green: 0.72, blue: 0.95, alpha: 1)
            moon.intensity = 240
            let moonNode = SCNNode()
            moonNode.light = moon
            moonNode.eulerAngles = SCNVector3(-Float.pi / 4, Float.pi / 8, 0)
            rootNode.addChildNode(moonNode)
        }
    }

    private struct LightingConfig {
        let sunColor: UIColor
        let sunIntensity: CGFloat
        let sunAngle: SCNVector3
        let ambient: CGFloat
    }

    private func lightingConfig(for tod: TimeOfDay) -> LightingConfig {
        switch tod {
        case .noon:
            return LightingConfig(
                sunColor: UIColor(white: 1.0, alpha: 1),
                sunIntensity: 1000,
                sunAngle: SCNVector3(-Float.pi / 3, Float.pi / 5, 0),
                ambient: 0.55
            )
        case .sunrise:
            return LightingConfig(
                sunColor: UIColor(red: 1.0, green: 0.82, blue: 0.60, alpha: 1),
                sunIntensity: 800,
                sunAngle: SCNVector3(-Float.pi / 8, Float.pi / 3, 0),
                ambient: 0.45
            )
        case .sunset:
            return LightingConfig(
                sunColor: UIColor(red: 1.0, green: 0.65, blue: 0.42, alpha: 1),
                sunIntensity: 760,
                sunAngle: SCNVector3(-Float.pi / 8, -Float.pi / 3, 0),
                ambient: 0.40
            )
        case .night:
            return LightingConfig(
                sunColor: UIColor(red: 0.55, green: 0.62, blue: 0.85, alpha: 1),
                sunIntensity: 220,
                sunAngle: SCNVector3(-Float.pi / 4, Float.pi / 6, 0),
                ambient: 0.20
            )
        }
    }

    private func buildCamera() {
        let camera = SCNCamera()
        camera.zNear = 0.02
        // zFar bumped from 500 to 2500 — Ridgeshot stations go to 731 m
        // (800 yd) and the scenery wall sits at 850 m. Anything beyond
        // 500 m was being SILENTLY CLIPPED out of the render, which is
        // why 600+ yd targets read as 'completely invisible' even with
        // the scope crunched to 50×. 2500 m comfortably covers the
        // longest station plus the far mountain ring + sky dome.
        camera.zFar = 2500
        camera.fieldOfView = 60
        // Explicit horizontal projection so that `fieldOfView` is measured
        // across the screen WIDTH. AimCalibration.metersPerPointConstant
        // uses screen.width to compute the pin's pts/m scale, so for the
        // reticle's vertical offset to match the bullet's actual rendered
        // vertical offset the camera MUST project horizontally. If the
        // default were ever .vertical, the pin would show vertical aim at
        // half the pixel-offset that the bullet actually lands at — making
        // bullets appear "low" relative to where the reticle was pointing
        // (which is exactly what the user reported on Olympic mode).
        camera.projectionDirection = .horizontal
        cameraNode.camera = camera
        cameraNode.name = "camera"
        cameraNode.position = SCNVector3(0, 1.65, 0)
        // Look at the actual visible bullseye/heart — Olympic centre, animal
        // heart, etc. — so the SwiftUI peep overlay's centre lands on the
        // exact pixel of the visible scoring centre. updateForStation
        // re-aims this every shot.
        cameraNode.look(at: SCNVector3(
            0,
            Float(station.target.bullseyeHeightMeters),
            -Float(station.distanceMeters)
        ))
        rootNode.addChildNode(cameraNode)

        // Cache the resolved first-person pose so we can restore it after any animation.
        fpCameraPosition = cameraNode.position
        fpCameraEuler = cameraNode.eulerAngles
        fpFOV = 60
    }

    /// Restore the camera to the first-person pose and reparent the rifle rig back under
    /// the camera (in case follow-cam orphaned it). Safe to call any time.
    func restoreFirstPerson() {
        SCNTransaction.begin()
        SCNTransaction.animationDuration = 0
        SCNTransaction.disableActions = true
        cameraNode.position = fpCameraPosition
        cameraNode.eulerAngles = fpCameraEuler
        cameraNode.camera?.fieldOfView = fpFOV
        // If the rig has been re-parented to rootNode by follow-cam, snap it back.
        if rig.root.parent !== cameraNode {
            rig.root.removeFromParentNode()
            cameraNode.addChildNode(rig.root)
        }
        // Reset the rig's local transform too — follow-cam may have written world transform into it.
        rig.root.position = SCNVector3(0, 0, 0)
        rig.root.eulerAngles = SCNVector3(0, 0, 0)
        SCNTransaction.commit()
    }

    // MARK: - Ground

    private func buildGround() {
        // Pick the dominant ground colour based on theme + weather. Snow flips
        // to a white snowpack ground + drifts. Desert keeps its sand. Otherwise
        // grass colour from the palette.
        let snowing = station.weather == .snow

        let len: CGFloat = CGFloat(sceneryDistanceMeters) + 200
        let plane = SCNPlane(width: 400, height: len)
        let mat = SCNMaterial()
        if snowing {
            // Snow looks like DIRT under warm-tinted sun + low ambient (sunrise,
            // sunset). Boost emission so the snow stays bright even when the sun
            // lights it from a shallow angle, and bias toward a slight cool tint
            // so it reads as cold snow rather than warm dust. Lambert keeps the
            // soft shading we get from the sun without going pure flat.
            mat.lightingModel = .lambert
            mat.diffuse.contents = UIColor(red: 0.97, green: 0.98, blue: 1.00, alpha: 1)
            mat.emission.contents = UIColor(red: 0.55, green: 0.60, blue: 0.68, alpha: 1)
        } else {
            mat.lightingModel = .lambert
            mat.diffuse.contents = palette.grassNear
        }
        plane.materials = [mat]
        let node = SCNNode(geometry: plane)
        node.eulerAngles.x = -.pi / 2
        node.position = SCNVector3(0, 0, -Float(sceneryDistanceMeters) / 2 - 20)
        node.castsShadow = false
        rootNode.addChildNode(node)

        let strip = SCNPlane(width: 400, height: 8)
        let stripMat = SCNMaterial()
        if snowing {
            stripMat.lightingModel = .constant
            stripMat.diffuse.contents = UIColor(red: 0.95, green: 0.97, blue: 1.00, alpha: 1)
        } else {
            stripMat.lightingModel = .constant
            stripMat.diffuse.contents = palette.grassFar
        }
        strip.materials = [stripMat]
        let stripNode = SCNNode(geometry: strip)
        stripNode.eulerAngles.x = -.pi / 2
        stripNode.position = SCNVector3(0, 0.005, -Float(sceneryDistanceMeters) - 20)
        rootNode.addChildNode(stripNode)

        // Snow drifts moved to buildSnowDrifts() and called from decorate()
        // so the ~250-sphere allocation doesn't tax the rematch tap.
    }

    /// Mix of LARGE piles (snowdrifts up against trees/edges) and SMALL lumps
    /// (rough surface) — makes the ground read as actual snowpack instead of
    /// flat dirt. Together ~170 spheres, hot enough that we want this deferred
    /// to decorate() instead of running synchronously in init.
    private func buildSnowDrifts() {
        guard station.weather == .snow else { return }

        // Bigger snowdrifts — piled up further from the lane.
        // Cut 60 → 35 for perf. The remaining drifts are scaled wider
        // (1.2-2.0× X/Z) so the lateral coverage is preserved.
        for _ in 0..<35 {
            let side: Float = Bool.random() ? -1 : 1
            let x = side * Float.random(in: 3.0...26)
            let z = Float.random(in: -Float(sceneryDistanceMeters) - 16 ... -3)
            let radius = CGFloat.random(in: 0.55...1.10)
            let drift = SCNSphere(radius: radius)
            drift.segmentCount = 6
            let driftMat = SCNMaterial()
            driftMat.lightingModel = .lambert
            driftMat.diffuse.contents = UIColor.white
            driftMat.emission.contents = UIColor(red: 0.55, green: 0.60, blue: 0.68, alpha: 1)
            drift.materials = [driftMat]
            let n = SCNNode(geometry: drift)
            n.position = SCNVector3(x, Float(radius * 0.35), z)
            n.scale = SCNVector3(
                Float.random(in: 1.2...2.0),
                Float.random(in: 0.35...0.55),
                Float.random(in: 1.2...2.0)
            )
            n.castsShadow = false
            rootNode.addChildNode(n)
        }
        // Smaller lumps everywhere — texture for the snow surface.
        // 180 → 110 → 60. The bigger drifts carry the visual load;
        // the lumps are mostly hidden by fog/distance anyway.
        for _ in 0..<60 {
            let side: Float = Bool.random() ? -1 : 1
            let x = side * Float.random(in: 1.5...30)
            let z = Float.random(in: -Float(sceneryDistanceMeters) - 12 ... -2)
            let radius = CGFloat.random(in: 0.16...0.38)
            let bump = SCNSphere(radius: radius)
            bump.segmentCount = 4
            let bumpMat = SCNMaterial()
            bumpMat.lightingModel = .lambert
            bumpMat.diffuse.contents = UIColor.white
            bumpMat.emission.contents = UIColor(red: 0.55, green: 0.60, blue: 0.68, alpha: 1)
            bump.materials = [bumpMat]
            let n = SCNNode(geometry: bump)
            n.position = SCNVector3(x, Float(radius * 0.22), z)
            n.scale = SCNVector3(
                Float.random(in: 0.8...1.4),
                0.30,
                Float.random(in: 0.8...1.4)
            )
            n.castsShadow = false
            rootNode.addChildNode(n)
        }
    }

    // MARK: - Ocean (coastalBluff only — sea behind the cliff edge)

    /// Place a large saturated-blue plane just beyond the target. Combined with
    /// the pale sand ground + chalky-cliff mountains this makes "coast" read
    /// clearly. The water plane sits slightly below the bluff edge so it reads
    /// as the sea seen from the top of a cliff.
    private func buildOcean() {
        let oceanZ = -Float(sceneryDistanceMeters) - 35
        let water = SCNPlane(width: 600, height: 320)
        let mat = SCNMaterial()
        mat.lightingModel = .constant   // self-illuminated, no shadows on water
        mat.diffuse.contents = UIColor(r: 56, g: 124, b: 178)
        mat.emission.contents = UIColor(r: 22, g: 60, b: 96)
        water.materials = [mat]
        let node = SCNNode(geometry: water)
        node.eulerAngles.x = -.pi / 2
        node.position = SCNVector3(0, -0.4, oceanZ)    // below the bluff edge
        node.castsShadow = false
        rootNode.addChildNode(node)

        // Lighter foam strip where the water meets the cliff base — gives the
        // ocean a horizon line and depth instead of one flat blue rectangle.
        let foam = SCNPlane(width: 600, height: 1.8)
        let foamMat = SCNMaterial()
        foamMat.lightingModel = .constant
        foamMat.diffuse.contents = UIColor(r: 220, g: 232, b: 240)
        foam.materials = [foamMat]
        let foamNode = SCNNode(geometry: foam)
        foamNode.eulerAngles.x = -.pi / 2
        foamNode.position = SCNVector3(0, -0.38, oceanZ + 158)  // closer edge of ocean
        foamNode.castsShadow = false
        rootNode.addChildNode(foamNode)
    }

    // MARK: - Mountains (real 3D low-poly peaks)

    private func buildMountains() {
        // Three rings at increasing distance — front ring sits just past the target,
        // so silhouettes hug the horizon properly with no floating gap.
        let baseZ = -Float(sceneryDistanceMeters)
        let rings: [(distance: Float, height: Float, color: UIColor, count: Int, spread: Float)] = [
            (baseZ - 40,  16, palette.mountainNear, 8,  220),
            (baseZ - 90,  24, palette.mountainMid,  10, 280),
            (baseZ - 160, 34, palette.mountainFar, 12, 340)
        ]
        for (dist, height, color, count, spread) in rings {
            for i in 0..<count {
                let xCenter = -spread / 2 + spread * Float(i) / Float(count - 1)
                let peak = MountainMaker.peakNode(
                    height: CGFloat(height) * CGFloat.random(in: 0.7...1.20),
                    baseWidth: CGFloat(height) * CGFloat.random(in: 1.6...2.4),
                    color: color
                )
                peak.position = SCNVector3(xCenter + Float.random(in: -8...8), 0, dist + Float.random(in: -6...6))
                rootNode.addChildNode(peak)
            }
        }
    }

    /// Range markers used to be small flagged poles at 10/20/30/40/50 m.
    /// They've been removed because the player was mistaking them for
    /// scattered wind flags. The HUD already shows the exact distance to
    /// target, so visual range markers are redundant. The empty function +
    /// rangeMarkersGroup is kept so updateForStation's clear/rebuild path
    /// still compiles without changing its signature.
    private func buildRangeMarkers() {
        // intentionally empty
    }

    // MARK: - Scenery

    private func buildScenery() {
        // Vegetation density is theme-aware: forest/alpine/coastal = dense forest feel
        // built up in THREE depth bands so the woods read as a wall, not scattered
        // points. Desert = much sparser (saguaros stand alone in the landscape).
        let isDesert = station.sceneTheme == .desertCanyon

        let sceneryDist = Float(sceneryDistanceMeters)
        if isDesert {
            // Desert: sparse cacti.
            for side: Float in [-1, 1] {
                for _ in 0..<12 {
                    let xOffset: Float = Float.random(in: 5.5...30)
                    let x = side * xOffset
                    let z = Float.random(in: -sceneryDist - 50 ... -3)
                    let plant = TreeMaker.vegetation(
                        palette: palette,
                        theme: station.sceneTheme,
                        isFar: z < -sceneryDist / 2
                    )
                    plant.position = SCNVector3(x, 0, z)
                    rootNode.addChildNode(plant)
                }
            }
        } else {
            // Forest/alpine/coast: dense, layered planting in three depth bands
            // to create a real "wall of trees" silhouette. Counts brought
            // back down to the Pinline-equivalent 10/14/18 per band (~84
            // total) — at 22/38/50 (~220) the SCN render tree had ~800
            // extra nodes, and dismantleUIView on match-complete was
            // taking 15-20 s of synchronous main-thread CPU. The canopies
            // overlap heavily in screen-space so the wall still reads as
            // dense at the lower count.
            let bands: [(zRange: ClosedRange<Float>, xRange: ClosedRange<Float>, perSide: Int)] = [
                // Near band — close trees the player can see trunks of.
                // Absolute Z range so it stays "near the player" even
                // when sceneryDist scales up for long rifle shots.
                (-150 ... -4,
                 4.5...18, 10),
                // Mid band — intermediate fill. Also absolute so the
                // density stays believable; if we let it stretch to
                // sceneryDist*0.7 the trees got too sparse to read as
                // forest.
                (-450 ... -120,
                 8...50, 14),
                // Far band — the distant tree-wall just BEHIND the
                // longest shot. Hugs sceneryDist so it's always past
                // the furthest target a station can spawn.
                (-sceneryDist - 50 ... -sceneryDist + 20,
                 14...80, 18)
            ]

            for side: Float in [-1, 1] {
                for band in bands {
                    for _ in 0..<band.perSide {
                        let xOffset = Float.random(in: band.xRange)
                        let x = side * xOffset
                        let z = Float.random(in: band.zRange)
                        let plant = TreeMaker.vegetation(
                            palette: palette,
                            theme: station.sceneTheme,
                            isFar: z < -sceneryDist / 2
                        )
                        plant.position = SCNVector3(x, 0, z)
                        // Random yaw + light scale jitter so the rows don't read as
                        // identical clones.
                        plant.eulerAngles.y = Float.random(in: 0...(2 * .pi))
                        let s = Float.random(in: 0.85...1.20)
                        plant.scale = SCNVector3(s, s, s)
                        rootNode.addChildNode(plant)
                    }
                }
            }

            // The Phase 4 mid-lane occluder band was removed — even at
            // 2–5 m off-axis the trunks landed in front of the Olympic
            // boss when the player scoped in. The three depth bands above
            // already give the scene plenty of wilderness density.
        }

        // Bushes/dead-brush spread outside the lane. Cut from 35 → 22
        // for the perf pass — the bushes are visually noisy and at the
        // density we had they double-counted with the near-band trees.
        let bushCount = isDesert ? 8 : 22
        for _ in 0..<bushCount {
            let side: Float = Bool.random() ? -1 : 1
            let xOffset = Float.random(in: 4...32)
            let x = side * xOffset
            let z = Float.random(in: -sceneryDist - 10 ... -3)
            let bush: SCNNode
            if isDesert {
                bush = TreeMaker.deadBush(palette: palette)
            } else {
                bush = TreeMaker.bush(palette: palette)
            }
            bush.position = SCNVector3(x, 0, z)
            rootNode.addChildNode(bush)
        }

        // Desert: scatter a few low rocks/boulders near the shooting area for
        // additional "this is the desert" cues.
        if isDesert {
            for _ in 0..<14 {
                let side: Float = Bool.random() ? -1 : 1
                let x = side * Float.random(in: 4...22)
                let z = Float.random(in: -sceneryDist - 6 ... -2)
                let radius = CGFloat.random(in: 0.18...0.40)
                let rock = SCNSphere(radius: radius)
                rock.segmentCount = 8
                rock.materials = [MaterialMaker.lambert(color: palette.rock)]
                let n = SCNNode(geometry: rock)
                n.position = SCNVector3(x, Float(radius * 0.55), z)
                n.scale = SCNVector3(1.0, 0.5, 1.0)   // flatten into a low boulder
                rootNode.addChildNode(n)
            }
        }
    }

    // MARK: - Rifle + bullet + target + flag

    private func buildFirstPersonRig() {
        cameraNode.addChildNode(rig.root)
    }

    private func buildFlyingBullet() {
        // Anchor at the bullet TIP (local z=0). The bullet body + tracer
        // streak extend BACKWARD (+z) so when flyingBullet.position lands
        // at the target plane the impact point is the tip — same model
        // the trajectory math assumes.
        //
        // Real rifle rounds are virtually invisible in flight; the eye
        // needs a streak to track during the follow-cam. We render a
        // tiny brass-coloured bullet at the tip plus a short additive
        // tracer cylinder trailing it — reads as a high-velocity round
        // without looking like an actual visible projectile.

        // Bullet body — small brass capsule at the tip.
        let bullet = SCNCapsule(capRadius: 0.005, height: 0.028)
        bullet.materials = [MaterialMaker.constant(color: UIColor(red: 0.92, green: 0.78, blue: 0.42, alpha: 1))]
        let bulletNode = SCNNode(geometry: bullet)
        bulletNode.eulerAngles.x = Float.pi / 2
        bulletNode.position = SCNVector3(0, 0, 0.014)
        flyingBullet.addChildNode(bulletNode)

        // Tracer streak — thin additive cylinder behind the bullet. The
        // diffuse colour is updated mid-match by `setTrailColor(_:)`
        // when the active shooter changes (pass-and-play swap, or in
        // online/iMessage where each player has their own assigned
        // colour). The material reference is kept on `self` so the
        // recolour is a single property assignment, not a node walk.
        let tracer = SCNCylinder(radius: 0.0025, height: 0.40)
        let tracerMat = SCNMaterial()
        tracerMat.lightingModel = .constant
        tracerMat.diffuse.contents = currentTrailColor
        tracerMat.blendMode = .add
        tracer.materials = [tracerMat]
        self.tracerMaterial = tracerMat
        let tracerNode = SCNNode(geometry: tracer)
        tracerNode.eulerAngles.x = Float.pi / 2
        tracerNode.position = SCNVector3(0, 0, 0.22)
        flyingBullet.addChildNode(tracerNode)

        flyingBullet.isHidden = true
        rootNode.addChildNode(flyingBullet)
    }

    /// Build the boss + (Olympic only) stands once. The face/animal body is
    /// held in `targetFaceNode` so it can be swapped when the target kind
    /// changes between stations. The targetNode position is the visible
    /// bullseye / heart kill zone — the camera lookAt + the trajectory's
    /// final point both use targetNode.position so they always agree.
    private func buildTarget() {
        targetNode.position = SCNVector3(
            0,
            Float(station.target.bullseyeHeightMeters),
            -Float(station.distanceMeters)
        )

        // Note: target stands are baked into TargetGeometry's olympicNode()
        // now (Olympic boss only — animals stand on their own legs).
        let face = TargetGeometry.node(for: station.target)
        targetNode.addChildNode(face)
        targetFaceNode = face
        // Animals get a slow lateral wander + gait bob so the scene reads
        // as living wilderness instead of a foam-target shooting range.
        // Olympic targets are no-ops in TargetMover.
        TargetMover.applyWalk(to: face, kind: station.target)
        rootNode.addChildNode(targetNode)
    }

    /// Build the wind flag once. The visual flag is held in `windFlagVisualNode`
    /// so updateForStation can re-orient and re-animate it when the wind
    /// changes — without recreating any geometry.
    private func buildWindFlag() {
        windFlagNode.position = SCNVector3(3.0, 1.5, -Float(station.distanceMeters) / 2)
        let pole = SCNCylinder(radius: 0.02, height: 3)
        pole.materials = [MaterialMaker.lambert(color: UIColor(white: 0.85, alpha: 1))]
        let poleNode = SCNNode(geometry: pole)
        poleNode.position = SCNVector3(0, -1.5, 0)
        windFlagNode.addChildNode(poleNode)

        // Flag rectangle attached to the pole's top. The flag should
        // EXTEND from the pole IN THE WIND'S VELOCITY DIRECTION (downwind).
        // Wind velocity in scene coords: (sin h, 0, cos h) where h is the
        // headingRadians as defined in Wind.swift (positive cos h = head
        // wind = velocity toward +Z = toward shooter).
        //
        // For an SCNPlane whose long axis is local X and normal is local
        // +Z, rotating around Y by (h - π/2) maps local X to (sin h, 0,
        // cos h) — exactly the wind direction. Positioning the flag node
        // at half-width along the wind direction makes the flag's near
        // edge sit AT the pole and its far edge extend downwind.
        //
        // Previously yaw was `h + π/2`, which was 180° off — the flag
        // pointed UPWIND. That's why it visually contradicted the wind
        // HUD readout.
        let flag = SCNPlane(width: 0.6, height: 0.35)
        let mat = MaterialMaker.lambert(color: palette.accent)
        mat.isDoubleSided = true
        flag.materials = [mat]
        let flagNode = SCNNode(geometry: flag)
        let yaw = Float(station.wind.headingRadians - .pi / 2)
        let halfWidth: Float = 0.3
        flagNode.position = SCNVector3(
            halfWidth * sin(Float(station.wind.headingRadians)),
            0,
            halfWidth * cos(Float(station.wind.headingRadians))
        )
        flagNode.eulerAngles = SCNVector3(0, yaw, 0)
        windFlagNode.addChildNode(flagNode)
        windFlagVisualNode = flagNode

        if station.wind.speedMetersPerSecond > 0.5 {
            let wave = CABasicAnimation(keyPath: "eulerAngles.x")
            wave.fromValue = 0
            wave.toValue = 0.20
            wave.duration = max(0.4, 1.5 - station.wind.speedMetersPerSecond / 10)
            wave.autoreverses = true
            wave.repeatCount = .infinity
            flagNode.addAnimation(wave, forKey: "wave")
        }
        rootNode.addChildNode(windFlagNode)
    }

    // MARK: - Public hooks

    func loose(trajectory: [SIMD3<Float>], duration: Double, followCam: Bool, targetWasHit: Bool, onImpact: (() -> Void)? = nil, completion: @escaping () -> Void) {
        guard trajectory.count >= 2 else { completion(); return }
        rig.fire()

        // Build the world-frame flight path. The trajectory function returns points in
        // "muzzle frame" (y=0 at muzzle height) with the LAST point ending at hit.y
        // above the muzzle level. Real-world physics: bullet starts at the rifle's muzzle
        // and lands at the bullseye on the FRONT FACE of the boss.
        //
        // We do TWO corrections, BOTH linearly with z-progress so the parabolic shape
        // is preserved (a constant linear bias just tilts the parabola, it doesn't
        // distort the arc):
        //   1. bullseyeYOffset — interpolate from muzzle y to bullseye y over the flight
        //   2. bossFrontOffset — shift the landing point from the boss centerline to
        //      the boss front face, so the tip lodges in the FRONT, not the back.
        let muzzleWorld = SCNVector3(0, 1.65, 0)
        let targetCenterWorld = targetNode.position  // (0, 1.3, -distance)
        let bullseyeYOffset = targetCenterWorld.y - muzzleWorld.y  // -0.35
        let bossThickness: Float = 0.10
        let bossFrontOffset: Float = bossThickness / 2 + 0.005  // ~5.5cm closer to shooter

        let totalZ = abs(trajectory.last?.z ?? 1.0)
        let path: [SCNVector3] = trajectory.map { p in
            let progress = totalZ > 0 ? abs(p.z) / totalZ : 0
            return SCNVector3(
                p.x + muzzleWorld.x,
                p.y + muzzleWorld.y + bullseyeYOffset * progress,
                p.z + muzzleWorld.z + bossFrontOffset * progress
            )
        }
        flyingBullet.position = path[0]
        flyingBullet.isHidden = false

        // Follow-cam timeline (only when followCam=true):
        //   phase 1 — TRAIL    (duration: flightDuration * 4.5)  camera tracks bullet, zooming in
        //   phase 2 — HOLD     (duration: 0.7s)                  camera lingers on impact, slow orbit
        //   phase 3 — RETURN   (duration: 0.7s)                  camera dollies back to first-person
        // When followCam=false the bullet just flies and we're done.
        let flightDuration: TimeInterval = followCam ? duration * 4.5 : duration
        let holdDuration: TimeInterval = followCam ? 0.7 : 0
        let returnDuration: TimeInterval = followCam ? 0.7 : 0
        let totalDuration: TimeInterval = flightDuration + holdDuration + returnDuration

        let originalCamPos = cameraNode.position
        let originalCamRot = cameraNode.eulerAngles
        let originalFOV = cameraNode.camera?.fieldOfView ?? 60
        var rigParent: SCNNode?
        if followCam {
            rigParent = rig.root.parent
            let worldXform = rig.root.worldTransform
            rig.root.removeFromParentNode()
            rootNode.addChildNode(rig.root)
            rig.root.transform = worldXform
            cameraNode.camera?.fieldOfView = 42   // chase-cam FOV
        }

        // Cache impact-frame data for the HOLD phase to use without recomputing.
        let impactPoint = path.last!
        // One-shot flag for the moment the bullet crosses the impact
        // boundary inside customAction — bullet + tracer hide, black
        // bullet hole spawns on the target face.
        var impactSpawned = false

        // Freeze any walk + bob animation on the target face for the
        // duration of the bullet's flight. Animal targets walk while
        // the player aims, but the bullet's trajectory is locked when
        // the trigger breaks — so if the animal kept walking through
        // the flight, the body would slide a few cm by the time the
        // bullet arrived and the decal would land on the animal's
        // hindquarters instead of the spot the player aimed at. Pause
        // here, resume at the impact-moment block below (paired with
        // the decal spawn).
        targetFaceNode?.isPaused = true
        let preImpact = path[max(0, path.count - 2)]
        let impactForward = SCNVector3(
            impactPoint.x - preImpact.x,
            impactPoint.y - preImpact.y,
            impactPoint.z - preImpact.z
        )

        // Camera waypoints — phase 1 ends with the cam pulled back 1.8m so the target
        // isn't filling the frame. Phase 2 holds slightly to the side for the "lodged"
        // reveal. Phase 3 returns to first-person. Smoothstep between waypoints.
        let p1EndCamPos = SCNVector3(impactPoint.x, impactPoint.y + 0.40, impactPoint.z + 1.80)
        let p2EndCamPos = SCNVector3(impactPoint.x - 0.65, impactPoint.y + 0.30, impactPoint.z + 1.50)
        let p2EndFOV: CGFloat = 28

        let action = SCNAction.customAction(duration: totalDuration) { [weak self] node, elapsed in
            let e = Double(elapsed)
            guard let self = self else { return }

            // First tick past flightDuration is the impact moment.
            // Hide the bullet + tracer (rounds don't sit visible on the
            // target face after impact in real life — they smash or
            // pass through), then either stamp the bullet-hole decal
            // (paper / steel / animal targets) OR burst the bottle
            // into glass shards (bottleBlast). The bottle path skips
            // the decal entirely — a hit marker on a shattered bottle
            // reads wrong and would just float in mid-air. Walk
            // animation on the face also resumes so animals keep
            // moving through the follow-cam HOLD + RETURN phases.
            if e >= flightDuration && !impactSpawned {
                impactSpawned = true
                self.flyingBullet.isHidden = true
                if self.station.target.isBottle {
                    // Only burst the bottle when the bullet actually
                    // landed inside its body radius. Misses leave the
                    // bottle standing and we don't stamp a hit marker
                    // either — a glass shatter on a wide-by-three-cm
                    // miss reads wrong.
                    if targetWasHit {
                        self.shatterTargetIfBottle()
                    }
                } else {
                    self.spawnBulletHole(atWorldPosition: impactPoint)
                }
                self.targetFaceNode?.isPaused = false
                // Fire the caller-supplied impact callback so the SFX
                // lands at the moment the bullet arrives — not 1.5 s
                // later after the follow-cam HOLD + RETURN phases
                // complete. Only used for cinematic shots; non-
                // cinematic flights pass nil and the caller plays the
                // impact SFX from the completion block instead.
                onImpact?()
            }

            if e < flightDuration {
                // PHASE 1 — TRAIL
                let progress = e / flightDuration
                let idxF = progress * Double(path.count - 1)
                let i = min(path.count - 2, max(0, Int(idxF)))
                let t = Float(idxF - Double(i))
                let a = path[i]
                let b = path[i + 1]
                let interp = SCNVector3(
                    a.x + (b.x - a.x) * t,
                    a.y + (b.y - a.y) * t,
                    a.z + (b.z - a.z) * t
                )
                node.position = interp
                let dx = b.x - a.x, dy = b.y - a.y, dz = b.z - a.z
                let yaw = atan2(dx, -dz)
                let pitch = atan2(dy, sqrt(dx * dx + dz * dz))
                // Pitch is positive when bullet ascends. For SceneKit eulerAngles.x,
                // positive rotation around x tilts the bullet's tip UP. So use +pitch
                // directly (not negated) so descending bullets actually point down.
                node.eulerAngles = SCNVector3(pitch, yaw, 0)

                if followCam {
                    let cam = self.cameraNode
                    // Camera trails the bullet but PULLS BACK as it approaches impact
                    // so the final frame isn't 0.5m from the boss face (which made the
                    // target fill the whole screen and read as "flew through").
                    // Tail grows from 0.85m at start to 1.8m at impact.
                    let tail = Float(0.85 + progress * 0.95)
                    let lift = Float(0.25 + progress * 0.15)
                    cam.position = SCNVector3(interp.x, interp.y + lift, interp.z + tail)
                    let lookBlend = CGFloat(min(1, progress / 0.6))
                    let lookAhead = SCNVector3(interp.x + dx * 4, interp.y + dy * 4, interp.z + dz * 4)
                    let lookAt = SCNVector3(
                        lookAhead.x + (impactPoint.x - lookAhead.x) * Float(lookBlend),
                        lookAhead.y + (impactPoint.y - lookAhead.y) * Float(lookBlend),
                        lookAhead.z + (impactPoint.z - lookAhead.z) * Float(lookBlend)
                    )
                    cam.look(at: lookAt)
                    if progress > 0.7 {
                        let zoomT = CGFloat((progress - 0.7) / 0.3)
                        cam.camera?.fieldOfView = 42 - zoomT * 14   // 42° → 28°
                    }
                }

            } else if e < flightDuration + holdDuration {
                // PHASE 2 — HOLD: smoothly slide from p1EndCamPos → p2EndCamPos,
                // looking at the impact the whole time. No snap from phase 1.
                node.position = impactPoint
                if followCam {
                    let cam = self.cameraNode
                    let h = (e - flightDuration) / holdDuration               // 0…1
                    let s = h * h * (3 - 2 * h)                                  // smoothstep
                    cam.position = SCNVector3(
                        p1EndCamPos.x + (p2EndCamPos.x - p1EndCamPos.x) * Float(s),
                        p1EndCamPos.y + (p2EndCamPos.y - p1EndCamPos.y) * Float(s),
                        p1EndCamPos.z + (p2EndCamPos.z - p1EndCamPos.z) * Float(s)
                    )
                    cam.look(at: SCNVector3(impactPoint.x, impactPoint.y, impactPoint.z))
                    cam.camera?.fieldOfView = p2EndFOV
                }

            } else {
                // PHASE 3 — RETURN to first-person via eased dolly. Start from where
                // phase 2 ENDED (p2EndCamPos) and lerp to the original first-person pose.
                let returnT = min(1.0, (e - flightDuration - holdDuration) / returnDuration)
                let s = returnT * returnT * (3 - 2 * returnT)
                node.position = impactPoint
                if followCam {
                    let cam = self.cameraNode
                    cam.position = SCNVector3(
                        p2EndCamPos.x + (originalCamPos.x - p2EndCamPos.x) * Float(s),
                        p2EndCamPos.y + (originalCamPos.y - p2EndCamPos.y) * Float(s),
                        p2EndCamPos.z + (originalCamPos.z - p2EndCamPos.z) * Float(s)
                    )
                    cam.eulerAngles = SCNVector3(
                        cam.eulerAngles.x + (originalCamRot.x - cam.eulerAngles.x) * Float(s),
                        cam.eulerAngles.y + (originalCamRot.y - cam.eulerAngles.y) * Float(s),
                        cam.eulerAngles.z + (originalCamRot.z - cam.eulerAngles.z) * Float(s)
                    )
                    cam.camera?.fieldOfView = p2EndFOV + (originalFOV - p2EndFOV) * s
                }
                _ = impactForward
            }
        }

        flyingBullet.runAction(action) { [weak self] in
            guard let self = self else { completion(); return }
            if followCam {
                // Phase 3 should have landed us at first-person. Snap final to be exact,
                // and ensure the rig is reparented + the rifle is ready for the next shot.
                self.restoreFirstPerson()
            }
            _ = rigParent
            completion()
        }
    }

    func reloadNextShot() {
        flyingBullet.isHidden = true
        rig.resetForNextShot()
        // Safety net: even if a previous follow-cam's completion was missed, restore
        // the first-person camera + rig parent before the next shot starts.
        restoreFirstPerson()
        // Same safety net for the animal-walk pause that loose() raises
        // — if the impact-moment branch in customAction was somehow
        // skipped (e.g. the action was interrupted), the face would
        // stay frozen between stations. Unconditionally clear here.
        targetFaceNode?.isPaused = false
        // **Restore a fresh target face if the previous shot hid it.**
        // `shatterTargetIfBottle` sets `face.isHidden = true` so the
        // burst particles don't fight with the geometry. When the next
        // shooter takes their turn on the SAME station (pass-and-play
        // or iMessage handoff — both players shoot the same shotIndex
        // before advancing), `Coordinator.applyStationUpdate` skips
        // the rebuild because distance/target/wind all match, and the
        // hidden node would otherwise remain hidden — exactly the
        // "if the other player breaks the glass the next player's
        // turn there is no glass bottle in the scene to shoot" bug.
        // Rebuild fresh geometry so the next shot starts with a brand-
        // new bottle (or whatever target kind the station holds).
        if let face = targetFaceNode, face.isHidden {
            face.removeFromParentNode()
            let fresh = TargetGeometry.node(for: station.target)
            targetNode.addChildNode(fresh)
            targetFaceNode = fresh
            TargetMover.applyWalk(to: fresh, kind: station.target)
        }
    }

    /// Stamp a small bullet-hole decal at the world position where the
    /// bullet landed. Parented to `targetFaceNode` so it cleans up
    /// automatically when the target swaps between stations — the holes
    /// from the current shot accumulate visibly on the boss until the
    /// next station change.
    ///
    /// The fill uses the player's selected tracer color (instead of
    /// black, which was invisible on the dark aiming bull of an ISSF
    /// paper target). A thin dark ring sits underneath the fill so the
    /// hole still reads on light card stock, animal hide, or other
    /// bright target faces — the ring is wider than the fill by a tiny
    /// margin so it shows as a halo without overpowering the personal
    /// tracer color.
    ///
    /// **Animal-target placement.** Animal targets have a `TargetMover`
    /// walk + bob running on `targetFaceNode`, so the face's actual
    /// world transform at impact differs from `targetNode.position`.
    /// We use SceneKit's `convertPosition(_:from:)` (with `nil` =
    /// world space) to map the bullet's world impact into the face's
    /// CURRENT local coordinate system — accounting for whatever walk
    /// offset is in flight. Without this conversion, the older code
    /// subtracted `targetNode.position` directly, which compounded the
    /// walk offset (decal ended up at ~2× the walk distance from the
    /// real impact). The shot's animation is also paused during the
    /// bullet's flight (see `loose`) so the face holds its pose from
    /// trigger-break to impact, eliminating the 2-3 cm drift the walk
    /// would otherwise add during the round's quarter-second flight.
    private func spawnBulletHole(atWorldPosition worldPos: SCNVector3) {
        guard let face = targetFaceNode else { return }
        let fillSize: CGFloat = 0.050
        let ringSize: CGFloat = 0.064
        let local = face.convertPosition(worldPos, from: nil)
        // For animal targets the painted broadside scoring patch sits
        // at `bodyW/2 + 0.002` (≈16-21 cm from the body centre), but
        // the bullet's world-impact z comes from MarksmanScene.loose's
        // `bossFrontOffset` which is tuned for the thin Olympic paper
        // (≈5.5 cm). Left alone, the decal renders BEHIND the painted
        // patch and is invisible — exactly the "added behind the
        // target hanging on the side of the animal" symptom. Pull the
        // local Z to the front of the body (decided by target kind)
        // for animals; for everything else the tiny 3 mm bump above
        // the bullet's natural z is enough.
        let frontZ = TargetGeometry.bulletHoleFrontZ(for: station.target)
        let isAnimal = station.target.isAnimal
        let zForRing = isAnimal ? frontZ : (local.z + 0.003)

        // Dark ring underneath — provides contrast on light target faces.
        let ringNode = SCNNode()
        let ring = SCNPlane(width: ringSize, height: ringSize)
        ring.cornerRadius = ringSize / 2
        ring.materials = [MaterialMaker.constant(color: UIColor(white: 0.05, alpha: 0.85))]
        ringNode.geometry = ring
        ringNode.position = SCNVector3(local.x, local.y, zForRing)

        // Tracer-colored fill on top — personal mark + provides contrast
        // on dark target faces (the black aiming bull of the ISSF Olympic
        // boss, dark animal hide, etc.).
        let fillNode = SCNNode()
        let fill = SCNPlane(width: fillSize, height: fillSize)
        fill.cornerRadius = fillSize / 2
        fill.materials = [MaterialMaker.constant(color: currentTrailColor)]
        fillNode.geometry = fill
        // Tiny extra z-offset so the fill always paints over the ring.
        fillNode.position = SCNVector3(local.x, local.y, zForRing + 0.0005)

        face.addChildNode(ringNode)
        face.addChildNode(fillNode)
    }

    /// Direct camera FOV — caller passes the exact value tied to aimProgress so
    /// zoom moves in lock-step with the rifle aim. No internal blend.
    func setCameraFOV(_ newFOV: CGFloat) {
        guard let cam = cameraNode.camera else { return }
        SCNTransaction.begin()
        SCNTransaction.animationDuration = 0
        SCNTransaction.disableActions = true
        cam.fieldOfView = newFOV
        SCNTransaction.commit()
    }

    func setAimProgress(_ progress: CGFloat) {
        rig.setAimProgress(progress)
    }

    /// Set the rifle's stock/forend colour — used to render each player's preferred colour
    /// when it's their turn to shoot.
    /// Update the active shooter's tracer colour AND the colour the
    /// next bullet hole will be stamped in. Called by the SwiftUI
    /// coordinator whenever the host advances the match's
    /// `currentShooter` (per-shot in pass-and-play, on opponent-turn
    /// arrival in online / iMessage). Cheap — just two property
    /// assignments; the SceneKit material on `tracerMaterial` is
    /// already wired into the bullet node so the next render frame
    /// picks up the new colour.
    func setTrailColor(_ color: BulletTrailColor) {
        currentTrailColor = color.uiColor
        tracerMaterial?.diffuse.contents = color.uiColor
    }

    func setRifleColor(_ color: UIColor) {
        rig.setRifleColor(color)
    }

    /// If the current station's target is a glass bottle, burst a small
    /// SCNParticleSystem of shards at the target's world position and hide
    /// the bottle face. The next station's `updateForStation(targetChanged)`
    /// path will rebuild a fresh face, so no manual cleanup is needed here.
    /// No-op for any non-bottle target.
    func shatterTargetIfBottle() {
        guard station.target.isBottle else { return }
        guard let face = targetFaceNode else { return }

        // Build a tiny glass shard as the particle template — a flat plane
        // tinted by the bottle's general glass colour.
        let shardSize: CGFloat = 0.012
        let shard = SCNPlane(width: shardSize, height: shardSize * 1.6)
        let glassTint: UIColor
        switch station.target {
        case .bottleSmall:  glassTint = UIColor(red: 0.55, green: 0.28, blue: 0.14, alpha: 0.85)
        case .bottleMedium: glassTint = UIColor(red: 0.28, green: 0.55, blue: 0.36, alpha: 0.85)
        case .bottleLarge:  glassTint = UIColor(red: 0.40, green: 0.22, blue: 0.22, alpha: 0.85)
        default:            glassTint = UIColor.white
        }
        let shardMat = MaterialMaker.lambert(color: glassTint)
        shardMat.isDoubleSided = true
        shard.materials = [shardMat]

        let ps = SCNParticleSystem()
        ps.particleSize = shardSize
        ps.particleSizeVariation = shardSize * 0.6
        ps.birthRate = 0           // one-shot
        ps.loops = false
        ps.emissionDuration = 0.04
        ps.particleLifeSpan = 0.85
        ps.particleLifeSpanVariation = 0.20
        ps.particleVelocity = 2.6
        ps.particleVelocityVariation = 1.8
        ps.particleAngularVelocity = 240
        ps.particleAngularVelocityVariation = 200
        ps.acceleration = SCNVector3(0, -9.81, 0)
        ps.emitterShape = SCNSphere(radius: 0.05)
        ps.spreadingAngle = 180     // full hemisphere
        ps.particleColor = glassTint
        ps.particleColorVariation = SCNVector4(0.05, 0.06, 0.04, 0)
        ps.particleImage = shard
        ps.isAffectedByGravity = true
        ps.blendMode = .alpha

        let burstNode = SCNNode()
        burstNode.position = targetNode.position
        burstNode.addParticleSystem(ps)
        rootNode.addChildNode(burstNode)

        // Hide the bottle for the rest of the shot — Olympic/animal swap
        // logic handles rebuilding on the next station change.
        face.isHidden = true

        // Inject ~40 particles by tapping the system's one-shot burst.
        ps.birthRate = 1000
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) {
            ps.birthRate = 0
        }
        // Auto-remove the burst node after the shards have fallen.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            burstNode.removeFromParentNode()
        }
    }
}

/// Convenience for creating flat-shaded materials.
enum MaterialMaker {
    static func lambert(color: UIColor) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .lambert
        m.diffuse.contents = color
        return m
    }
    static func constant(color: UIColor) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = color
        return m
    }
}
