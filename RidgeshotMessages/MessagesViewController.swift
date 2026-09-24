import UIKit
import SwiftUI
import Messages
import os
import RidgeshotCore

/// iMessage extension: turn-by-turn 1v1 marksman played entirely inside
/// the bubble.
///
/// Flow:
///   1. Recipient taps the Ridgeshot bubble in a conversation
///   2. The extension activates; we read the embedded Match payload and
///      validate it against the App-Group "highest progress seen"
///      record. A deleted+replayed older bubble is silently coerced to
///      the latest cached state (Wise Flyer-style anti-cheat).
///   3. The landing UI shows score + "Take my turn" CTA.
///   4. Tap → we request `.expanded` presentation style and swap to the
///      embedded `InMessageGameView` so the game plays inside Messages
///      with no app-redirect.
///   5. While the game is running we OVERRIDE `willTransition(to:)` so
///      iMessage can't collapse the extension mid-shot (the user
///      pulling the keyboard or tapping the conversation tray would
///      otherwise dismiss the game and reset state).
///   6. On shot-land the game hands back the updated Match; we
///      `conversation.insert(...)` a fresh bubble and request
///      `.compact` to dismiss the expanded UI cleanly.
final class MessagesViewController: MSMessagesAppViewController {

    private let payloadKey = "ridgeshot_match"
    private var currentMatch: Match?

    // While true, we refuse to compact — see willTransition(to:).
    private var isPlayingTurn = false
    /// Set to true the moment the local user finishes a turn + we send
    /// the bubble. Forces presentLandingUI() to render the "Waiting for
    /// opponent" block even though `activeConversation.selectedMessage`
    /// hasn't been updated to the message we just inserted (iMessage
    /// doesn't auto-select inserted messages, so reading sender id off
    /// `selectedMessage` would return stale data and incorrectly show
    /// the "Take my turn" CTA right after sending).
    ///
    /// Cleared by didReceive when the opponent's next bubble arrives, so
    /// a user who leaves the drawer open after their turn auto-flips
    /// back to "Take my turn" the moment the opponent replies.
    private var didJustSendTurn = false
    private var landingHostingController: UIViewController?
    private var gameHostingController: UIViewController?

    override func willBecomeActive(with conversation: MSConversation) {
        super.willBecomeActive(with: conversation)
        // Screenshot mode: short-circuit to a deterministic pre-baked state
        // so the App Store capture script doesn't have to drive a real
        // match. Falls through to the production path when the UserDefault
        // isn't set, so production runs are untouched.
        if applyScreenshotStubIfNeeded(in: conversation) { return }
        decodeMatchIfNeeded(from: conversation.selectedMessage)
        presentLandingUI(triggerMessage: conversation.selectedMessage)
    }

    override func didReceive(_ message: MSMessage, conversation: MSConversation) {
        decodeMatchIfNeeded(from: message)
        // A fresh bubble arrived. If the user had been sitting on the
        // "Waiting for opponent" landing after just sending their turn,
        // clear the just-sent flag so the landing flips to "Take my
        // turn" automatically. We deliberately do NOT disturb an
        // in-flight turn — the OS shouldn't deliver a new bubble while
        // we're shooting (the opponent can't have moved without our
        // bubble having landed first), but if it does we'd rather let
        // the player finish their shot than yank the UI away.
        didJustSendTurn = false
        if !isPlayingTurn {
            presentLandingUI(triggerMessage: message)
        }
    }

    /// iMessage tries to compact the extension when the user pulls down
    /// the keyboard, taps the conversation tray, etc. While the game is
    /// in flight we re-request `.expanded` so play doesn't get
    /// interrupted. Once the turn is complete we accept the collapse.
    override func willTransition(to presentationStyle: MSMessagesAppPresentationStyle) {
        super.willTransition(to: presentationStyle)
        if presentationStyle == .compact && isPlayingTurn {
            // Hop one runloop tick — iMessage rejects sync re-requests
            // from inside willTransition.
            DispatchQueue.main.async { [weak self] in
                self?.requestPresentationStyle(.expanded)
            }
        }
    }

    // MARK: - Presentation

