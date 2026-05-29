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
            let pxPerMil = milSpacingPts(for: geo.size)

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

                // The Christmas-tree reticle itself.
                ChristmasTree(
                    pxPerMil: pxPerMil,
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

    /// Visual screen-points per MIL on the Christmas-tree reticle.
    ///
    /// NOT the angularly-correct value (which at 10° FOV on a 430pt
    /// screen is ~2.5 pt — physically true, but the holdover hashes
    /// stack on top of each other and can't be tapped). Instead the
    /// reticle hashes are spaced for usability and BulletPhysics treats
    /// the SELECTED hash as the auto bullet-drop compensator for that
    /// yardage — i.e., it works like a real BDC reticle. The player
    /// picks the matching hash for the station distance and aims the
    /// brass dot at the target; drop is taken care of for them.
    ///
    /// 32 pt per MIL leaves the 100yd-row gap at ~22 pt (0.7 MIL) and
    /// each 100yd step ~22 pt further — comfortable thumb-tap spacing.
    private func milSpacingPts(for size: CGSize) -> CGFloat {
        // Scale very slightly with screen width so the iPad reticle isn't
        // tiny: 32 pt at 400 pt screens, ~40 pt at 600 pt screens.
        let base: CGFloat = 32
        let extra = max(0, size.width - 400) * 0.04
        return base + extra
    }

    /// Whole-reticle translation in screen points — same approach as the
    /// old pin sight: combined aim adjust + sway, no chosen-holdover
    /// compensation (BulletPhysics handles all drop/wind from aim alone).
    private func reticleOffset(for size: CGSize) -> CGSize {
        let dist = max(1, engine.station.distanceMeters)
        let mPerPoint = AimCalibration.metersPerPoint(forDistanceMeters: dist, screenWidth: Double(size.width))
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
    static func holdingFOVDegrees(forDistanceMeters d: Double) -> Double {
        let yards = d / 0.9144
        let t = max(0, min(1, (yards - 100) / 700))
        let zoom = 8.0 + t * 42.0   // 8× → 50×
        return 60.0 / zoom
    }

    /// Meters of target-plane motion per screen point of aim drag, at
    /// the given station distance. Caller-visible math: how far the
    /// bullet impact moves when the player drags by 1 pt on screen.
    static func metersPerPoint(forDistanceMeters d: Double, screenWidth: Double) -> Double {
        let halfFOV = holdingFOVDegrees(forDistanceMeters: d) * .pi / 180 / 2
        let constant = 2 * tan(halfFOV)
        return d / screenWidth * constant
    }
}

// MARK: - Christmas-tree reticle

private struct ChristmasTree: View {
    let pxPerMil: CGFloat
    let progress: CGFloat
    let illuminationColor: Color
    let brightness: CGFloat
    let chosenYards: Int?
    let onSelect: (Int) -> Void

    /// Each holdover row: yardage label + visual MIL row index (positive
    /// = below center). Spacing is intentionally even — the row index is
    /// a *visual* position, not a physical drop value. BulletPhysics
    /// applies real BDC pre-pitch based on the selected hash's yardage,
    /// so picking the matching hash centres the shot regardless of the
    /// visual spacing here.
    private static let rows: [(yards: Int, mil: Double)] = [
        (100, -1.0),
        (200,  0.0),   // zero / brass dot
        (300,  1.0),
        (400,  2.0),
        (500,  3.0),
        (600,  4.0),
        (700,  5.0),
        (800,  6.0)
    ]

    var body: some View {
        let etchColor = Color.black.opacity(0.92)
        let crosshairLen: CGFloat = 28
        let crosshairThickness: CGFloat = 1.4
        let totalMilRange: CGFloat = 5.0
        let verticalReach = pxPerMil * totalMilRange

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
                    pxPerMil: pxPerMil,
                    yOffset: pxPerMil * CGFloat(row.mil),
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
    let pxPerMil: CGFloat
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
        let windageStep: CGFloat = pxPerMil   // 1 MIL between windage ticks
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
