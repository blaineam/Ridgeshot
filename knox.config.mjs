// Knox 🦊 audit config for Ridgeshot — a long-range rifle marksmanship
// simulator for iPhone/iPad (SwiftUI + SceneKit). Resolved by
// `knox audit Ridgeshot`. This file lives WITH the repo so the audit surface
// travels with the code.
//
// WHAT RIDGESHOT ACTUALLY IS, and therefore what is worth auditing:
// A single-player-first ballistics game. There is NO backend of the developer's
// own: no accounts, no credentials, no API keys, no payment, no telemetry, no
// URLSession anywhere in the tree (grep confirms: zero URLSession, zero
// CryptoKit). Four play modes — solo, local pass-and-play, iMessage bubbles,
// and asynchronous Game Center 1v1 — give it exactly three seams that matter:
//
//   1. The iMessage extension (RidgeshotMessages), which decodes a Match
//      authored entirely by ANOTHER PERSON out of an MSMessage URL and then
//      runs the FULL SceneKit game inside the bubble. This is the crown jewel:
//      remotely-reachable parsing of hostile bytes in an extension process.
//   2. Game Center turn-based match data (same deserialisation problem, other
//      transport) plus the five live leaderboards a tampered local best could
//      be laundered into.
//   3. The Declared Age Range 18+ CONTENT GATE on the animal (hunting) targets.
//      This is a child-safety control, not just a feature flag — a bypass is a
//      real finding, and the gate is enforced across an App Group boundary
//      where only the main app may WRITE the verdict.
//
// This is a short threat model on purpose. Ridgeshot holds no keys and has no
// identity system; inflating the model would just produce noise.

