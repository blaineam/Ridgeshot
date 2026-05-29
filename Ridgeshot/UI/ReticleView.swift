import SwiftUI
import RidgeshotCore

/// Second-focal-plane illuminated reticle with a Christmas-tree subtension.
///
/// Matches a real long-range rifle scope reticle:
/// - Constant-size etched crosshair (doesn't scale with optical zoom)
/// - Illuminated center dot — user-selectable red / green / amber
/// - Christmas-tree holdover marks below center at yardage-correlated MIL
///   positions, widening into windage subtensions toward the bottom
/// - One small holdover above center for the close-range zero-overshoot
/// - Tap a holdover row to select it; the selected row glows brighter
///
/// The whole reticle translates with aim + sway so the player sees exactly
/// where the bullet will land. `chosenHoldoverYards` is recorded in the
/// Shot for the results screen — it does not affect trajectory (the
/// continuous-angle model in BulletPhysics uses only aim.y).
struct ReticleView: View {

    @ObservedObject var engine: ShotEngine

    @AppStorage("reticleIllumination", store: SharedDefaults.store) private var illumination: String = "red"
    @AppStorage("reticleBrightness", store: SharedDefaults.store) private var brightness: Double = 0.85

    /// Reticle visible only at full draw (the scope-picture phase). During
    /// the prep ramp the player sees the rifle silhouette; the reticle fades
    /// in as the camera zooms.
    private var progress: Double {
        switch engine.stage {
        case .idle, .fired: return 0
        case .raising(let p): return Double(p)
        case .holding, .overheld: return 1
        }
    }

    var body: some View {
        GeometryReader { geo in
            let aimShift = reticleOffset(for: geo.size)
            let baseCenter = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
            let reticleCenter = CGPoint(
                x: baseCenter.x + aimShift.width,
                y: baseCenter.y + aimShift.height
            )
            let reticleScale = reticleScale(for: geo.size)

            ZStack {
                // Vignette mimicking the scope's tunnel — soft darkening
                // toward the screen edges when fully shouldered.
                Canvas { ctx, size in
                    guard progress > 0.01 else { return }
                    let inner = min(size.width, size.height) * 0.50
                    var mask = Path()
                    mask.addRect(CGRect(origin: .zero, size: size))
                    mask.addEllipse(in: CGRect(
                        x: reticleCenter.x - inner, y: reticleCenter.y - inner,
                        width: inner * 2, height: inner * 2
                    ))
                    ctx.fill(mask, with: .color(.black.opacity(0.55)), style: FillStyle(eoFill: true))
                }
                .allowsHitTesting(false)

                // The Christmas-tree reticle itself — fixed visual size
                // (second focal plane). Hash positions are baked in pts.
                ChristmasTree(
                    scale: reticleScale,
                    progress: CGFloat(progress),
                    illuminationColor: illuminationSwiftUIColor,
                    brightness: CGFloat(brightness),
                    chosenYards: engine.chosenHoldoverYards,
                    onSelect: { yards in engine.chosenHoldoverYards = yards }
                )
                .position(reticleCenter)
            }
        }
        .ignoresSafeArea()
    }

    private var illuminationSwiftUIColor: Color {
        switch illumination {
        case "green": return Color(red: 0.45, green: 1.0, blue: 0.30)
        case "amber": return Color(red: 1.0, green: 0.75, blue: 0.20)
        default:      return Color(red: 1.0, green: 0.20, blue: 0.18)   // red
        }
    }

    /// Scale factor for the second-focal-plane reticle. The hash
    /// positions in `ChristmasTree.rows` are CALIBRATED in points for
    /// a 430 pt screen at each yardage's own auto-zoom — i.e. each
    /// hash sits exactly where the bullet's drop ends up when the
    /// auto-zoom dials that yardage. Multiplying by this scale just
    /// keeps the reticle visually proportional on bigger screens
    /// (iPad reads ≈2× the iPhone size). The reticle itself does NOT
    /// shrink or grow with the camera FOV — that's the whole point of
    /// a second-focal-plane optic.
    private func reticleScale(for size: CGSize) -> CGFloat {
        size.width / 430.0
    }

    /// Whole-reticle translation in screen points — same approach as the
    /// old pin sight: combined aim adjust + sway, no chosen-holdover
    /// compensation (BulletPhysics handles all drop/wind from aim alone).
    private func reticleOffset(for size: CGSize) -> CGSize {
        let dist = max(1, engine.station.distanceMeters)
        let mPerPoint = AimCalibration.metersPerPoint(forDistanceMeters: dist, screenWidth: Double(size.width), target: engine.station.target)
        let totalX = engine.aimAdjust.x + engine.sightOffset.x
        let totalY = engine.aimAdjust.y + engine.sightOffset.y
        return CGSize(width: totalX / mPerPoint, height: -totalY / mPerPoint)
    }
}

