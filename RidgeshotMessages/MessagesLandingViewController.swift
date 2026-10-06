import UIKit
import SwiftUI
import RidgeshotCore

/// SwiftUI-based landing screen for the iMessage extension.
///
/// Visual language mirrors the main menu (dusk sky gradient, ridgeline
/// silhouettes, brass-accented title) so the bubble UI doesn't feel like a
/// generic SwiftUI form. iMessage's compact mode is short (~270pt tall), so
/// we keep the layout dense — title + format picker + action button.
final class MessagesLandingViewController: UIViewController {

    enum Action {
        /// Send a brand-new match challenge. Sender picks both the format
        /// (Quickfire / Classic / Tournament) AND the target mode (Olympic
        /// vs 3D Animals) so the recipient knows what they're walking into
        /// when they open the bubble. The target mode is encoded into the
        /// shared Match payload so both clients render the same targets.
        case createMatch(MatchFormat, TargetMode)
        /// Take the recipient's turn INSIDE the iMessage extension —
        /// expands the presentation style and embeds InMessageGameView.
        /// This is the primary play path now (replaces the old open-app
        /// hop).
        case takeTurn(Match)
        /// Legacy: open the host app with the bubble payload. Kept as a
        /// fallback for users who explicitly want the full SceneKit game
        /// instead of the lightweight in-bubble version.
        case openApp
        /// Send the just-completed local turn back to the conversation as
        /// a new bubble. The payload comes from the App Group shared
        /// storage that the host app wrote when the local player finished
        /// their shot.
        case sendPendingTurn(Match)
        /// Match has ended (one player won, both saw the bubble) and the
        /// viewer wants to start a brand-new match with the same opponent
        /// + same format + same target mode. The handler composes a fresh
        /// Match and sends it as a new bubble.
        case rematch(Match)
    }

    /// True when the locally-viewing user IS the participant who sent the
    /// currently-selected bubble. Drives the matchInProgressBlock — we
    /// show "Waiting on opponent" instead of "Take my turn" because the
    /// turn is in the OTHER player's court at this point in the loop.
    public var localIsBubbleSender: Bool = false

    private let match: Match?
    /// Pending outgoing turn the host app just finished. When non-nil
    /// the landing view shows a "Send your turn" CTA instead of the
    /// default match-in-progress or new-match UI.
    private let pendingTurn: Match?
    /// Which slot the local viewer occupies (.one if they started the
    /// match, .two if they're responding to a challenge). Drives label
    /// remapping so each player sees themselves as "You" on the left
    /// and the opponent as "Challenger" on the right regardless of
    /// which raw slot they sit in. Nil for pass-and-play-style matches
    /// or before iMessage hands us a participant id — we fall back to
    /// the baked player.displayName values in that case.
    private let viewerSlot: PlayerSlot?
    /// Age gate, read from the App Group cache the MAIN APP writes after a
    /// Declared Age Range check. The extension can't run the system request
    /// itself, so: no cached adult verification ⇒ 3D animal targets don't
    /// exist in the bubble UI (composer hides the mode, animal challenges
    /// show a blocked notice instead of the play CTA). Steel Plates /
    /// Bottle Blast / Olympic are unaffected.
    private let isAdultVerified: Bool
    private let handler: (Action) -> Void

    init(match: Match?, pendingTurn: Match? = nil, localIsBubbleSender: Bool = false,
         viewerSlot: PlayerSlot? = nil,
         isAdultVerified: Bool = AgeGateStore.isAdultVerified,
         handler: @escaping (Action) -> Void) {
        self.match = match
        self.pendingTurn = pendingTurn
        self.viewerSlot = viewerSlot
        self.isAdultVerified = isAdultVerified
        self.handler = handler
        super.init(nibName: nil, bundle: nil)
        self.localIsBubbleSender = localIsBubbleSender
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        // Background colour matches the SwiftUI gradient's top stop (dusk
        // teal) so the transition into the SwiftUI content has no flash.
        view.backgroundColor = UIColor(red: 0.10, green: 0.18, blue: 0.26, alpha: 1)

        let host = UIHostingController(rootView: MessagesLandingView(
            match: match,
            pendingTurn: pendingTurn,
            localIsBubbleSender: localIsBubbleSender,
            viewerSlot: viewerSlot,
            isAdultVerified: isAdultVerified,
            onAction: { [weak self] in self?.handler($0) }
        ))
        host.view.backgroundColor = .clear
        addChild(host)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])
        host.didMove(toParent: self)
    }
}