    /// Build the landing UI.
    ///
    /// `triggerMessage` is the MSMessage whose sender identity we should
    /// use to drive the "Waiting for opponent" vs "Take my turn"
    /// branching. Defaults to `activeConversation.selectedMessage`,
    /// but callers like `didReceive` should pass the freshly-arrived
    /// message because iMessage doesn't auto-select inserted messages
    /// and `selectedMessage` lags behind real state.
    ///
    /// The `didJustSendTurn` flag short-circuits this and forces the
    /// waiting state — set the moment we send a bubble back so the user
    /// sees "Waiting for Challenger" without depending on the conversation
    /// catching up.
    private func presentLandingUI(triggerMessage: MSMessage? = nil) {
        tearDownChildren()
        // Pull a pending outgoing turn if the host app finished one (still
        // supported as a legacy bridge — most players will play in the
        // bubble now and never trigger this).
        let pending = IMessageMatchBridge.loadPendingTurn()
        let localIsSender: Bool = {
            if didJustSendTurn { return true }
            let msg = triggerMessage ?? activeConversation?.selectedMessage
            guard let conversation = activeConversation,
                  let msg,
                  let sender = msg.senderParticipantIdentifier as UUID?
            else { return false }
            return sender == conversation.localParticipantIdentifier
        }()
        let vc = MessagesLandingViewController(
            match: currentMatch,
            pendingTurn: pending,
            localIsBubbleSender: localIsSender,
            viewerSlot: viewerSlot(in: currentMatch ?? pending)
        ) { [weak self] action in
            self?.handle(action: action)
        }
        embedChild(vc)
        landingHostingController = vc
    }

    /// Which slot the LOCAL viewer occupies in a given match.
    ///
    /// Resolution order:
    ///   1. **`iMessageOriginatorId`** — the canonical iMessage signal.
    ///      Present on every match created by an iMessage extension that
    ///      ships this field. Originator's UUID matches local → `.one`;
    ///      doesn't match → `.two`. Reliable for both ends.
    ///   2. **`localPlayerSlot(matching:)`** — covers older builds where
    ///      we stamped player1.id with the iMessage participant UUID
    ///      but didn't yet have the dedicated field. Still works for
    ///      the sender on their own device because their UUID matches
    ///      player1.id.
    ///   3. **nil** — legacy matches with neither marker. Caller falls
    ///      back to the message-sender heuristic
    ///      (`!localIsBubbleSender`), which is correct for distinct-
    ///      Apple-ID conversations.
    ///
    /// The earlier "any UUID-looking player1.id ⇒ slot .two" fallback
    /// was wrong: it misclassified the sender of a legacy bubble as
    /// .two, which then let `isMyTurn = (slot == currentShooter)`
    /// evaluate true right after they shot (their slot is .two and
    /// currentShooter just advanced to .two for the OPPONENT). The CTA
    /// stayed visible and the sender could replay their own bubble.
    private func viewerSlot(in match: Match?) -> PlayerSlot? {
        guard let match,
              let localId = activeConversation?.localParticipantIdentifier.uuidString
        else { return nil }
        if let originator = match.iMessageOriginatorId {
            return originator == localId ? .one : .two
        }
        if let slot = match.localPlayerSlot(matching: localId) {
            return slot
        }
        return nil
    }

    private func presentGameUI(for match: Match) {
        // Age gate (belt-and-suspenders — every caller is already gated):
        // never render animal targets for a non-adult-verified user.
        guard ContentGate.isMatchPlayable(match, isAdultVerified: AgeGateStore.isAdultVerified) else {
            currentMatch = match
            presentLandingUI()
            return
        }
        tearDownChildren()
        isPlayingTurn = true

        // Determine which slot the device-holder is taking this turn for.
        // For iMessage matches without a real GC ID we use the current
        // shooter as the local slot — the bubble's match has currentShooter
        // pre-set to whoever needs to play next.
        let localSlot = match.currentShooter

        let host = UIHostingController(rootView: InMessageGameView(
            match: match,
            localSlot: localSlot,
            onTurnComplete: { [weak self] updatedMatch in
                self?.completeTurn(with: updatedMatch)
            },
            onAbort: { [weak self] in
                self?.cancelTurn()
            }
        ))
        host.view.backgroundColor = UIColor(red: 0.04, green: 0.08, blue: 0.18, alpha: 1)
        embedChild(host)
        gameHostingController = host
    }

