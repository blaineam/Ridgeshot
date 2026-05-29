import SwiftUI
import RidgeshotCore

/// Compound-bow sight overlay drawn over the (FOV-zoomed) scene.
///
/// Matches a real fibre-optic compound bow sight:
/// - Bright yellow-green outer peep ring
/// - Inside: vertical centre rod with multiple horizontal pin arms extending right
/// - Each arm ends in a glowing colour dot (the pin)
/// - The selected pin's dot is brightest + larger
/// - Bubble level glass at the bottom of the housing
/// - The whole assembly moves as one rigid object with sway + aim
struct SightView: View {

    @ObservedObject var engine: ShotEngine

    /// Drawn progress 0…1 — drives aperture size + pin scale.
    private var progress: Double {
        switch engine.stage {
        case .idle, .released: return 0
        case .drawing(let p): return Double(p)
        case .fullDraw, .overdraw: return 1
        }
    }

    var body: some View {
        GeometryReader { geo in
            let dim = min(geo.size.width, geo.size.height)
            let aperture = progress > 0.001
                ? dim * (0.55 + 0.20 * CGFloat(progress))
                : 0
            // Whole sight assembly shifts with aim — pins + housing + level move as one.
            let aimShift = pinOffset(for: geo.size)
            // peepCenter lands on the SCNView's rendered bullseye. Both this
            // GeometryReader and the SCNView ignore safe area, so both have
            // full-window frames and their geometric centres line up. The
            // ArcheryScene's camera look(at:) puts the bullseye at the camera's
            // forward direction, which projects to the SCNView's geometric
            // centre — i.e., (geo.width/2, geo.height/2) here.
            let basePeepCenter = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
            let peepCenter = CGPoint(
                x: basePeepCenter.x + aimShift.width,
                y: basePeepCenter.y + aimShift.height
            )

            ZStack {
                // 1. Vignette around the peep ring. Drawn in the same coord space as
                //    the housing (both inside this safe-area-ignoring GeometryReader),
                //    so the cut-out and the housing ring are pixel-aligned.
                Canvas { ctx, size in
                    guard progress > 0.01 else { return }
                    let inner = aperture / 2
                    var mask = Path()
                    mask.addRect(CGRect(origin: .zero, size: size))
                    mask.addEllipse(in: CGRect(
                        x: peepCenter.x - inner, y: peepCenter.y - inner,
                        width: inner * 2, height: inner * 2
                    ))
                    ctx.fill(mask, with: .color(.black.opacity(0.55)), style: FillStyle(eoFill: true))
                }
                .allowsHitTesting(false)

                // 2. The housing: bright yellow-green outer ring, dark inner trim, then
                //    the vertical pin rod + horizontal arms + dots + bubble level.
                CompoundHousing(
                    diameter: aperture,
                    progress: CGFloat(progress),
                    chosenYards: engine.chosenHoldoverYards,    // nil → no halo
                    pinSpacing: pinSpacingPts(for: geo.size)
                )
                .position(peepCenter)
                .allowsHitTesting(false)
            }
        }
        // Match ArcherySceneView so peepCenter == the SCNView's rendered bullseye.
        .ignoresSafeArea()
    }

    /// Screen-points between adjacent 10yd pins, calibrated so that aiming the
    /// midpoint between two pins lands the arrow at the midpoint distance.
    ///
    /// Each pin's bow angle = drop(d_pin)/d_pin = (g/2v²)·d_pin, so the angle
    /// step per 10yd is (g/2v²)·(10yd in meters) — a constant. Projected at
    /// the full-draw FOV this becomes a constant screen-pt spacing.
    private func pinSpacingPts(for size: CGSize) -> CGFloat {
        let g = BulletPhysics.gravity
        let v = BulletPhysics.muzzleVelocity
        let metersPerStep = 10.0 * 0.9144              // 10 yd → m
        let anglePerStep = g / (2 * v * v) * metersPerStep
        let halfFOV = AimCalibration.fullDrawFOVDegrees * .pi / 180 / 2
        let focalLength = Double(size.width) / (2 * tan(halfFOV))
        return CGFloat(anglePerStep * focalLength)
    }

