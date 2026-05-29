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

    /// Screen-points per MIL — physically accurate, derived from the
    /// current scope FOV at the station's distance.
    ///
    /// The Christmas-tree hash positions in `ChristmasTree.rows` are
    /// the REAL MIL drop for each yardage relative to the 200 yd
    /// scope zero. Multiplying by this FOV-correct pxPerMil places
    /// every hash exactly where the bullet actually lands at that
    /// distance — so the player drags the matching hash onto target
    /// and the round goes there. (At low magnification the hashes are
    /// squished near the brass dot; at high magnification they fan out
    /// across the lower half of the scope picture, which is exactly
    /// how a real Christmas-tree BDC reticle behaves.)
    private func milSpacingPts(for size: CGSize) -> CGFloat {
        let fovDeg = AimCalibration.holdingFOVDegrees(forDistanceMeters: engine.station.distanceMeters)
        let halfFOV = fovDeg * .pi / 180 / 2
        let focalLength = Double(size.width) / (2 * tan(halfFOV))
        return CGFloat(focalLength * 0.001)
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

    /// Each holdover row: yardage label + REAL drop in MIL relative to
    /// the 200 yd scope zero. Derived from BulletPhysics:
    ///   mil_below_zero = coeff · (d_hash − d_zero)
    /// with coeff = g/(2v²) = 9.81/(2·800²) ≈ 7.66×10⁻⁶ rad/m and
    /// d_zero = 200 yd ≈ 182.88 m. Multiplied by 1000 to get MIL.
    ///
    /// Because milSpacingPts is FOV-correct, each hash visually lands
    /// at exactly the bullet's drop position for its yardage — drag the
    /// 600 yd hash onto a 600 yd target and the bullet hits.
    private static let rows: [(yards: Int, mil: Double)] = [
        (100, -0.70),  // bullet rises slightly above LoS at close range
        (200,  0.00),  // brass dot — scope zero
        (300,  0.70),
        (400,  1.40),
        (500,  2.10),
        (600,  2.80),
        (700,  3.50),
        (800,  4.20)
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