    private func embedChild(_ child: UIViewController) {
        addChild(child)
        child.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(child.view)
        NSLayoutConstraint.activate([
            child.view.topAnchor.constraint(equalTo: view.topAnchor),
            child.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            child.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            child.view.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])
        child.didMove(toParent: self)
    }

    private func tearDownChildren() {
        children.forEach {
            $0.willMove(toParent: nil)
            $0.view.removeFromSuperview()
            $0.removeFromParent()
        }
        landingHostingController = nil
        gameHostingController = nil
    }

    // MARK: - Actions

    private func handle(action: MessagesLandingViewController.Action) {
        switch action {
        case .createMatch(let format, let targetMode):
            // Stamp BOTH player1.id and Match.iMessageOriginatorId with
            // the sender's iMessage participant UUID. iMessageOriginatorId
            // is the canonical "who started this" marker — viewerSlot()
            // uses it as the primary signal. player1.id is also stamped
            // so localPlayerSlot(matching:) keeps working on the sender
            // side via the same match.id comparison path that Game Center
            // matches use.
            let myId = activeConversation?.localParticipantIdentifier.uuidString
                ?? UUID().uuidString
            var me  = Player(id: myId, displayName: String(localized: "You"),
                             rifleColorHex: "C03030")
            var opp = Player(id: UUID().uuidString, displayName: String(localized: "Challenger"),
                             rifleColorHex: "2E63C8")
            // Stamp distinct trail colors so the originator's and
            // receiver's tracers + bullet holes contrast on the
            // bubble's target view, regardless of either device's
            // SharedDefaults preference.
            BulletTrailColor.stampDistinctColors(p1: &me, p2: &opp)
            // Age gate: the composer already hides 3D Animals for
            // non-verified users; sanitize again here so no code path can
            // seed an animal match without verification.
            let gatedMode = ContentGate.sanitizedTargetMode(
                targetMode, isAdultVerified: AgeGateStore.isAdultVerified)
            let match = Match(format: format, player1: me, player2: opp,
                              targetMode: gatedMode,
                              iMessageOriginatorId: myId)
            // Seed the "highest progress" record so the brand-new bubble's
            // 0-shots state isn't treated as a regression next time we see it.
            IMessageMatchBridge.recordMatchProgress(match)
            // The sender plays their first shot BEFORE the bubble is
            // sent — mirrors the recipient's "tap-then-shoot-then-send"
            // flow and means the very first bubble in the conversation
            // already shows a score + "Challenger's shot" caption. Much
            // less confusing than firing an empty 0–0 bubble into the
            // thread and asking the opponent to start.
            requestPresentationStyle(.expanded)
            presentGameUI(for: match)

        case .openApp:
            // Now the in-bubble game is the primary play path. The OpenApp
            // action survives only as a fallback for very old bubble
            // payloads where the recipient might still prefer the main app.
            if let match = currentMatch {
                presentGameUI(for: match)
            } else {
                // No match in the bubble — open the host app for "browse
                // recent matches" navigation. The URL handler is wired in
                // RidgeshotApp.swift.
                extensionContext?.open(URL(string: "ridgeshot://open")!, completionHandler: nil)
            }

        case .takeTurn(let match):
            // Anti-tamper: if a regression is detected (sender deleted a
            // bubble and re-opened an older one), the resolver returns the
            // stored newest snapshot instead of the incoming stale payload.
            let resolved = IMessageMatchBridge.resolveIncomingMatch(match)
            // Pass-of-play guard. The CTA in MessagesLandingView is
            // already gated to only appear when isMyTurn is true, but
            // belt-and-suspenders: refuse to enter the game if our
            // resolved slot doesn't match the match's current shooter.
            // Protects against stale UI state (drawer re-opened while
            // showing an older bubble's CTA) and against any future
            // path that might surface the action without the view-side
            // check.
            if let slot = viewerSlot(in: resolved),
               slot != resolved.currentShooter {
                // Not our turn — drop back to the landing UI showing
                // the "Waiting for Challenger" state.
                currentMatch = resolved
                presentLandingUI()
                return
            }
            // Age gate: an animal-targets challenge can't be played without
            // adult verification (done in the main app). The landing UI
            // already swaps the CTA for a blocked notice; this guard covers
            // stale UI state.
            guard ContentGate.isMatchPlayable(resolved, isAdultVerified: AgeGateStore.isAdultVerified) else {
                currentMatch = resolved
                presentLandingUI()
                return
            }
            // Expand to the in-bubble game.
            requestPresentationStyle(.expanded)
            presentGameUI(for: resolved)

        case .sendPendingTurn(let match):
            // Legacy path: host app finished a turn and stashed it. We
            // record + send + clear.
            IMessageMatchBridge.recordMatchProgress(match)
            sendMatch(match, caption: smartCaption(for: match))
            IMessageMatchBridge.clearPendingTurn()

        case .rematch(let prior):
            // **Race-proof rematch.** Three things to fix relative to the
            // original implementation:
            //
            //   1. **iMessageOriginatorId was missing on the rematch** —
            //      `viewerSlot()` then fell back to the player.id
            //      heuristic, which assumes whoever was player1 in the
            //      ORIGINAL match is still player1. If the rematcher was
            //      player2 last time, the slot resolution worked only
            //      because the prior player.id values were preserved —
            //      fragile. Now we stamp the rematcher's iMessage UUID
            //      so the canonical originator signal is present.
            //
            //   2. **Random match.id let simultaneous rematches diverge.**
            //      If A taps Rematch and B taps Rematch in their own
            //      conversation pane at roughly the same time, two
            //      completely independent matches with different UUIDs
            //      were created — A would play in match X, B would play
            //      in match Y, and neither saw the other's progress
            //      because the bubbles addressed different matches. Now
            //      the rematch.id is DERIVED from prior.id via a
            //      deterministic hash, so concurrent rematches share the
            //      same id and `resolveIncomingMatch`'s progress
            //      comparison reconciles them (the second-received
            //      bubble overwrites the first if its progress is
            //      higher; ties accept incoming and the local state
            //      converges to the bubble that was sent last).
            //
            //   3. **Rematcher didn't play first** — `.createMatch`
            //      expands to the game UI and the originator plays one
            //      shot before the bubble is sent, so the bubble
            //      arrives at the opponent showing "your turn." Rematch
            //      used to skip this, dropping the rematcher back to
            //      the landing UI immediately with the bubble showing
            //      "originator's turn" (= the rematcher). That worked
            //      but split the flow between two paths; matching
            //      .createMatch eliminates an entire class of "who
            //      plays first" confusion.
            let myId = activeConversation?.localParticipantIdentifier.uuidString
                ?? UUID().uuidString
            let rematchId = UUID.deterministicRematchID(from: prior.id)
            let fresh = Match(
                id: rematchId,
                format: prior.format,
                player1: prior.player1,
                player2: prior.player2,
                // Age gate: a rematch is a NEW match, so a non-verified
                // rematcher cleanly substitutes Olympic targets even when
                // the prior match was 3D Animals.
                targetMode: ContentGate.sanitizedTargetMode(
                    prior.targetMode, isAdultVerified: AgeGateStore.isAdultVerified),
                iMessageOriginatorId: myId
            )
            IMessageMatchBridge.recordMatchProgress(fresh)
            // Same flow as .createMatch — expand to the in-bubble game,
            // play one shot, then send.
            requestPresentationStyle(.expanded)
            presentGameUI(for: fresh)
        }
    }

