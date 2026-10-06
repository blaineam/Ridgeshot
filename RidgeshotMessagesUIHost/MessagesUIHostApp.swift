import UIKit
import SwiftUI
import RidgeshotCore

// Test-only host for the iMessage extension's UI (RidgeshotMessagesUITests).
//
// The shipping extension is only reachable inside the system Messages app,
// which is far too slow and brittle to drive from a test gate (the App Store
// capture harness needs 40 s holds and retries). This app compiles the SAME
// view sources the extension does — MessagesLandingViewController,
// InMessageGameView and the shared SceneKit game — and hosts them directly,
// with synthetic matches from IMessageScreenshotStub. The landing handler's
// Action (what MessagesViewController would do next: compose a bubble,
// expand into the game, …) is written to an on-screen label the tests read.
//
// Never part of the Ridgeshot scheme, the archive, or any shipped product.
//
// Launch arguments:
//   -UITestLanding new|take-turn|waiting|animals-blocked|complete|pending|game
//   -UITestAdult YES   (cached 18+ verification; default: not verified)

@main
struct MessagesUIHostApp: App {
    init() {
        UIView.setAnimationsEnabled(false)
    }

    var body: some Scene {
        WindowGroup {
            HostRoot()
                .ignoresSafeArea()
        }
    }
}

private struct HostRoot: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> HostRootViewController { HostRootViewController() }
    func updateUIViewController(_ controller: HostRootViewController, context: Context) {}
}

final class HostRootViewController: UIViewController {

    private let actionLabel = UILabel()

    private var landing: String {
        UserDefaults.standard.string(forKey: "UITestLanding") ?? "new"
    }

    private var isAdultVerified: Bool {
        UserDefaults.standard.bool(forKey: "UITestAdult")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        let child = makeContent()
        addChild(child)
        child.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(child.view)

        actionLabel.text = "none"
        actionLabel.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        actionLabel.textColor = .white
        actionLabel.backgroundColor = UIColor.black.withAlphaComponent(0.6)
        actionLabel.accessibilityIdentifier = "host.lastAction"
        actionLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(actionLabel)

        NSLayoutConstraint.activate([
            child.view.topAnchor.constraint(equalTo: view.topAnchor),
            child.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            child.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            child.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            actionLabel.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 8),
            actionLabel.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -4),
        ])
        child.didMove(toParent: self)
    }

    private func record(_ text: String) {
        actionLabel.text = text
    }

    private func makeContent() -> UIViewController {
        let inProgress = IMessageScreenshotStub.syntheticInProgressMatch()
        switch landing {
        case "take-turn":
            return landingVC(match: inProgress, viewerSlot: .two)
        case "waiting":
            return landingVC(match: inProgress, viewerSlot: .one)
        case "animals-blocked":
            var animals = inProgress
            animals.targetMode = .animalsOnly
            return landingVC(match: animals, viewerSlot: .two)
        case "complete":
            return landingVC(match: IMessageScreenshotStub.syntheticGameOverMatch(), viewerSlot: .one)
        case "pending":
            return landingVC(match: nil, pendingTurn: inProgress, viewerSlot: .two)
        case "game":
            // A fresh Quickfire match: no opponent shot yet, so no replay
            // cinematic before the controls unlock.
            let match = Match(
                format: .quickfire,
                player1: Player(id: "uitest.alex", displayName: "Alex"),
                player2: Player(id: "uitest.sam", displayName: "Sam", rifleColorHex: "2E63C8", trailColorRaw: "green"),
                targetMode: .olympic,
                rangeSeed: 12345
            )
            return UIHostingController(rootView: InMessageGameView(
                match: match,
                localSlot: .one,
                onTurnComplete: { [weak self] updated in
                    let shots = IMessageMatchBridge.totalShots(in: updated)
                    self?.record("turnComplete(shots: \(shots), shooter: \(updated.currentShooter.rawValue))")
                },
                onAbort: { [weak self] in self?.record("abort") }
            ))
        default:
            return landingVC(match: nil, viewerSlot: nil)
        }
    }

    private func landingVC(match: Match?, pendingTurn: Match? = nil,
                           viewerSlot: PlayerSlot?) -> UIViewController {
        MessagesLandingViewController(
            match: match,
            pendingTurn: pendingTurn,
            viewerSlot: viewerSlot,
            isAdultVerified: isAdultVerified
        ) { [weak self] action in
            self?.record(Self.describe(action))
        }
    }

    private static func describe(_ action: MessagesLandingViewController.Action) -> String {
        switch action {
        case .createMatch(let format, let mode): return "createMatch(\(format.rawValue), \(mode.rawValue))"
        case .takeTurn(let match): return "takeTurn(end: \(match.endIndex + 1))"
        case .openApp: return "openApp"
        case .sendPendingTurn(let match): return "sendPendingTurn(end: \(match.endIndex + 1))"
        case .rematch(let match): return "rematch(\(match.format.rawValue))"
        }
    }
}
