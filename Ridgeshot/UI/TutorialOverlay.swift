import SwiftUI
import RidgeshotCore

/// Onboarding overlay that walks new players through their first shot.
/// Auto-advances based on observed draw stage. Player can Skip at any time.
struct TutorialOverlay: View {

    let stage: DrawStage
    let onDismiss: () -> Void

    @State private var step: TutorialStep = .welcome

    var body: some View {
        ZStack {
            // Soft scrim that lets the scene show through
            Color.black.opacity(step == .welcome ? 0.55 : 0.30)
                .ignoresSafeArea()
                .allowsHitTesting(step == .welcome)

            // Coachmark card
            VStack {
                Spacer()
                CoachCard(
                    step: step,
                    onNext: advance,
                    onSkip: onDismiss
                )
                .padding(.horizontal, 20)
                .padding(.bottom, step.cardPosition == .bottom ? 110 : 40)
                Spacer().frame(height: step.cardPosition == .top ? 480 : 0)
            }
        }
        .transition(.opacity)
        .onChange(of: stage) { _, newStage in
            // Auto-advance when player accomplishes the current step.
            switch (step, newStage) {
            case (.draw, .drawing):
                withAnimation(.easeInOut) { step = .holdAndZoom }
            case (.holdAndZoom, .fullDraw):
                withAnimation(.easeInOut) { step = .pickPin }
            case (.release, .released):
                // Player finished their tutorial shot.
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    onDismiss()
                }
            default:
                break
            }
        }
    }

    private func advance() {
        withAnimation(.easeInOut) {
            switch step {
            case .welcome: step = .draw
            case .draw: step = .holdAndZoom
            case .holdAndZoom: step = .pickPin
            case .pickPin: step = .readWind
            case .readWind: step = .release
            case .release: onDismiss()
            }
        }
    }
}

enum TutorialStep {
    case welcome, draw, holdAndZoom, pickPin, readWind, release

    enum Position { case top, bottom }

    var title: String {
        switch self {
        case .welcome: return "Welcome to Ridgeshot"
        case .draw: return "Tap and hold to draw"
        case .holdAndZoom: return "The sight zooms in"
        case .pickPin: return "Pick the right pin"
        case .readWind: return "Read the wind"
        case .release: return "Lift to release"
        }
    }

    var body: String {
        switch self {
        case .welcome:
            return "First to 30 points wins. You'll alternate arrows with your opponent. Let's walk through your first shot — go through to the next prompt with Continue or by following the on-screen action."
        case .draw:
            return "Press anywhere on the screen and keep your finger down. Your bow raises into shooting position."
        case .holdAndZoom:
            return "Keep holding. When you reach full draw, you'll zoom into your compound-bow sight."
        case .pickPin:
            return "Tap a pin at the bottom for the distance shown on the right-hand HUD. Green 20yd, yellow 30, red 40, blue 50."
        case .readWind:
            return "The wind indicator shows direction and speed. Crosswinds push your arrow sideways — drag on the screen to compensate."
        case .release:
            return "When you're aligned, lift your finger to release. The longer you hold, the more your hand will shake — don't wait too long."
        }
    }

    var primaryAction: String {
        switch self {
        case .welcome: return "Let's go"
        case .release: return "Got it"
        default: return "Continue"
        }
    }

    var cardPosition: Position {
        switch self {
        case .welcome, .release: return .bottom
        case .pickPin, .readWind: return .top
        default: return .bottom
        }
    }
}

private struct CoachCard: View {
    let step: TutorialStep
    let onNext: () -> Void
    let onSkip: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(step.title)
                    .font(.title3.bold())
                Spacer()
                Button("Skip") { onSkip() }
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text(step.body)
                .font(.callout)
                .foregroundStyle(.white.opacity(0.85))
                .lineLimit(nil)

            Button {
                onNext()
            } label: {
                Text(step.primaryAction)
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
            }
            .buttonStyle(.borderedProminent)
            .tint(.orange)
        }
        .padding(18)
        // Opaque tinted fill — was .regularMaterial; same perf concern as
        // the HUD pills (offscreen blur passes during compose / teardown).
        .background(Color(red: 0.10, green: 0.13, blue: 0.20))
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .shadow(color: .black.opacity(0.4), radius: 20)
    }
}
