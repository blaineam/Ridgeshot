import SwiftUI
import simd
import RidgeshotCore

/// Sits over the whole screen, captures the tap-and-hold gesture, and lets the player
/// drag to fine-tune their aim while at full draw.
struct RifleControlOverlay: View {

    @ObservedObject var engine: ShotEngine
    @Binding var sightZoomed: Bool
    let onRelease: () -> Void

    @State private var dragAnchor: CGSize = .zero
    /// Translation snapshot taken the first frame at .fullDraw. All aim-drag
    /// math is relative to THIS, not the initial touch-down — so the natural
    /// downward drift of a finger pulling the bow back doesn't register as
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
                                handleRelease()
                            }
                    )

                VStack {
                    Spacer()
                    DrawIndicator(stage: engine.stage, hold: engine.holdSeconds)
                        .padding(.bottom, sightZoomed ? 78 : 36)
                }
            }
        }
        // Match ReticleView/ArcherySceneView so geo.size.width is the FULL screen
        // width — needed for drag-pt → meter conversion to land at the same pin
        // screen position ReticleView computes from its own GeometryReader.
        .ignoresSafeArea()
    }

    private func handleDragChange(value: DragGesture.Value, size: CGSize) {
        switch engine.stage {
        case .idle:
            engine.beginDraw()
            dragAnchor = value.translation
            fullDrawAnchor = nil
            engine.aimAdjustTarget = .zero
        case .drawing:
            // INTENTIONALLY IGNORE drag during the draw phase. Pulling the
            // bow takes ~300ms of holding the screen, during which the
            // player's finger drifts a few dozen points — almost always
            // downward. Without this, that drift gets captured as deliberate
            // aim and the arrow flies wildly low before the peep ring even
            // finishes opening.
            break
        case .fullDraw, .overdraw:
            // First frame at full draw: re-anchor the drag baseline here.
            if fullDrawAnchor == nil {
                fullDrawAnchor = value.translation
                engine.aimAdjustTarget = .zero
                return
            }
            guard let anchor = fullDrawAnchor else { return }
            let dx = value.translation.width - anchor.width
            let dy = value.translation.height - anchor.height
            let mPerPoint = engine.station.distanceMeters / Double(size.width) * AimCalibration.metersPerPointConstant
            engine.aimAdjustTarget = SIMD2<Double>(
                x: Double(dx) * mPerPoint,
                y: Double(-dy) * mPerPoint
            )
        case .released:
            break
        }
    }

    private func handleRelease() {
        sightZoomed = false
        // Clear the per-shot anchor so the next shot starts fresh.
        fullDrawAnchor = nil
        onRelease()
    }
}

private struct DrawIndicator: View {
    let stage: DrawStage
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
        }
        .frame(width: 220, height: 18)
    }

    private var progress: CGFloat {
        switch stage {
        case .idle: return 0
        case .drawing(let p): return CGFloat(p)
        case .fullDraw, .overdraw, .released: return 1
        }
    }

    private var label: String {
        switch stage {
        case .idle: return "Tap and hold to draw"
        case .drawing: return "Drawing…"
        case .fullDraw:
            return String(format: "Full draw • %.1fs", hold)
        case .overdraw: return "OVERDRAW"
        case .released: return "Released"
        }
    }
}
