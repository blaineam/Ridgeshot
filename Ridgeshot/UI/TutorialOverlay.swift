import SwiftUI
import RidgeshotCore

/// Onboarding overlay that walks new players through their first shot.
/// Auto-advances based on observed draw stage. Player can Skip at any time.
struct TutorialOverlay: View {

    /// Observed directly: GameView holds the engine in @State without
    /// subscribing to it, so a plain `stage` value passed down from
    /// GameView's body went stale the moment the player pressed — the
    /// coachmarks never auto-advanced as the rifle came up.
    @ObservedObject var engine: ShotEngine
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
        .onChange(of: engine.stage) { _, newStage in
            // Auto-advance when player accomplishes the current step.
            switch (step, newStage) {
            case (.aim, .raising):
                withAnimation(.easeInOut) { step = .holdAndZoom }
            case (.holdAndZoom, .holding):
                withAnimation(.easeInOut) { step = .pickPin }
            case (.fire, .fired):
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
            case .welcome: step = .aim
            case .aim: step = .holdAndZoom
            case .holdAndZoom: step = .pickPin
            case .pickPin: step = .readWind
            case .readWind: step = .fire
            case .fire: onDismiss()
            }
        }
    }
}

enum TutorialStep {
    case welcome, aim, holdAndZoom, pickPin, readWind, fire

    enum Position { case top, bottom }

    var title: String {
        switch self {
        case .welcome: return String(localized: "Welcome to Ridgeshot")
        case .aim: return String(localized: "Press and hold to settle")
        case .holdAndZoom: return String(localized: "Steady on glass")
        case .pickPin: return String(localized: "Pick your holdover")
        case .readWind: return String(localized: "Read the wind")
        case .fire: return String(localized: "Lift to break the trigger")
        }
    }

    var body: String {
        switch self {
        case .welcome:
            return String(localized: "First to 30 points wins. You'll alternate shots with your opponent. Let's walk through your first round — advance with Continue or by following the on-screen prompts.")
        case .aim:
            return String(localized: "Press anywhere on the screen and keep your finger down. The rifle shoulders and you settle into your shooting position.")
        case .holdAndZoom:
            return String(localized: "Keep holding. As you settle, the scope picture takes over — your zoomed reticle is your sight picture.")
        case .pickPin:
            return String(localized: "Tap a hash on the Christmas-tree reticle that matches the distance shown on the right-hand HUD. Zero is the center crosshair; the tree marks holdovers out to 800 yards.")
        case .readWind:
            return String(localized: "The wind indicator shows direction and speed. Crosswinds drift the bullet sideways — drag on the screen to apply windage.")
        case .fire:
            return String(localized: "When the reticle is on target, lift your finger to break the shot. Hold too long and your breathing wanders — don't wait.")
        }
    }

    var primaryAction: String {
        switch self {
        case .welcome: return String(localized: "Let's go")
        case .fire: return String(localized: "Got it")
        default: return String(localized: "Continue")
        }
    }

    var cardPosition: Position {
        switch self {
        case .welcome, .fire: return .bottom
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
                    .accessibilityIdentifier("tutorial.title")
                Spacer()
                Button("Skip") { onSkip() }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("tutorial.skip")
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
            .accessibilityIdentifier("tutorial.primary")
        }
        .padding(18)
        // Opaque tinted fill — was .regularMaterial; same perf concern as
        // the HUD pills (offscreen blur passes during compose / teardown).
        .background(Color(red: 0.10, green: 0.13, blue: 0.20))
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .shadow(color: .black.opacity(0.4), radius: 20)
    }
}
