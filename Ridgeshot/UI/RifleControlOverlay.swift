import SwiftUI
import simd
import RidgeshotCore

/// Sits over the whole screen, captures the tap-and-hold gesture, and lets the player
/// drag to fine-tune their aim while at full draw.
struct RifleControlOverlay: View {

    @ObservedObject var engine: ShotEngine
    @Binding var sightZoomed: Bool
    let onFire: () -> Void

    @State private var dragAnchor: CGSize = .zero
    /// Translation snapshot taken the first frame at .holding. All aim-drag
    /// math is relative to THIS, not the initial touch-down — so the natural
    /// downward drift of a finger pulling the rifle back doesn't register as
    /// aim before the peep ring is even open.
    @State private var fullDrawAnchor: CGSize?

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.clear
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                handleDragChange(value: value, size: geo.size)
                            }
                            .onEnded { _ in
                                handleFire()
                            }
                    )

                VStack {
                    Spacer()
                    AimIndicator(stage: engine.stage, hold: engine.holdSeconds)
                        .padding(.bottom, sightZoomed ? 78 : 36)
                }
            }
        }
        // Match ReticleView/MarksmanSceneView so geo.size.width is the FULL screen
        // width — needed for drag-pt → meter conversion to land at the same pin
        // screen position ReticleView computes from its own GeometryReader.
        .ignoresSafeArea()
    }

    private func handleDragChange(value: DragGesture.Value, size: CGSize) {
        switch engine.stage {
        case .idle:
            engine.beginAim()
            dragAnchor = value.translation
            fullDrawAnchor = nil
            engine.aimAdjustTarget = .zero
        case .raising:
            // INTENTIONALLY IGNORE drag during the draw phase. Pulling the
            // rifle takes ~300ms of holding the screen, during which the
            // player's finger drifts a few dozen points — almost always
            // downward. Without this, that drift gets captured as deliberate
            // aim and the bullet flies wildly low before the reticle even
            // finishes opening.
            break
        case .holding, .overheld:
            // First frame at full draw: re-anchor the drag baseline here.
            if fullDrawAnchor == nil {
                fullDrawAnchor = value.translation
                engine.aimAdjustTarget = .zero
                return
            }
            guard let anchor = fullDrawAnchor else { return }
            let dx = value.translation.width - anchor.width
            let dy = value.translation.height - anchor.height
            let mPerPoint = AimCalibration.metersPerPoint(forDistanceMeters: engine.station.distanceMeters, screenWidth: Double(size.width), target: engine.station.target)
            engine.aimAdjustTarget = SIMD2<Double>(
                x: Double(dx) * mPerPoint,
                y: Double(-dy) * mPerPoint
            )
        case .fired:
            break
        }
    }

    private func handleFire() {
        sightZoomed = false
        // Clear the per-shot anchor so the next shot starts fresh.
        fullDrawAnchor = nil
        onFire()
    }
}

private struct AimIndicator: View {
    let stage: ShotStage
    let hold: Double

    var body: some View {
        ZStack {
            Capsule()
                // Opaque tinted fill instead of .ultraThinMaterial — see
                // HUDView for the perf rationale (offscreen blur was a
                // contributor to route-transition lag).
                .fill(Color.black.opacity(0.50))
                .frame(width: 220, height: 18)
            GeometryReader { geo in
                Capsule()
                    .fill(LinearGradient(
                        colors: [.yellow, .orange, .red],
                        startPoint: .leading, endPoint: .trailing
                    ))
                    .frame(width: progress * geo.size.width)
            }
            .frame(width: 220, height: 18)
            .clipShape(Capsule())

            Text(label)
                .font(.caption2.bold())
                .foregroundColor(.white)
                .shadow(color: .black, radius: 1)
                .accessibilityIdentifier("game.aimIndicator")
        }
        .frame(width: 220, height: 18)
    }

    private var progress: CGFloat {
        switch stage {
        case .idle: return 0
        case .raising(let p): return CGFloat(p)
        case .holding, .overheld, .fired: return 1
        }
    }

    private var label: String {
        switch stage {
        case .idle: return String(localized: "Press and hold to aim")
        case .raising: return String(localized: "Aiming…")
        case .holding:
            return String(localized: "Holding • \(hold.formatted(.number.precision(.fractionLength(1))))s")
        case .overheld: return String(localized: "OVERDRAW")
        case .fired: return String(localized: "Broke")
        }
    }
}