export default {
  project: 'Ridgeshot',
  root: '.',

  scope: [
    // ── The untrusted-input boundary. A peer-authored MSMessage URL is
    //    base64 → LZFSE-decompressed → JSONDecoded into a `Match`, then
    //    rendered and PLAYED inside the extension process.
    'Shared/MatchPayloadCodec.swift',
    'Shared/IMessageMatchBridge.swift',
    'Shared/InMessageGameView.swift',
    'RidgeshotMessages',              // MessagesViewController + landing + image builder

    // ── Opponent-authored match/turn state and the deterministic range
    //    generation that makes a 1v1 fair. Hostile values here reach array
    //    subscripts, SceneKit transforms, and the physics integrator.
    'RidgeshotCore/Sources/RidgeshotCore/Models/Match.swift',
    'RidgeshotCore/Sources/RidgeshotCore/Models/Shot.swift',
    'RidgeshotCore/Sources/RidgeshotCore/Models/DeterministicRange.swift',
    'RidgeshotCore/Sources/RidgeshotCore/Game/MatchEngine.swift',
    'RidgeshotCore/Sources/RidgeshotCore/Multiplayer/ScenePhaseGate.swift',

    // ── The child-safety control: Declared Age Range → cached verdict →
    //    animal-target availability, in BOTH the app and the extension.
    'RidgeshotCore/Sources/RidgeshotCore/Models/ContentGate.swift',
    'Shared/AgeGateStore.swift',

    // ── Score integrity: what a peer or a local tamperer can move, and what
    //    gets submitted to the five live Game Center leaderboards.
    'RidgeshotCore/Sources/RidgeshotCore/Models/Scoring.swift',
    'RidgeshotCore/Sources/RidgeshotCore/Models/SoloLeaderboard.swift',
    'RidgeshotCore/Sources/RidgeshotCore/Models/SoloPersonalBests.swift',

    // ── The App Group shared by app + extension, and the entitlements that
    //    grant it. Check the extension isn't granted more than it needs and
    //    can't write state the app treats as authoritative.
    'Shared/SharedDefaults.swift',
    'Ridgeshot/Ridgeshot.entitlements',
    'RidgeshotMessages/RidgeshotMessages.entitlements',
  ],

  focusAreas: [
    'input-validation',   // peer payload → decoder → match model → SceneKit
    'deserialization',
    'business-logic',     // turn/score/age-gate integrity vs. a hostile peer
    'platform',           // App Group, extension sandbox, entitlements
    'privacy',            // no telemetry, no PII, no network — verify that holds
  ],

  threatModel: `
    Ridgeshot is an offline marksmanship simulator with peer-to-peer multiplayer
    and NO server of its own. There are no accounts, credentials, keys, payment
    data, or network endpoints under the developer's control (the source tree
    contains no URLSession and no CryptoKit). Keep the audit inside the surfaces
    that actually exist; findings that presuppose a backend do not apply.

    Attacker capabilities:
      - A MALICIOUS iMESSAGE CORRESPONDENT — the crown-jewel surface, and worse
        here than in a typical bubble game because RidgeshotMessages hosts the
        ENTIRE SceneKit game inline: the attacker's payload doesn't just get
        parsed, it gets turned into a live 3D scene inside the extension
        process. The attacker controls the whole MSMessage URL. Concretely:
          * MatchPayloadCodec accepts either a "z."-prefixed LZFSE+base64 blob
            or a bare legacy raw-JSON base64 blob, and falls back from one to
            the other. Is the DECOMPRESSED size bounded before allocation, or
            can a small bubble expand into an extension jetsam / OOM? (An
            iMessage extension has a much smaller memory budget than an app.)
          * The decoded Match carries per-shot station / wind / scene / aim /
            hit metadata for up to 60 Shot records. Are counts, indices, and
            enum-ish fields validated before they index arrays, select a scene,
            or drive SceneKit node construction? Are NaN/Inf floats rejected
            before they reach BulletPhysics, SwayCalculator, or a SCNVector3
            transform?
          * Does a failed or partial decode fail CLOSED (no match) rather than
            into a half-built Match the UI then plays?
        Note there is deliberately NO integrity check on this payload (see
        accepted risks) — so "unauthenticated" is not the finding; "crashes,
        exhausts memory, corrupts shared state, or escapes the current match"
        is.
      - A MALICIOUS GAME CENTER OPPONENT sending crafted GKTurnBasedMatch data:
        the same deserialisation problem, plus turn integrity — can the opponent
        replay or skip turns, resurrect a finished match, or drive the local
        client into submitting a score it did not earn.
      - A LOCAL TAMPERER with an unlocked device editing App Group
        UserDefaults: personal bests, solo leaderboard entries, gameplay
        preferences, and — most importantly — the CACHED AGE-GATE VERDICT.
      - A CHILD USER (or an adult acting on their behalf) trying to reach the
        animal/hunting targets without an 18+ determination. AgeGateStore is
        explicitly a read-only consumer in the extension and writable only by
        the main app; verify that actually holds, that "undetermined" and
        "request failed" both fail CLOSED to not-adult, and that the
        screenshot/demo overrides (\`ridgeshotAgeGateOverride\`,
        \`ridgeshotScreenshotRoute\`, \`ridgeshotIMessageScreenshotMode\` — which
        default the gate to ADULT) cannot be set by anything but the local
        capture scripts in a release build.
      - NOT in scope: a Ridgeshot server (there is none), a network MITM (the
        app makes no requests of its own), and Apple's Game Center / iMessage
        infrastructure itself.

    Trust boundaries:
      - The RidgeshotMessages extension process ↔ the sender's MSMessage URL.
        Hostile until validated.
      - App ↔ extension via the "group.com.blainemiller.ridgeshot" UserDefaults
        suite (SharedDefaults / IMessageMatchBridge / AgeGateStore). Both sides
        write; consider what the extension can do to the app through it, and
        note SharedDefaults.resolved silently FALLS BACK to UserDefaults.standard
        when the App Group isn't entitled — reason about what that means for the
        age gate and the pending-turn handoff.
      - App ↔ Game Center (opponent-authored match data, five live leaderboards).

    Crown jewels (deliberately modest — this is a game):
      - Availability + memory safety of the iMessage extension when parsing and
        RENDERING a hostile bubble. A crash or OOM there is remotely triggerable
        by anyone who can message the user.
      - Integrity of the age/content gate on animal targets — a child-safety
        control, and the one place where a bypass has consequences outside the
        game.
      - Integrity of anything submitted to the live Game Center leaderboards.
      - The absence of data exfiltration: the app makes no network requests of
        its own and must keep it that way.
  `,

  acceptedRisks: [
    { id: 'accepted.no-payload-authentication', note: 'The iMessage match payload rides in the MSMessage URL as plain base64 / LZFSE+base64 with no signature, HMAC, or encryption, and IMessageMatchBridge uses a lightweight folding hash (explicitly not CryptoKit) purely as a change/identity marker, NOT as an integrity check. This is by design: iMessage already encrypts transport, the content is game state, and there is no key infrastructure. Do NOT flag "match state is unauthenticated" or "non-cryptographic hash used" on its own. DO flag where a crafted payload can crash, exhaust memory, corrupt App Group state, bypass the age gate, or influence a Game Center submission.' },
    { id: 'accepted.legacy-raw-json-fallback', note: 'MatchPayloadCodec.decode intentionally falls through to a plain raw-JSON base64 path when the "z." marker is absent or decompression fails, so in-progress conversations from before the codec landed keep working. The compatibility fallback itself is accepted; flag it only if the fallback path skips validation that the compressed path performs, or if the fallthrough is reachable in a way that turns a decompression failure into an unbounded retry.' },
    { id: 'accepted.opponent-can-cheat-own-score', note: 'With no authoritative server, a peer can misreport their own progress in an iMessage or Game Center match; adding a server is out of scope. Report integrity findings only where a peer influences the LOCAL player\'s state, persisted personal bests, the age gate, or a leaderboard submission.' },
    { id: 'accepted.local-defaults-not-tamper-proof', note: 'Personal bests, solo leaderboard entries, and gameplay preferences live in App Group UserDefaults and are not tamper-proof against the device owner. Self-cheating locally is accepted; laundering a tampered local value into a Game Center leaderboard is NOT, and the cached AGE-GATE verdict is explicitly NOT covered by this acceptance — treat a locally-forgeable adult verdict as a real finding.' },
    { id: 'accepted.no-backend-no-network', note: 'Ridgeshot ships no server, no accounts, no telemetry, and makes no network requests of its own. Findings presupposing a backend, session management, TLS configuration, or auth do not apply. If you find code that DOES send data off-device outside Game Center / iMessage, flag it loudly — that would contradict the app\'s stated behaviour.' },
    { id: 'accepted.screenshot-demo-overrides', note: 'AgeGateStore and the app router honour launch-argument overrides (ridgeshotAgeGateOverride, ridgeshotScreenshotRoute, ridgeshotIMessageScreenshotMode) so the App Store capture scripts can pin state without touching real device state. Their EXISTENCE is accepted. Flag them only if a release build can have them set by something other than a local debugger/simctl launch argument — e.g. if they were reachable from a URL, a pasteboard, an App Group write by the extension, or a peer-supplied payload.' },
  ],

  contextDocs: ['README.md'],
};