    /// Whole-assembly translation in screen points.
    ///
    /// The pin shows the COMBINED aim + sway, so the pin physically wanders
    /// during hold (sway) and follows the player's finger (aim). Because
    /// BulletPhysics now lands the arrow at exactly `aim + sway` on the
    /// target plane (the chosen-pin compensation term was dropped), this
    /// means **pin position on screen == where the arrow will land**. Align
    /// the pin with the bullseye, release, arrow hits the bullseye —
    /// straightforward and matches the player's intuition.
    ///
    /// Earlier this excluded sway and relied on the camera tilting with
    /// sway to make the bullseye dance, but the camera isn't actually
    /// tilting (the look(at:) bullseye-pointing must stay intact, see
    /// ArcheryScene comments). So with no camera tilt AND no sway in the
    /// pin, the player couldn't see ANY effect of the unsteadiness — the
    /// arrow would just mysteriously land off-target with no feedback.
    private func pinOffset(for size: CGSize) -> CGSize {
        let dist = max(1, engine.station.distanceMeters)
        let mPerPoint = dist / Double(size.width) * AimCalibration.metersPerPointConstant

        // Pin shows ONLY aim + sway. Wind drift is NOT shown — the player
        // has to aim INTO THE WIND manually (real archery: if wind blows
        // right, aim left of bullseye so arrow drifts back to centre).
        // Likewise the pin choice determines drop compensation, so the
        // player has to pick the right pin for the distance.
        let totalX = engine.aimAdjust.x + engine.sightOffset.x
        let totalY = engine.aimAdjust.y + engine.sightOffset.y
        return CGSize(width: totalX / mPerPoint, height: -totalY / mPerPoint)
    }
}

/// Single source of truth for the screen-points ↔ target-plane-meters conversion.
///
/// The aim system is decoupled from the camera (the camera tilts only with sway
/// in ArcherySceneView, never with aim adjust), so `α = 0` here. To make the
/// on-screen pin sit on the same pixel as where the arrow will actually land:
///
///     constant = 2·tan(FOV/2)
///
/// With a 20° full-draw FOV that's `2·tan(10°) ≈ 0.3527`.
///
/// Any change to the full-draw FOV in ArcherySceneView must be reflected here,
/// otherwise pin and arrow will desync visually.
enum AimCalibration {
    // Tighter full-draw FOV (10°) — full 6× magnification at 290 fps puts
    // 20yd and 30yd pins ~15pt apart on iPhone Pro Max (was 12pt at 12°,
    // 7pt at 20°). Must match ArcherySceneView's `targetFOV` for .fullDraw,
    // otherwise the pin-on-bullseye math goes off.
    static let fullDrawFOVDegrees: Double = 10
    static var metersPerPointConstant: Double {
        let halfFOV = fullDrawFOVDegrees * .pi / 180 / 2
        return 2 * tan(halfFOV)
    }
}

// MARK: - Compound housing

private struct CompoundHousing: View {
    let diameter: CGFloat
    let progress: CGFloat
    /// `nil` when the player hasn't picked a pin yet — no pin gets the
    /// glowing halo, so the sight reads as "you have to choose."
    let chosenYards: Int?
    /// Physically-calibrated screen-pts between adjacent 10yd pins. Computed
    /// in SightView from the screen width + full-draw FOV — see
    /// SightView.pinSpacingPts(for:).
    let pinSpacing: CGFloat

    private var outerRingColor: Color {
        Color(red: 0.78, green: 0.95, blue: 0.20)  // fluorescent yellow-green
    }