/// Single source of truth for the screen-points ↔ target-plane-meters
/// conversion. FOV is distance-dependent so closer targets get a wider
/// scope picture (6×) and ELR shots crunch tighter (20×) — the target
/// always reads as a target. The camera doesn't tilt with aim adjust
/// (see MarksmanScene), so the per-distance mPerPoint collapses to
/// `dist / screenWidth · 2·tan(FOV/2)`.
enum AimCalibration {
    /// Distance-dependent scope magnification. 8× at 100 yd grows
    /// linearly to 50× at 800 yd. 60° FOV / zoom = scope FOV, so
    /// 8× → 7.5°, 50× → 1.2°.
    ///
    /// Previous 6–40× still left an Olympic boss as ~27 pt at 800 yd
    /// and worse in the 300–600 yd band where the linear curve dipped.
    /// 8–50× lifts the floor (a 1.22 m boss now reads ~44 pt at 100 yd
    /// and ~34 pt at 800 yd) and matches ELR muscle memory — real
    /// shooters dial 40–50× on long-range scopes for the bombers.
    ///
    /// Bottle mode bumps the magnification by an extra factor (default
    /// 2.4×) on top of the base curve. The bottles are TINY in real
    /// terms (a beer bottle is 7 cm, a wine bottle 14 cm — 8–17× smaller
    /// than the 1.22 m Olympic boss) so at the base zoom the small
    /// bottles read as 2–3 pt and the player can't even see them. The
    /// bottle multiplier lifts a 7 cm bottle at 100 yd from ~2.5 pt to
    /// ~6 pt and a 14 cm at 100 yd to ~12 pt, which is the smallest
    /// readable target the mode can support without redesigning the
    /// distance distribution. Resolution above this falls back to the
    /// base curve via `target == nil` (used by call sites that don't
    /// know the target yet — e.g. the iPad iframe peek).
    static func holdingFOVDegrees(forDistanceMeters d: Double, target: TargetKind? = nil) -> Double {
        let yards = d / 0.9144
        let t = max(0, min(1, (yards - 100) / 700))
        let baseZoom = 8.0 + t * 42.0   // 8× → 50×
        let modeMultiplier = bottleZoomMultiplier(for: target)
        let zoom = baseZoom * modeMultiplier
        return 60.0 / zoom
    }

    /// Meters of target-plane motion per screen point of aim drag, at
    /// the given station distance. Caller-visible math: how far the
    /// bullet impact moves when the player drags by 1 pt on screen.
    /// Passes `target` through so the drag scale stays consistent with
    /// the scope FOV — at higher bottle-mode zoom, one pt on screen
    /// corresponds to LESS movement on the target plane, so the player
    /// can make finer corrections (which is the whole point of zoom).
    static func metersPerPoint(forDistanceMeters d: Double, screenWidth: Double, target: TargetKind? = nil) -> Double {
        let halfFOV = holdingFOVDegrees(forDistanceMeters: d, target: target) * .pi / 180 / 2
        let constant = 2 * tan(halfFOV)
        return d / screenWidth * constant
    }

    /// Bottle mode gets an additional 2.4× crunch on top of the base
    /// zoom curve so the 7-14 cm bottles are actually visible. All
    /// other target kinds pass through at 1.0×.
    private static func bottleZoomMultiplier(for target: TargetKind?) -> Double {
        guard let target else { return 1.0 }
        switch target {
        case .bottleSmall, .bottleMedium, .bottleLarge:
            return 2.4
        default:
            return 1.0
        }
    }
}

// MARK: - Christmas-tree reticle

private struct ChristmasTree: View {
    let scale: CGFloat
    let progress: CGFloat
    let illuminationColor: Color
    let brightness: CGFloat
    let chosenYards: Int?
    let onSelect: (Int) -> Void

    /// Each holdover row: yardage label + REAL drop in screen points,
    /// calibrated at a 430 pt screen for the auto-zoom magnification
    /// that the station generator picks at that yardage. The math:
    ///   hash_pts = (coeff · d_hash · (d_hash − d_zero)) / mPerPoint
    /// with mPerPoint = d_hash/W · 2·tan(FOV(d_hash)/2). At each
    /// yardage's matching shot, FOV is the auto-zoom value and the
    /// drag-to-meters math agrees with the hash position — drag the
    /// 600 yd hash onto a 600 yd target and the bullet hits. Off-zoom
    /// (player chose a non-matching hash) the alignment drifts slightly,
    /// which mirrors real-world second-focal-plane BDC behaviour.
    private static let rows: [(yards: Int, pts: Double)] = [
        (100, -2.3),   // rises slightly above LoS at close range
        (200,  0.0),   // brass dot — scope zero
        (300,  5.7),
        (400, 15.0),
        (500, 27.6),
        (600, 43.7),
        (700, 63.4),
        (800, 86.3)
    ]