private struct MessagesLandingView: View {
    let match: Match?
    let pendingTurn: Match?
    let localIsBubbleSender: Bool
    /// Which slot the local viewer occupies (see
    /// `MessagesLandingViewController.viewerSlot`). When non-nil, the
    /// rendering layer remaps so the local viewer always reads as "You"
    /// and the opponent as "Challenger" — both ends of the conversation
    /// see themselves on the left side of the score row.
    let viewerSlot: PlayerSlot?
    /// See `MessagesLandingViewController.isAdultVerified`.
    let isAdultVerified: Bool
    let onAction: (MessagesLandingViewController.Action) -> Void

    @State private var format: MatchFormat = .classic
    /// Sender's choice of target style. Olympic is the default because it's
    /// the most recognisable for first-time recipients; the picker lets them
    /// switch to 3D Animals when challenging an experienced friend. The
    /// chosen mode rides along in the Match payload so both players see the
    /// same targets when they open the bubble.
    @State private var targetMode: TargetMode = .olympic

    /// Brand brass — reused on title underglow + action buttons so the
    /// iMessage UI matches the main menu's accent. Warm, slightly oxidized
    /// copper / brass tone; the Pinline-era fluorescent brass is gone.
    private let brass = Color(red: 0.78, green: 0.58, blue: 0.28)