    // MARK: - Turn completion / cancellation

    private func completeTurn(with match: Match) {
        // Mark this match's progress as advanced so a future re-open of
        // the older bubble is detected as a regression.
        IMessageMatchBridge.recordMatchProgress(match)
        isPlayingTurn = false
        // Update local state to the new match so the landing card
        // immediately reflects the new score.
        currentMatch = match
        // Forces the landing UI to render the "Waiting for Challenger"
        // block regardless of what activeConversation.selectedMessage
        // looks like. Cleared on the next incoming bubble in didReceive.
        didJustSendTurn = true

        // Tear down the game UI and show the landing right away — the
        // post-shot screen the user sees should be the score card, not
        // a leftover SceneKit scene.
        presentLandingUI()

        // Hand the bubble to iMessage. The compact-request is fired
        // ASYNC + ALSO from the insert completion handler — whichever
        // arrives first wins. We can't lean only on the completion
        // because iMessage (especially in the simulator) sometimes
        // delays it for many seconds — that delay was the ~10 s
        // "Waiting for Challenger" stall before the drawer would
        // finally collapse. The async path collapses the drawer
        // immediately, and if iMessage rejects the early request the
        // completion path still wins later.
        sendMatch(match, caption: smartCaption(for: match)) { [weak self] _ in
            DispatchQueue.main.async {
                self?.requestPresentationStyle(.compact)
            }
        }
        DispatchQueue.main.async { [weak self] in
            self?.requestPresentationStyle(.compact)
        }
    }

