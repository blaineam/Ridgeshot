import SwiftUI
import GameKit
import RidgeshotCore

/// Hosts Apple's native Game Center leaderboard view full-screen.
///
/// `GKGameCenterViewController(leaderboardID:)` is a self-contained
/// UIViewController that ships with its OWN navigation bar + Done button. It
/// expects to be presented modally, not embedded inside a SwiftUI VStack.
/// The previous implementation wrapped it in a VStack with our own header,
/// which clamped the GC view to the lower portion of the screen (header
/// pinned above, leaderboard squished underneath, "2/3 down the screen").
///
/// Fix: present it as a full-screen view controller — it manages its own
/// navigation. When the user taps Done, the delegate routes back to the
/// main menu. If the player isn't authenticated, we render a friendly
/// SwiftUI fallback instead of the bald native VC (which silently shows
/// blank otherwise).
struct LeaderboardView: View {

    @EnvironmentObject private var session: GameSession
    @State private var attemptingAuth = false

    var body: some View {
        ZStack {
            // Match the menu's dark background so the brief transition from
            // menu → leaderboard doesn't flash white.
            Color(red: 0.06, green: 0.10, blue: 0.22)
                .ignoresSafeArea()

            if session.gameCenter.isAuthenticated {
                GameCenterLeaderboardController(onDone: {
                    session.route = .menu
                })
                .ignoresSafeArea()
            } else {
                notAuthenticatedView
                    // Show a small Back chip in the top-left so the user
                    // isn't stranded while not signed in.
                    .overlay(alignment: .topLeading) {
                        Button {
                            // Defer the route change one tick so the button's
                            // tap-state renders before SwiftUI starts the menu
                            // compose work.
                            DispatchQueue.main.async {
                                session.route = .menu
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "chevron.left")
                                Text("Back")
                            }
                            .font(.body.bold())
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            // Opaque tinted fill — same offscreen-blur perf
                            // concern as the other view backgrounds.
                            .background(Color.black.opacity(0.55), in: Capsule())
                        }
                        .foregroundStyle(.white)
                        .accessibilityIdentifier("leaderboard.back")
                        .padding(.leading, 12)
                        .padding(.top, 8)
                    }
            }
        }
    }

    private var notAuthenticatedView: some View {
        VStack(spacing: 20) {
            Spacer()
            Image(systemName: "trophy")
                .font(.system(size: 60))
                .foregroundStyle(.orange)
            Text("Sign in to Game Center")
                .font(.title2.bold())
                .foregroundStyle(.white)
                .accessibilityIdentifier("leaderboard.signIn.title")
            Text("Your wins won't appear on the global leaderboard until you sign in. Open the Game Center app and sign in, then come back.")
                .font(.footnote)
                .foregroundStyle(.white.opacity(0.7))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            Button {
                attemptingAuth = true
                Task {
                    await session.gameCenter.authenticate()
                    attemptingAuth = false
                }
            } label: {
                if attemptingAuth {
                    ProgressView()
                        .tint(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                } else {
                    Text("Try again")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
            }
            .buttonStyle(.borderedProminent)
            .padding(.horizontal, 60)
            .disabled(attemptingAuth)
            .accessibilityIdentifier("leaderboard.tryAgain")
            Spacer()
        }
    }
}

/// UIViewControllerRepresentable that hosts GKGameCenterViewController.
///
/// `GKGameCenterViewController` ships its OWN navigation bar internally, so
/// the prior version that wrapped it in a `UINavigationController` crashed
/// with "Pushing a navigation controller is not supported" — SwiftUI's
/// embedding tries to push the navigation controller onto the parent's nav
/// stack, which UIKit doesn't allow.
///
/// The fix is the standard SwiftUI-to-modal-UIVC pattern: return a plain
/// host view controller that presents the GameCenter view controller
/// modally in `viewDidAppear`. The host stays mounted under SwiftUI; the
/// GameCenter VC lives in its own modal presentation context, which is
/// exactly what `GKGameCenterViewController` expects.
struct GameCenterLeaderboardController: UIViewControllerRepresentable {
    let onDone: () -> Void

    func makeUIViewController(context: Context) -> GameCenterHostViewController {
        let host = GameCenterHostViewController()
        host.onDone = onDone
        host.delegate = context.coordinator
        return host
    }

    func updateUIViewController(_ uiViewController: GameCenterHostViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onDone: onDone) }

    final class Coordinator: NSObject, GKGameCenterControllerDelegate {
        let onDone: () -> Void
        init(onDone: @escaping () -> Void) { self.onDone = onDone }
        func gameCenterViewControllerDidFinish(_ gc: GKGameCenterViewController) {
            gc.presentingViewController?.dismiss(animated: true) { [onDone] in
                onDone()
            }
        }
    }
}

/// Plain host UIVC that presents GKGameCenterViewController modally. Owning
/// a host VC (instead of returning the GK VC directly to SwiftUI) lets the
/// GK VC use UIKit's normal modal-presentation chrome — its built-in nav
/// bar, Done button, and dismissal animation all just work.
final class GameCenterHostViewController: UIViewController {
    var onDone: (() -> Void)?
    weak var delegate: GKGameCenterControllerDelegate?

    private var didPresent = false

    override func viewDidLoad() {
        super.viewDidLoad()
        // Match the menu background so the brief moment before the GC modal
        // appears doesn't flash white.
        view.backgroundColor = UIColor(red: 0.06, green: 0.10, blue: 0.22, alpha: 1)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !didPresent else { return }
        didPresent = true
        let gcVC = GKGameCenterViewController(
            leaderboardID: GameCenterManager.winsLeaderboardID,
            playerScope: .global,
            timeScope: .allTime
        )
        gcVC.gameCenterDelegate = delegate
        present(gcVC, animated: true)
    }
}
