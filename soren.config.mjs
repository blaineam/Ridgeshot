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
// `xcodebuild -list -project Ridgeshot.xcodeproj` reports exactly two targets —
// `Ridgeshot` (the SwiftUI/SceneKit app) and `RidgeshotMessages` (the iMessage
// extension). There is NO XCTest target anywhere in the Xcode project. Every
// testable thing — ballistics, wind, scoring, match/turn state, the solo
// leaderboard, the age/content gate, the scene-phase multiplayer gate — lives
// in the `RidgeshotCore` SPM package, which has a real 69-test suite. So the
// primary gate is the package, and the app + extension get a COMPILE gate.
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
    //    ScenePhaseGate (multiplayer). 69 XCTest cases, no UI, no simulator —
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
    //    coverage drops below MIN_COVERAGE (79% as of 2026-06-11). It is the
    //    same gate .local-ci.conf runs as PREBUILD_CMD before every archive, so
    //    wiring it here means `soren run Ridgeshot` and the release pipeline
    //    agree. Yes, it re-executes `core`'s tests — at ~0.1s a run that is a
    //    non-issue, and the ratchet is worth its own red/green.
    coverage: {
      type: 'cmd',
      cmd: './scripts/coverage-check.sh',
      description: 'RidgeshotCore coverage ratchet (fails under MIN_COVERAGE=79)',
    },

    // ── iOS: a BUILD gate, not a test gate — deliberately.
    //    The `Ridgeshot` scheme has no testable in its test action because the
    //    project has no XCTest target (see the header note). Running
    //    `xcodebuild test` here would fail with "scheme is not configured for
    //    the test action", so `action: 'build'` is the honest gate: the SwiftUI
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
  },

  // `soren migrate Ridgeshot` — the core suite carries the regression cases
  // (payload/turn/leaderboard invariants) that must survive a version bump.
  migration: ['core'],

  // Suites whose green is the release gate.
  release: { requireGreen: ['core', 'coverage', 'ios'] },
};