    /// Compose a bubble summary line that matches the match's current
    /// state. Wise Flyer-style: bubbles read differently depending on
    /// whether play is mid-match or the game is over.
    ///
    /// Captions are seen by BOTH participants of the conversation, so
    /// the language is deliberately neutral — no "You won" / "Your
    /// turn", which would read backwards on the opposite end. Instead
    /// we use score-only summaries that both sides can interpret with
    /// the in-drawer landing UI doing the perspective flip.
    private func smartCaption(for match: Match) -> String {
        let s1 = match.score(for: .one)
        let s2 = match.score(for: .two)
        switch match.outcome {
        case .player1Won, .player2Won:
            return String(localized: "Ridgeshot · Final \(max(s1, s2)) – \(min(s1, s2))")
        case .tiedAwaitingShootOff:
            return String(localized: "Ridgeshot · Sudden death (tied at \(s1))")
        case .inProgress:
            return String(localized: "Ridgeshot · End \(match.endIndex + 1)/\(match.format.endsCount) · \(s1) – \(s2)")
        }
    }

    private func cancelTurn() {
        // User tapped the X in the in-bubble game. Drop the playing flag
        // first so willTransition(to: .compact) doesn't bounce us back.
        isPlayingTurn = false
        // Cancelling drops us back to whatever the conversation actually
        // looked like before we expanded — no just-sent forcing.
        didJustSendTurn = false
        DispatchQueue.main.async { [weak self] in
            self?.requestPresentationStyle(.compact)
            self?.presentLandingUI()
        }
    }

    // MARK: - Bubble compose / send

    private func sendMatch(_ match: Match, caption: String,
                           completion: ((Error?) -> Void)? = nil) {
        guard let conversation = activeConversation else {
            Self.stubLog.error("sendMatch: no active conversation — bubble not inserted")
            completion?(nil)
            return
        }
        let message = MSMessage(session: conversation.selectedMessage?.session ?? MSSession())
        message.summaryText = caption

        var components = URLComponents()
        components.queryItems = [URLQueryItem(name: payloadKey, value: encodeMatchToBase64(match))]
        message.url = components.url

        let layout = MSMessageTemplateLayout()
        layout.image = MessageImageBuilder.image(for: match)

        // Bubble layout captions are SHARED across both ends of the
        // conversation — there's no way to render them per-viewer.
        // Keep them neutral (winning score on the left, no "You" / your
        // opponent's name) so the same bubble reads correctly from both
        // perspectives. The in-drawer landing UI is where we do the
        // perspective flip.
        let s1 = match.score(for: .one)
        let s2 = match.score(for: .two)
        if match.isComplete {
            layout.caption = String(localized: "🏆 Ridgeshot · \(match.format.displayName)")
            switch match.outcome {
            case .player1Won, .player2Won:
                layout.subcaption = String(localized: "Final · \(max(s1, s2)) – \(min(s1, s2))")
            case .tiedAwaitingShootOff:
                layout.subcaption = String(localized: "Sudden death · tied at \(s1)")
            case .inProgress:
                layout.subcaption = ""
            }
            layout.trailingCaption = String(localized: "Final")
        } else {
            layout.caption = String(localized: "Ridgeshot · \(match.format.displayName)")
            layout.subcaption = "\(s1) — \(s2)"
            layout.trailingCaption = String(localized: "End \(match.endIndex + 1)/\(match.format.endsCount)")
        }
        message.layout = layout

        conversation.insert(message) { error in
            completion?(error)
        }
    }