    var body: some View {
        let etchColor = Color.black.opacity(0.92)
        let crosshairLen: CGFloat = 28
        let crosshairThickness: CGFloat = 1.4
        // Vertical reach is now a fixed pt span (max hash + a little
        // headroom for the tail of the crosshair), scaled to keep the
        // proportion sane on iPad. Independent of FOV → SFP behavior.
        let verticalReach: CGFloat = 100 * scale

        ZStack {
            // ── ETCHED CROSSHAIR ──
            // Vertical and horizontal hairs running across the FOV, with a
            // small gap at center so the bullseye stays uncovered.
            Group {
                // Vertical hair (gap at center)
                Rectangle()
                    .fill(etchColor)
                    .frame(width: crosshairThickness, height: verticalReach * 0.42)
                    .offset(y: -verticalReach * 0.21 - 7)
                Rectangle()
                    .fill(etchColor)
                    .frame(width: crosshairThickness, height: verticalReach + 14)
                    .offset(y: verticalReach * 0.5 + 7)
                // Horizontal hair (gap at center)
                Rectangle()
                    .fill(etchColor)
                    .frame(width: crosshairLen * 4, height: crosshairThickness)
                    .offset(x: -crosshairLen * 2 - 8)
                Rectangle()
                    .fill(etchColor)
                    .frame(width: crosshairLen * 4, height: crosshairThickness)
                    .offset(x: crosshairLen * 2 + 8)
            }

            // ── ILLUMINATED CENTER DOT ──
            // Tiny etched dot at the precise crosshair intersection, with
            // a glow whose brightness is the user setting.
            Circle()
                .fill(illuminationColor)
                .frame(width: 4, height: 4)
                .shadow(color: illuminationColor.opacity(0.9 * Double(brightness)), radius: 5)
                .shadow(color: illuminationColor.opacity(0.6 * Double(brightness)), radius: 12)
                .opacity(0.55 + 0.45 * Double(brightness))

            // ── HOLDOVER ROWS (the "tree") ──
            ForEach(Array(Self.rows.enumerated()), id: \.offset) { _, row in
                HoldoverRow(
                    yards: row.yards,
                    scale: scale,
                    yOffset: CGFloat(row.pts) * scale,
                    isChosen: chosenYards == row.yards,
                    illuminationColor: illuminationColor,
                    brightness: brightness,
                    onSelect: { onSelect(row.yards) }
                )
            }
        }
        .scaleEffect(progress)
        .opacity(progress)
    }
}

// MARK: - Holdover row

private struct HoldoverRow: View {
    let yards: Int
    let scale: CGFloat
    let yOffset: CGFloat
    let isChosen: Bool
    let illuminationColor: Color
    let brightness: CGFloat
    let onSelect: () -> Void

    /// Long-range rows get widening windage subtensions — that's the
    /// "tree" shape. 100 / 200 yd rows show only the main hash + label.
    private var isLongRange: Bool { yards >= 300 }

    var body: some View {
        let etchColor = Color.black.opacity(0.92)
        let windageTicks: Int = {
            switch yards {
            case 100, 200: return 0
            case 300:      return 2
            case 400:      return 3
            case 500:      return 3
            case 600:      return 4
            case 700:      return 4
            default:       return 5
            }
        }()
        let mainHashLen: CGFloat = yards == 200 ? 0 : 18
        // Fixed windage tick spacing — SFP reticles use baked-in pt
        // spacing, not FOV-derived MIL. 12 pt at 430 pt reference width
        // reads about right next to the BDC hashes.
        let windageStep: CGFloat = 12 * scale
        let labelOffset: CGFloat = 30

        ZStack {
            // Main horizontal hash mark — the "I pick this distance" line.
            if mainHashLen > 0 {
                Rectangle()
                    .fill(isChosen ? illuminationColor.opacity(0.9) : etchColor)
                    .frame(width: mainHashLen, height: 1.4)
                    .shadow(
                        color: isChosen ? illuminationColor.opacity(0.8 * Double(brightness)) : .clear,
                        radius: isChosen ? 4 : 0
                    )
            }

            // Windage ticks fanning out left + right for long-range rows.
            if isLongRange {
                ForEach(1...max(1, windageTicks), id: \.self) { i in
                    let dx = CGFloat(i) * windageStep
                    Rectangle()
                        .fill(etchColor)
                        .frame(width: 1.2, height: 6)
                        .offset(x: dx)
                    Rectangle()
                        .fill(etchColor)
                        .frame(width: 1.2, height: 6)
                        .offset(x: -dx)
                }
            }

            // Yardage label next to the hash (right side).
            Text("\(yards)")
                .font(.system(size: 9, weight: .heavy, design: .monospaced))
                .foregroundStyle(isChosen ? illuminationColor : etchColor)
                .shadow(
                    color: isChosen ? illuminationColor.opacity(0.7 * Double(brightness)) : .clear,
                    radius: isChosen ? 3 : 0
                )
                .offset(x: labelOffset)

            // Tap area — wider than the visible hash so it's easy to hit.
            Rectangle()
                .fill(Color.clear)
                .frame(width: 110, height: 18)
                .contentShape(Rectangle())
                .onTapGesture { onSelect() }
        }
        .offset(y: yOffset)
    }
}