    var body: some View {
        let radius = diameter / 2
        let pinYards = BulletPhysics.holdoverDistancesYards   // [20, 30, 40, 50, 60]
        // When chosen pin is set, that pin sits on the centerline; others
        // stack around it. When nil (no pin chosen), default to the middle
        // pin's index so the stack is balanced — no glow shows on any pin.
        let chosenIndex: Int = {
            if let chosenYards, let i = pinYards.firstIndex(of: chosenYards) {
                return i
            }
            return pinYards.count / 2   // centre the unselected stack
        }()

        // Left edge of the vertical mount bar — also where each pin arm starts.
        let rodX = -radius * 0.78

        ZStack {
            // INNER CONTENTS — wrapped in a sub-ZStack so the whole interior
            // (inner trim, mount bar, pin arms with their dots, bubble level)
            // can be clipped to the inside of the green ring. Without this the
            // mount bar's top/bottom poke beyond the circle, and at extreme
            // pin offsets the arms extend past the ring edge. Insetting by
            // ~5% of the radius lines the clip up with the inner edge of the
            // green ring's stroke (which itself is ~10% of the radius thick).
            ZStack {
                // Inner dark housing trim
                Circle()
                    .stroke(Color.black.opacity(0.85), lineWidth: max(2, radius * 0.03))
                    .frame(width: diameter * 0.93, height: diameter * 0.93)
                    .scaleEffect(progress)
                    .opacity(progress)

                // Vertical mount bar — anchored to the LEFT INNER edge of the
                // housing, like a real compound bow sight. The clip below
                // trims its tips so it never sticks out past the green ring.
                Rectangle()
                    .fill(Color.black.opacity(0.95))
                    .frame(width: max(2.5, radius * 0.04), height: radius * 1.40)
                    .offset(x: rodX)
                    .scaleEffect(progress)
                    .opacity(progress)

                // Horizontal pin arms — extend RIGHT across the interior, each
                // ending in a colour-coded dot. Clipped to the ring so far-side
                // dots can't appear floating outside the housing.
                ForEach(Array(pinYards.enumerated()), id: \.element) { idx, yards in
                    CompoundPinArm(
                        yards: yards,
                        // No pin lights up unless the player has explicitly
                        // tapped it. Without a tap, every pin renders flat.
                        isChosen: chosenYards != nil && yards == chosenYards,
                        armLength: radius * 1.45,
                        rodOffsetX: rodX,
                        yOffset: CGFloat(idx - chosenIndex) * pinSpacing,
                        color: pinColor(for: idx),
                        scale: progress
                    )
                }

                // Bubble level glass at the bottom of the housing
                BubbleLevel(width: radius * 0.55, height: radius * 0.16)
                    .offset(y: radius * 0.78)
                    .scaleEffect(progress)
                    .opacity(progress)
            }
            .frame(width: diameter, height: diameter)
            .clipShape(Circle().inset(by: max(3, radius * 0.05)))

            // OUTER FLUORESCENT RING — drawn LAST so it overlays the clipped
            // interior cleanly, and NOT clipped so its glow shadow blooms
            // outward (the clip would otherwise eat the glow).
            Circle()
                .stroke(outerRingColor.opacity(0.95), lineWidth: max(6, radius * 0.10))
                .frame(width: diameter, height: diameter)
                .shadow(color: outerRingColor.opacity(0.5), radius: 8)
                .scaleEffect(progress)
                .opacity(progress)
        }
    }

    private func pinColor(for index: Int) -> Color {
        switch index {
        case 0: return Color(red: 0.35, green: 1.0, blue: 0.35)   // green   — 20 yd
        case 1: return Color(red: 1.0, green: 0.95, blue: 0.20)   // yellow  — 30 yd
        case 2: return Color(red: 1.0, green: 0.55, blue: 0.10)   // orange  — 40 yd
        case 3: return Color(red: 1.0, green: 0.30, blue: 0.20)   // red     — 50 yd
        case 4: return Color(red: 0.30, green: 0.55, blue: 1.0)   // blue    — 60 yd
        default: return .white
        }
    }
}

// MARK: - Pin arm (horizontal black rod with a colour dot at the end)

private struct CompoundPinArm: View {
    let yards: Int
    let isChosen: Bool
    let armLength: CGFloat
    let rodOffsetX: CGFloat
    let yOffset: CGFloat
    let color: Color
    let scale: CGFloat

    var body: some View {
        // Smaller dots than before so they don't overlap at the now-calibrated
        // ~7pt pin spacing. Chosen is still visually distinct via the halo.
        let dotSize: CGFloat = isChosen ? 6 : 4
        ZStack(alignment: .leading) {
            // The arm itself — thin black rod extending right from the centre rod.
            Rectangle()
                .fill(Color.black.opacity(0.92))
                .frame(width: armLength, height: 1.6)

            // Dot at the tip. The halo (when chosen) is a .background so it
            // doesn't push the dot's frame wider, which would otherwise shift
            // the dot's centre to the right and make the 20yd (chosen) pin
            // appear offset from the unchosen ones.
            Circle()
                .fill(color)
                .frame(width: dotSize, height: dotSize)
                .overlay(Circle().stroke(Color.black.opacity(0.7), lineWidth: 0.5))
                .background(
                    Group {
                        if isChosen {
                            Circle()
                                .fill(color)
                                .frame(width: dotSize * 2.2, height: dotSize * 2.2)
                                .blur(radius: 3)
                                .opacity(0.9)
                        }
                    }
                )
                .offset(x: armLength - dotSize / 2)
        }
        .offset(x: rodOffsetX, y: yOffset)
        .scaleEffect(scale)
        .opacity(scale)
    }
}

// MARK: - Bubble level

private struct BubbleLevel: View {
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        ZStack {
            Capsule()
                .fill(Color(red: 0.65, green: 0.85, blue: 0.65).opacity(0.55))
                .frame(width: width, height: height)
                .overlay(
                    Capsule().stroke(Color.black.opacity(0.7), lineWidth: 1)
                )
            // The little bubble sitting in the centre of the level
            Circle()
                .fill(Color.white.opacity(0.85))
                .frame(width: height * 0.55, height: height * 0.55)
                .overlay(Circle().stroke(Color.black.opacity(0.4), lineWidth: 0.5))
        }
    }
}
