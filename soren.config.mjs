// soren.config.mjs — QA suites for Ridgeshot.
//
// Run locally:   node ../_shared/soren/soren.mjs run Ridgeshot
//                node ../_shared/soren/soren.mjs run Ridgeshot core
//                node ../_shared/soren/soren.mjs doctor Ridgeshot
//
// Soren (🦉, the QA counterpart to Rocket) lives in _shared/soren and is
// pluggable per project via this file. See _shared/soren/docs/config.md.
//
// SHAPE OF THIS REPO, and why the suites look the way they do:
// The Xcode project has three targets — `Ridgeshot` (the SwiftUI/SceneKit
// app), `RidgeshotMessages` (the iMessage extension) and `RidgeshotTests`
// (hosted XCTest bundle, added 2026-10-04). Pure domain logic — ballistics,
// wind, scoring, match/turn state, the solo leaderboard, the age/content
// gate, the scene-phase multiplayer gate — lives in the `RidgeshotCore` SPM
// package (`core`, 108 tests). Everything that lives in the app layer or in
// Shared/ (compiled into BOTH the app and the extension) — the iMessage
// payload codec, the anti-tamper bridge, the age-gate service/store,
// GameSession routing + deep links, Game Center seeding — is covered by
// `app` (RidgeshotTests, 90 tests on an iPhone simulator).
//
// `root` defaults to this file's directory (the Ridgeshot repo).
export default {
  name: 'Ridgeshot',
  suites: {
    // ── THE primary gate. RidgeshotCore is the pure-Swift domain package:
    //    BulletPhysics (continuous parabolic drop, 800 m/s MV, 200 yd zero),
    //    WindModel/Wind, SwayCalculator, ShotEngine + ShotState, MatchEngine,
    //    Scoring, DeterministicRange, SoloLeaderboard + SoloPersonalBests,
    //    ContentGate (the Declared-Age-Range 18+ gate on animal targets), and
    //    ScenePhaseGate (multiplayer). 108 XCTest cases, no UI, no simulator —
    //    runs on the macOS host toolchain in ~0.1s.
    //
    //    Soren has no `swift` runner type, so this rides `cmd`: `swift test`
    //    exits non-zero on failure, which is the signal `cmd` reads.
    core: {
      type: 'cmd',
      cmd: 'swift',
      args: ['test'],
      cwd: 'RidgeshotCore',
      description: 'RidgeshotCore package tests (ballistics/wind/scoring/match/age-gate)',
      tags: ['regression'],
    },

    // ── The coverage RATCHET, and a genuinely separate gate from `core`.
    //    scripts/coverage-check.sh re-runs the same suite with
    //    `--enable-code-coverage` and FAILS if Sources/RidgeshotCore line
    //    coverage drops below MIN_COVERAGE (87% as of 2026-10-04). It is the
    //    same gate .local-ci.conf runs as PREBUILD_CMD before every archive, so
    //    wiring it here means `soren run Ridgeshot` and the release pipeline
    //    agree. Yes, it re-executes `core`'s tests — at ~0.1s a run that is a
    //    non-issue, and the ratchet is worth its own red/green.
    coverage: {
      type: 'cmd',
      cmd: './scripts/coverage-check.sh',
      description: 'RidgeshotCore coverage ratchet (fails under MIN_COVERAGE=87)',
    },

    // ── iOS: a BUILD gate, not a test gate — deliberately.
    //    Unit tests run in `app`; this suite stays a fast compile gate on a
    //    GENERIC destination (no booted device) so a build break is reported
    //    separately from a test failure: the SwiftUI
    //    shell + SceneKit scene code still compiles under
    //    SWIFT_TREAT_WARNINGS_AS_ERRORS=YES. Same pattern Haven uses for the
    //    HavenMac scheme and Tri-Add uses for TriAddWatch.
    //
    //    This transitively builds RidgeshotMessages too: project.yml declares
    //    the extension as a dependency of the app target, so the iMessage
    //    extension (which embeds the full SceneKit game) is covered by this one
    //    gate — no separate `messages` suite needed.
    //
    //    GENERIC destination: a build gate needs no booted device, and it keeps
    //    this config free of machine-specific simulator names.
    //
    //    Signing: unsigned is correct here. Nothing is EXECUTED, so the App
    //    Group / Game Center entitlements never need to resolve.
    ios: {
      type: 'xcodebuild-test',
      action: 'build',
      project: 'Ridgeshot.xcodeproj',
      scheme: 'Ridgeshot',
      destination: 'generic/platform=iOS Simulator',
      description: 'iOS build gate (Ridgeshot scheme — also builds RidgeshotMessages)',
    },

    // ── App-layer unit tests (RidgeshotTests, hosted by the app). Covers the
    //    app shell AND Shared/ — the exact code the iMessage extension
    //    compiles in (MatchPayloadCodec, IMessageMatchBridge anti-tamper,
    //    AgeGateStore) — so no separate `messages` suite is needed; `ios`
    //    still compile-gates the extension itself. iPad shares the same
    //    universal binary and logic, so one iPhone destination covers it.
    app: {
      type: 'xcodebuild-test',
      project: 'Ridgeshot.xcodeproj',
      scheme: 'Ridgeshot',
      platform: 'ios',
      destination: 'platform=iOS Simulator,name=iPhone 17 Pro',
      xcodegen: true,
      derivedDataPath: '/tmp/soren-dd-ridgeshot-app',
      // xcodebuild otherwise runs `simctl diagnose` after the run, which
      // timed out at 600 s on a loaded host and made a 20 s suite take 10 min.
      extraArgs: ['-collect-test-diagnostics', 'never'],
      description: 'App + Shared/ unit tests (codec, anti-tamper, age gate, routing, Game Center seeding)',
      tags: ['regression'],
    },

    // ── Localization gate: every key in the app, extension and
    //    RidgeshotCore String Catalogs translated into all 8 shipped
    //    languages with matching format specifiers, and no plain literal in
    //    a target's sources missing from its catalog (the 1.3.3 regression).
    //    Pure python, no build.
    l10n: {
      type: 'cmd',
      cmd: './scripts/l10n-check.sh',
      description: 'String Catalog completeness + specifier consistency (9 languages)',
    },
  },

  // `soren migrate Ridgeshot` — the core suite carries the regression cases
  // (payload/turn/leaderboard invariants) that must survive a version bump.
  migration: ['core', 'app'],

  // Suites whose green is the release gate.
  release: { requireGreen: ['core', 'coverage', 'ios', 'app', 'l10n'] },
};