    var body: some View {
        ZStack {
            atmosphericBackground
                .ignoresSafeArea()

            VStack(spacing: 14) {
                titleBlock
                    .padding(.top, 12)

                Spacer(minLength: 4)

                // Priority order:
                //   1. Pending outgoing turn from the host app — about to
                //      be sent as a new bubble.
                //   2. Completed match — show results card + rematch CTA.
                //   3. In-progress match — show "Take my turn" (or
                //      "Waiting…" if the local user is the sender of THIS
                //      bubble; the play has already passed back to the
                //      opponent).
                //   4. No match in bubble — new-match composer.
                if let pending = pendingTurn {
                    pendingTurnBlock(pending)
                } else if let match, match.isComplete {
                    matchCompleteBlock(match)
                } else if let match {
                    matchInProgressBlock(match)
                } else {
                    newMatchBlock
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 10)
        }
        .foregroundColor(.white)
    }

    // MARK: - Background

    /// Compressed version of the main menu's atmospheric background — sky
    /// gradient, three mountain bands, foreground hill. No animated sun in
    /// iMessage (extension lifetimes are short, repeat-forever animations
    /// waste battery and can cause Messages to evict the extension).
    private var atmosphericBackground: some View {
        GeometryReader { geo in
            ZStack {
                // Dusk sky — deep teal → soft purple band → warm amber horizon.
                LinearGradient(
                    stops: [
                        .init(color: Color(red: 0.10, green: 0.18, blue: 0.26), location: 0.00),
                        .init(color: Color(red: 0.18, green: 0.20, blue: 0.32), location: 0.42),
                        .init(color: Color(red: 0.32, green: 0.22, blue: 0.42), location: 0.66),
                        .init(color: Color(red: 0.62, green: 0.36, blue: 0.34), location: 0.86),
                        .init(color: Color(red: 0.86, green: 0.55, blue: 0.30), location: 1.00)
                    ],
                    startPoint: .top, endPoint: .bottom
                )

                // Single static setting-sun disc.
                Circle()
                    .fill(RadialGradient(
                        colors: [Color(red: 0.98, green: 0.78, blue: 0.46),
                                 Color(red: 0.86, green: 0.45, blue: 0.22).opacity(0)],
                        center: .center, startRadius: 4, endRadius: 50
                    ))
                    .frame(width: 130, height: 130)
                    .position(x: geo.size.width * 0.30, y: geo.size.height * 0.84)

                // Charcoal-green ridgeline silhouettes.
                MiniMountainBand(seed: 11, peaks: 6, baseY: 0.78, amplitude: 0.07,
                                 color: Color(red: 0.20, green: 0.26, blue: 0.28))
                MiniMountainBand(seed: 27, peaks: 5, baseY: 0.85, amplitude: 0.09,
                                 color: Color(red: 0.11, green: 0.17, blue: 0.16))
                MiniForegroundHill(color: Color(red: 0.06, green: 0.10, blue: 0.09))
                    .ignoresSafeArea()
            }
        }
    }

    // MARK: - Title

    private var titleBlock: some View {
        VStack(spacing: 2) {
            ZStack {
                Text("RIDGESHOT")
                    .font(.system(size: 30, weight: .black, design: .rounded))
                    .kerning(8)
                    .foregroundStyle(brass)
                    .blur(radius: 10)
                    .opacity(0.7)

                Text("RIDGESHOT")
                    .font(.system(size: 30, weight: .black, design: .rounded))
                    .kerning(8)
                    .foregroundStyle(LinearGradient(
                        colors: [
                            Color(red: 0.94, green: 0.92, blue: 0.84),
                            Color(red: 0.78, green: 0.58, blue: 0.28),
                            Color(red: 0.62, green: 0.40, blue: 0.20)
                        ],
                        startPoint: .top, endPoint: .bottom
                    ))
            }

            HStack(spacing: 8) {
                Image(systemName: "scope")
                    .font(.caption2)
                    .foregroundStyle(brass.opacity(0.85))
                Text("1v1 MARKSMAN")
                    .font(.system(size: 10, weight: .heavy, design: .rounded))
                    .tracking(4)
                    .foregroundStyle(.white.opacity(0.75))
                Image(systemName: "scope")
                    .font(.caption2)
                    .foregroundStyle(brass.opacity(0.85))
            }
        }
    }

    // MARK: - Match-in-progress block

    private func matchInProgressBlock(_ match: Match) -> some View {
        let local = localScorePair(in: match)
        return VStack(spacing: 10) {
            Text("MATCH IN PROGRESS")
                .font(.system(size: 11, weight: .heavy, design: .rounded))
                .tracking(3)
                .foregroundStyle(.white.opacity(0.7))
                .accessibilityIdentifier("im.status")

            HStack(spacing: 18) {
                ScoreCell(name: local.localName,
                          identifier: "im.score.local",
                          score: local.localScore,
                          isLeading: local.localScore >= local.opponentScore)
                Text("vs")
                    .font(.system(size: 14, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white.opacity(0.55))
                ScoreCell(name: local.opponentName,
                          identifier: "im.score.opponent",
                          score: local.opponentScore,
                          isLeading: local.opponentScore > local.localScore)
            }

            Text("End \(match.endIndex + 1)/\(match.format.endsCount) • \(match.format.displayName)")
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.6))
                .accessibilityIdentifier("im.endInfo")

            // Pass-of-play gate. When we know the viewer's slot we can
            // make a structurally correct decision: it's the local
            // user's turn iff THEIR slot is the currentShooter. That
            // works even when the iMessage sender/local participant
            // UUIDs lie (which they do across same-Apple-ID devices,
            // and during self-tests where the sender == local).
            //
            // For legacy matches without a stamped originator we fall
            // back to the older "did the local user send the most
            // recent bubble" heuristic.
            let isMyTurn: Bool = {
                if let slot = viewerSlot { return slot == match.currentShooter }
                return !localIsBubbleSender
            }()
            if !isMyTurn {
                // The turn has passed back to the opponent — show a
                // clear "waiting" affordance and don't let the local
                // user replay from their own bubble.
                HStack(spacing: 8) {
                    Image(systemName: "hourglass")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(Color(red: 0.78, green: 0.58, blue: 0.28))
                    Text("Waiting for \(opponentName(for: match))")
                        .font(.system(size: 13, weight: .heavy, design: .rounded))
                        .foregroundStyle(.white.opacity(0.85))
                        .accessibilityIdentifier("im.waiting")
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
                .background(Color.black.opacity(0.45))
                .clipShape(Capsule())
                .padding(.top, 4)
            } else if !ContentGate.isMatchPlayable(match, isAdultVerified: isAdultVerified) {
                // Age gate: this challenge uses 3D animal targets and the
                // local user isn't adult-verified. Targets can't be
                // substituted (both clients derive identical stations from
                // the shared seed + mode), so decline with a clear notice.
                // Verification itself lives in the main app's target
                // picker — extensions can't run the system age sheet.
                blockedAnimalNotice
            } else {
                // **Single CTA — play the full game in the bubble.** The
                // earlier "Open full app" fallback was dropped: the
                // in-bubble experience now ships the entire 3D scene,
                // SFX, opponent replays, the lot — there's nothing the
                // main app does for a turn that the bubble doesn't, and
                // surfacing two CTAs just diluted the obvious action.
                AccentButton(title: "Take my turn", identifier: "im.takeTurn", icon: "scope") {
                    onAction(.takeTurn(match))
                }
                .padding(.top, 4)
            }
        }
    }

    /// Decline notice for an age-gated incoming challenge. Mirrors the
    /// "Waiting" capsule's visual language so it reads as a state, not an
    /// error screen.
    private var blockedAnimalNotice: some View {
        HStack(spacing: 8) {
            Image(systemName: "lock.fill")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(Color(red: 0.78, green: 0.58, blue: 0.28))
            Text("This match uses 3D animal targets.\nVerify your age in the Ridgeshot app to play it.")
                .font(.system(size: 12, weight: .heavy, design: .rounded))
                .foregroundStyle(.white.opacity(0.85))
                .multilineTextAlignment(.leading)
                .accessibilityIdentifier("im.animalsBlocked")
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(Color.black.opacity(0.45))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .padding(.top, 4)
    }

    /// Name of the player whose turn is next. Used only for the
    /// "Waiting for X" label in the sender-side wait state.
    private func opponentName(for match: Match) -> String {
        // From the local viewer's perspective the opponent is always
        // "Challenger" unless they're in the wrong slot (no viewerSlot)
        // in which case fall back to whoever is the next shooter.
        if viewerSlot != nil { return String(localized: "Challenger") }
        return match.player(at: match.currentShooter).displayName
    }

    /// Bundle of localised labels + scores ready for the landing card,
    /// flipped so the local viewer always reads as "You" on the left
    /// and the opponent as "Challenger" on the right. Falls back to the
    /// baked player.displayName values when `viewerSlot` is nil (the
    /// brief window before iMessage hands us a participant id, or
    /// non-iMessage payloads).
    private func localScorePair(in match: Match)
        -> (localName: String, localScore: Int,
            opponentName: String, opponentScore: Int) {
        if let slot = viewerSlot {
            return (
                localName: String(localized: "You"),
                localScore: match.score(for: slot),
                opponentName: String(localized: "Challenger"),
                opponentScore: match.score(for: slot.opponent)
            )
        }
        return (
            localName: match.player1.displayName,
            localScore: match.score(for: .one),
            opponentName: match.player2.displayName,
            opponentScore: match.score(for: .two)
        )
    }

    /// "You won" when the baked name is the local "You" (a sentence built
    /// around the pronoun reads wrong in German: "Du hat gewonnen").
    private static func wonBanner(for name: String) -> String {
        if name == String(localized: "You") || name == "You" { return String(localized: "You won") }
        return String(localized: "\(name) won")
    }

    // MARK: - Match-complete (game over) block

    /// Shown when match.isComplete. Big winner banner, both totals, a
    /// "Rematch" CTA that composes a fresh match with the same players
    /// + format + target mode.
    private func matchCompleteBlock(_ match: Match) -> some View {
        // Build the winner banner from the local viewer's perspective.
        // If the local viewer's slot won → "You won". If the opponent
        // won → "Challenger won". Falls back to baked player display
        // names when viewerSlot is nil.
        let winnerBanner: String? = {
            switch match.outcome {
            case .player1Won:
                if let slot = viewerSlot { return slot == .one ? String(localized: "You won") : String(localized: "Challenger won") }
                return Self.wonBanner(for: match.player1.displayName)
            case .player2Won:
                if let slot = viewerSlot { return slot == .two ? String(localized: "You won") : String(localized: "Challenger won") }
                return Self.wonBanner(for: match.player2.displayName)
            case .tiedAwaitingShootOff: return nil
            case .inProgress: return nil
            }
        }()

        let local = localScorePair(in: match)
        let localWon = (match.outcome == .player1Won && viewerSlot == .one) ||
                       (match.outcome == .player2Won && viewerSlot == .two)
        let opponentWon = (match.outcome == .player1Won && viewerSlot == .two) ||
                          (match.outcome == .player2Won && viewerSlot == .one)

        return VStack(spacing: 10) {
            Text("MATCH COMPLETE")
                .font(.system(size: 11, weight: .heavy, design: .rounded))
                .tracking(3)
                .foregroundStyle(.white.opacity(0.7))
                .accessibilityIdentifier("im.status")

            if let winnerBanner {
                Text(winnerBanner)
                    .font(.system(size: 22, weight: .black, design: .rounded))
                    .foregroundStyle(LinearGradient(
                        colors: [Color(red: 0.94, green: 0.92, blue: 0.84),
                                 Color(red: 0.78, green: 0.58, blue: 0.28),
                                 Color(red: 0.62, green: 0.40, blue: 0.20)],
                        startPoint: .top, endPoint: .bottom
                    ))
                    .shadow(color: Color(red: 0.78, green: 0.58, blue: 0.28).opacity(0.5), radius: 10)
                    .accessibilityIdentifier("im.winner")
            } else {
                Text("Sudden death")
                    .font(.system(size: 22, weight: .black, design: .rounded))
                    .foregroundStyle(.white)
                    .accessibilityIdentifier("im.winner")
            }

            HStack(spacing: 18) {
                ScoreCell(name: local.localName,
                          identifier: "im.score.local",
                          score: local.localScore,
                          isLeading: localWon)
                Text("vs")
                    .font(.system(size: 14, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white.opacity(0.55))
                ScoreCell(name: local.opponentName,
                          identifier: "im.score.opponent",
                          score: local.opponentScore,
                          isLeading: opponentWon)
            }

            AccentButton(title: "Rematch", identifier: "im.rematch", icon: "arrow.triangle.2.circlepath") {
                onAction(.rematch(match))
            }
            .padding(.top, 4)
        }
    }

    // MARK: - Pending-outgoing-turn block

    /// Shown when the host app finished a turn and stashed the updated
    /// match in App Group storage. The recipient just needs to tap "Send"
    /// and we insert the new bubble into the conversation.
    private func pendingTurnBlock(_ match: Match) -> some View {
        let local = localScorePair(in: match)
        return VStack(spacing: 10) {
            Text("YOUR TURN IS READY")
                .font(.system(size: 11, weight: .heavy, design: .rounded))
                .tracking(3)
                .foregroundStyle(.white.opacity(0.7))
                .accessibilityIdentifier("im.status")

            HStack(spacing: 18) {
                ScoreCell(name: local.localName,
                          identifier: "im.score.local",
                          score: local.localScore,
                          isLeading: local.localScore >= local.opponentScore)
                Text("vs")
                    .font(.system(size: 14, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white.opacity(0.55))
                ScoreCell(name: local.opponentName,
                          identifier: "im.score.opponent",
                          score: local.opponentScore,
                          isLeading: local.opponentScore > local.localScore)
            }

            Text("End \(match.endIndex + 1)/\(match.format.endsCount) • \(match.format.displayName)")
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.6))
                .accessibilityIdentifier("im.endInfo")

            AccentButton(title: "Send turn", identifier: "im.sendTurn", icon: "paperplane.fill") {
                onAction(.sendPendingTurn(match))
            }
            .padding(.top, 4)
        }
    }

    // MARK: - New-match block

    private var newMatchBlock: some View {
        VStack(spacing: 8) {
            Text("CHOOSE A FORMAT")
                .font(.system(size: 11, weight: .heavy, design: .rounded))
                .tracking(3)
                .foregroundStyle(.white.opacity(0.7))
                .accessibilityIdentifier("im.status")

            HStack(spacing: 6) {
                ForEach(MatchFormat.allCases, id: \.self) { f in
                    FormatPill(format: f, isSelected: format == f) {
                        format = f
                    }
                    .accessibilityIdentifier("im.format.\(f.rawValue)")
                    .accessibilityAddTraits(format == f ? .isSelected : [])
                }
            }

            Text("TARGETS")
                .font(.system(size: 11, weight: .heavy, design: .rounded))
                .tracking(3)
                .foregroundStyle(.white.opacity(0.7))
                .padding(.top, 2)

            // Mirror the in-app Settings layout: two side-by-side pills so
            // the sender can pick Olympic (paper 10-ring) vs 3D Animals
            // (whitetail/turkey/boar). The recipient is bound to whatever
            // the sender picks — the mode is encoded into the Match
            // payload so both clients render the same targets.
            // Age gate: non-verified users only ever see (and send)
            // non-animal modes. Verification lives in the main app; the
            // extension reads the cached result.
            HStack(spacing: 6) {
                ForEach(ContentGate.allowedTargetModes(isAdultVerified: isAdultVerified),
                        id: \.self) { mode in
                    TargetModePill(mode: mode, isSelected: targetMode == mode) {
                        targetMode = mode
                    }
                    .accessibilityIdentifier("im.target.\(mode.rawValue)")
                    .accessibilityAddTraits(targetMode == mode ? .isSelected : [])
                }
            }

            AccentButton(title: "Send challenge", identifier: "im.sendChallenge", icon: "paperplane.fill") {
                onAction(.createMatch(format, targetMode))
            }
            .padding(.top, 2)
        }
    }
}

// MARK: - Building blocks

private struct ScoreCell: View {
    let name: String
    /// XCUITest handle for the score (no visual effect).
    let identifier: String
    let score: Int
    let isLeading: Bool
    private let brass = Color(red: 0.78, green: 0.58, blue: 0.28)
    var body: some View {
        VStack(spacing: 2) {
            Text(name)
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .foregroundStyle(.white.opacity(0.7))
                .lineLimit(1)
            Text("\(score)")
                .font(.system(size: 30, weight: .black, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(isLeading ? brass : .white)
                .accessibilityIdentifier(identifier)
        }
        .frame(minWidth: 64)
    }
}

private struct FormatPill: View {
    let format: MatchFormat
    let isSelected: Bool
    let action: () -> Void
    private let brass = Color(red: 0.78, green: 0.58, blue: 0.28)
    var body: some View {
        Button(action: action) {
            VStack(spacing: 0) {
                Text(format.displayName)
                    .font(.system(size: 11, weight: .heavy, design: .rounded))
                Text(blurb)
                    .font(.system(size: 9, weight: .medium, design: .rounded))
            }
            .frame(maxWidth: .infinity, minHeight: 38)
            .background(
                isSelected
                    ? AnyShapeStyle(LinearGradient(colors: [brass, brass.opacity(0.75)],
                                                   startPoint: .leading, endPoint: .trailing))
                    : AnyShapeStyle(.ultraThinMaterial)
            )
            .foregroundColor(isSelected ? .black : .white)
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(isSelected ? brass : .white.opacity(0.15), lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 10))
        }
    }
    private var blurb: String {
        switch format {
        case .quickfire: return "3×3"
        case .classic:   return "6×5"
        case .tournament: return "10×3"
        }
    }
}

/// Side-by-side pill for picking the target mode (Olympic vs 3D Animals).
/// Visual language matches FormatPill — same height, same border, same
/// brass active state — so the two pickers read as a single row of
/// controls in the bubble layout.
private struct TargetModePill: View {
    let mode: TargetMode
    let isSelected: Bool
    let action: () -> Void
    private let brass = Color(red: 0.78, green: 0.58, blue: 0.28)

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: modeIcon(for: mode))
                    .font(.system(size: 11, weight: .heavy))
                Text(mode.displayName)
                    .font(.system(size: 11, weight: .heavy, design: .rounded))
            }
            .frame(maxWidth: .infinity, minHeight: 32)
            .background(
                isSelected
                    ? AnyShapeStyle(LinearGradient(colors: [brass, brass.opacity(0.75)],
                                                   startPoint: .leading, endPoint: .trailing))
                    : AnyShapeStyle(Color.white.opacity(0.08))
            )
            .foregroundColor(isSelected ? .black : .white)
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(isSelected ? brass : .white.opacity(0.15), lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 10))
        }
    }

    private func modeIcon(for mode: TargetMode) -> String {
        switch mode {
        case .olympic:     return "scope"
        case .animalsOnly: return "pawprint.fill"
        case .steelOnly:   return "shield.fill"
        case .bottleBlast: return "wineglass.fill"
        }
    }
}