    // MARK: - Serialization

    private func decodeMatchIfNeeded(from message: MSMessage?) {
        guard
            let url = message?.url,
            let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
            let item = components.queryItems?.first(where: { $0.name == payloadKey }),
            let encoded = item.value,
            let raw = MatchPayloadCodec.decode(encoded)
        else {
            currentMatch = nil
            return
        }
        // Validate against the locally-stored highest-progress snapshot.
        // If the incoming payload regressed (sender deleted bubbles to
        // replay), we silently snap to the cached newer state.
        currentMatch = IMessageMatchBridge.resolveIncomingMatch(raw)
    }

    private func encodeMatchToBase64(_ match: Match) -> String {
        MatchPayloadCodec.encode(match)
    }

    // MARK: - Screenshot stub

    /// Screenshot-stub diagnostics go to the unified log (print() from an
    /// extension is invisible to the capture rig).
    private static let stubLog = Logger(subsystem: "com.blainemiller.ridgeshot.messages", category: "ScreenshotStub")

    /// Apply the screenshot-mode stub if `ridgeshotIMessageScreenshotMode`
    /// is set in the extension's UserDefaults. Returns `true` when a stub
    /// was applied (caller should skip the normal landing-UI path).
    ///
    /// See `IMessageScreenshotStub` for the full set of supported modes
    /// and how the capture script wires them up.
    private func applyScreenshotStubIfNeeded(in conversation: MSConversation) -> Bool {
        guard let mode = IMessageScreenshotStub.current else { return false }
        switch mode {
        case .landingTakeTurn:
            // Frame 2 — landing UI with synthetic in-progress match so
            // "Take my turn" is the visible CTA.
            currentMatch = IMessageScreenshotStub.syntheticInProgressMatch()
            presentLandingUI()
            return true

        case .newChallenge:
            // Composer for a brand-new match — no synthetic match at all.
            currentMatch = nil
            presentLandingUI()
            return true

        case .expandedGameplay:
            // Frame 3 — open the in-bubble SceneKit game directly. The
            // InMessageGameView reads the same screenshot mode and auto-
            // triggers a draw so the sight + target are visible.
            requestPresentationStyle(.expanded)
            presentGameUI(for: IMessageScreenshotStub.syntheticInProgressMatch())
            return true

        case .inProgressBubble:
            // Frame 1 — drop a synthetic in-progress bubble into the
            // thread + collapse so the bubble is visible in the
            // conversation chrome. We ALSO present the landing UI so
            // the drawer isn't blank while iMessage processes the
            // compact transition — looked broken otherwise. Coordinate
            // the compact request through the insert completion so
            // iMessage finishes accepting the message before we ask it
            // to drop the drawer.
            let inProgress = IMessageScreenshotStub.syntheticInProgressMatch()
            currentMatch = inProgress
            didJustSendTurn = true
            presentLandingUI()
            sendMatch(inProgress,
                      caption: smartCaption(for: inProgress)) { [weak self] error in
                if let error {
                    Self.stubLog.error("stub inProgressBubble insert failed: \(String(describing: error), privacy: .public)")
                }
                DispatchQueue.main.async {
                    self?.requestPresentationStyle(.compact)
                }
            }
            return true

        case .gameOverBubble:
            // Frame 4 — drop a synthetic 🏆 game-over bubble into the
            // thread + collapse. sendMatch() reads match.isComplete and
            // builds the "MATCH COMPLETE" template layout automatically.
            // Landing UI is presented for the same "drawer isn't blank"
            // reason as inProgressBubble.
            let done = IMessageScreenshotStub.syntheticGameOverMatch()
            currentMatch = done
            didJustSendTurn = true
            presentLandingUI()
            sendMatch(done, caption: smartCaption(for: done)) { [weak self] error in
                if let error {
                    Self.stubLog.error("stub gameOverBubble insert failed: \(String(describing: error), privacy: .public)")
                }
                DispatchQueue.main.async {
                    self?.requestPresentationStyle(.compact)
                }
            }
            return true
        }
    }
}