private struct AccentButton: View {
    let title: LocalizedStringKey
    /// XCUITest handle (no visual effect).
    let identifier: String
    let icon: String
    let action: () -> Void
    private let brass = Color(red: 0.78, green: 0.58, blue: 0.28)
    /// Copper — slightly darker, redder than brass. Used as the bottom stop
    /// of the button's gradient so the fill reads as a polished receiver.
    private let copper = Color(red: 0.62, green: 0.40, blue: 0.20)
    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                Text(title)
            }
            .font(.system(size: 14, weight: .heavy, design: .rounded))
            .foregroundStyle(Color(red: 0.13, green: 0.18, blue: 0.16))
            .padding(.horizontal, 22)
            .padding(.vertical, 10)
            .background(
                LinearGradient(
                    colors: [brass, copper],
                    startPoint: .top, endPoint: .bottom
                )
            )
            .clipShape(Capsule())
            .shadow(color: brass.opacity(0.5), radius: 10)
        }
        .accessibilityIdentifier(identifier)
    }
}

// MARK: - Atmospheric shapes (mini versions of MainMenuView's)

private struct MiniMountainBand: View {
    let seed: UInt64
    let peaks: Int
    let baseY: CGFloat
    let amplitude: CGFloat
    let color: Color
    var body: some View {
        GeometryReader { geo in
            Path { path in
                var rng = SeededRNG(seed: seed)
                let w = geo.size.width
                let h = geo.size.height
                let baseLine = h * baseY
                path.move(to: CGPoint(x: -2, y: h + 4))
                path.addLine(to: CGPoint(x: -2, y: baseLine))
                let segments = peaks * 2
                for i in 0...segments {
                    let x = w * CGFloat(i) / CGFloat(segments)
                    let isPeak = i.isMultiple(of: 2) == false
                    let jitter = CGFloat(Double.random(in: 0.5...1.0, using: &rng))
                    let y = isPeak
                        ? baseLine - amplitude * h * jitter
                        : baseLine + CGFloat.random(in: -2...2)
                    path.addLine(to: CGPoint(x: x, y: y))
                }
                path.addLine(to: CGPoint(x: w + 2, y: baseLine))
                path.addLine(to: CGPoint(x: w + 2, y: h + 4))
                path.closeSubpath()
            }
            .fill(color)
        }
    }
}

private struct MiniForegroundHill: View {
    let color: Color
    var body: some View {
        GeometryReader { geo in
            Path { path in
                let w = geo.size.width
                let h = geo.size.height
                path.move(to: CGPoint(x: 0, y: h))
                path.addLine(to: CGPoint(x: 0, y: h * 0.92))
                path.addCurve(
                    to: CGPoint(x: w, y: h * 0.91),
                    control1: CGPoint(x: w * 0.35, y: h * 0.86),
                    control2: CGPoint(x: w * 0.65, y: h * 0.96)
                )
                path.addLine(to: CGPoint(x: w, y: h))
                path.closeSubpath()
            }
            .fill(color)
        }
    }
}
