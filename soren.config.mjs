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
// `ui-iphone` / `ui-ipad` run the XCUITest suites (RidgeshotUITests scheme:
// the app's RidgeshotUITests + the iMessage UI via the test-only
// RidgeshotMessagesUIHost) through the DEBUG-only `-UITestMode` launch path.
//
// `root` defaults to this file's directory (the Ridgeshot repo).

// Persistent DerivedData per suite. NOT /tmp: it's wiped on every reboot,
// which turns the first post-reboot run into a full rebuild (and Soren's
// default is /tmp/soren-dd-<project>-<suite>). Outside iCloud, under the
// normal DerivedData root.
const DD = (suite) => `${process.env.HOME}/Library/Developer/Xcode/DerivedData/soren-ridgeshot-${suite}`;

export default {
  name: 'Ridgeshot',
  github: { repo: 'blaineam/Ridgeshot', workflow: 'pipeline.yml' },
  suites: {
    // Focused checks for the paywall change (.github/pipeline.json): purchases, restores, earlier buyers, the paywall.
    'wave-unit': {
      type: 'xcodebuild-test', project: 'Ridgeshot.xcodeproj', scheme: 'Ridgeshot',
      destination: 'platform=iOS Simulator,name=Wave iPhone', xcodegen: true, buildGroup: 'app',
      extraArgs: ['-only-testing:RidgeshotTests/PackBillingDisclosureTests', '-only-testing:RidgeshotTests/LifetimeCardTests', '-only-testing:RidgeshotTests/PackStoreTests', '-only-testing:RidgeshotTests/PlayerWonRegistryTests', '-only-testing:RidgeshotTests/PurchaseFlowTests', '-collect-test-diagnostics', 'never'],
      description: 'Purchases, restores, earlier buyers, plan registry',
    },
    'wave-ui-iphone': {
      type: 'xcodebuild-test', project: 'Ridgeshot.xcodeproj', scheme: 'RidgeshotUITests',
      destination: 'platform=iOS Simulator,name=Wave iPhone', xcodegen: true, buildGroup: 'ui',
      extraArgs: ['-only-testing:RidgeshotUITests/PackUITests', '-only-testing:RidgeshotUITests/ReviewShotUITests', '-collect-test-diagnostics', 'never'],
      description: 'Paywall on iPhone',
    },
    'wave-ui-ipad': {
      type: 'xcodebuild-test', project: 'Ridgeshot.xcodeproj', scheme: 'RidgeshotUITests',
      destination: 'platform=iOS Simulator,name=Wave iPad', xcodegen: true, buildGroup: 'ui',
      extraArgs: ['-only-testing:RidgeshotUITests/PackUITests', '-collect-test-diagnostics', 'never'],
      description: 'Paywall on iPad',
    },
    'wave-upgrade': { type: 'cmd', cmd: 'scripts/upgrade-check.sh', description: 'Opens over the data of the build before this change' },
    // Store screenshots through Hank (iPhone, English): Hank boots/queues the simulator, pins the status bar, and rejects
    // leaked status bars, unsettled frames and blank frames. Any failed frame fails the suite.
    screenshots: { type: 'cmd', cmd: 'Tools/capture_screenshots_hank.sh', env: { ONLY_LOCALES: 'en-US', CAP_DEVICES: 'iphone-6.9', CAP_LOCALES: '', HANK_SHOTS_OUT: 'soren-artifacts/hank-shots', KERN_SHOTS_OUT: 'soren-artifacts/hank-shots', SHOTS_DIR: 'soren-artifacts/hank-shots' }, description: 'Hank-driven iPhone store screenshots with capture guards', tags: ['screenshots'] },
    'screenshots-duo': { type: 'cmd', cmd: 'Tools/capture_duo_hank.sh', env: { CAP_LOCALES: '', HANK_SHOTS_OUT: 'soren-artifacts/hank-shots-duo', KERN_SHOTS_OUT: 'soren-artifacts/hank-shots-duo', HANK_DUO_OUT: 'soren-artifacts/hank-shots-duo' }, description: 'iPhone Duo cover + inner panels; Hank folds and unfolds the simulator', tags: ['duo'] },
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
      derivedDataPath: DD('ios'),
      description: 'iOS build gate (Ridgeshot scheme — also builds RidgeshotMessages)',
    },

    // ── App-layer unit tests (RidgeshotTests, hosted by the app). Covers the
    //    app shell AND Shared/ — the exact code the iMessage extension
    //    compiles in (MatchPayloadCodec, IMessageMatchBridge anti-tamper,
    //    AgeGateStore) — so no separate `messages` suite is needed; `ios`
    //    still compile-gates the extension itself. iPad shares the same
    //    universal binary and logic, so one iPhone destination covers it.
    // Run before app: a new simulator's first StoreKit test process cannot buy. Its own build folder, so the unit
    // suite's coverage report is not changed by it.
    'storekit-prime': {
      type: 'xcodebuild-test', project: 'Ridgeshot.xcodeproj', scheme: 'Ridgeshot',
      destination: `platform=iOS Simulator,name=iPhone 17 Pro,OS=${process.env.GITHUB_ACTIONS ? 'latest' : '27.0'}`, xcodegen: true,
      derivedDataPath: `${process.env.HOME}/Library/Developer/Xcode/DerivedData/soren-ridgeshot-prime`,
      extraArgs: ['-only-testing:RidgeshotTests/StoreKitPrimeTests', '-collect-test-diagnostics', 'never'],
      description: 'Opens the local StoreKit store once on a new simulator',
    },

    app: {
      type: 'xcodebuild-test',
      project: 'Ridgeshot.xcodeproj',
      scheme: 'Ridgeshot',
      platform: 'ios',
      // OS pinned: with the iOS 27.2 runtime installed, OS=latest (and a bare
      // name) resolve to that runtime, which has no "iPhone 17 Pro" device, so
      // xcodebuild exits 70 ("Unable to find a device") before any test runs.
      // 27.0 is the runtime that has the device (same pin Pinline uses).
      destination: `platform=iOS Simulator,name=iPhone 17 Pro,OS=${process.env.GITHUB_ACTIONS ? 'latest' : '27.0'}`,
      xcodegen: true,
      derivedDataPath: DD('app'),
      // xcodebuild otherwise runs `simctl diagnose` after the run, which
      // timed out at 600 s on a loaded host and made a 20 s suite take 10 min.
      extraArgs: ['-collect-test-diagnostics', 'never'],
      description: 'App + Shared/ unit tests (codec, anti-tamper, age gate, routing, Game Center seeding)',
      tags: ['regression'],
    },

    // ── XCUITests, iPhone. Every screen and key flow: menu pickers + age
    //    gate, Settings (units, toggles, trail picker, replay tutorial, the
    //    age-verification row via a stub requester), tutorial coachmarks,
    //    live shots (HUD, handoff, opponent replay, end summary, online
    //    waiting, iMessage return, deep links incl. the age-gated one),
    //    results (1v1 / sudden death / solo PB), signed-out Game Center
    //    lobby + leaderboard; plus the iMessage landing states and the
    //    in-bubble game through the test-only RidgeshotMessagesUIHost.
    //    The app runs in the DEBUG-only `-UITestMode` (wiped defaults, no
    //    Game Center, silent, sway-free rifle) — Release is untouched.
    //    Serial: UI tests share one simulator and SceneKit is heavy.
    'ui-iphone': {
      type: 'xcodebuild-test',
      project: 'Ridgeshot.xcodeproj',
      scheme: 'RidgeshotUITests',
      platform: 'ios',
      // OS pinned for the same reason as `app` above.
      destination: `platform=iOS Simulator,name=iPhone 17 Pro,OS=${process.env.GITHUB_ACTIONS ? 'latest' : '27.0'}`,
      xcodegen: true,
      derivedDataPath: DD('ui-iphone'),
      extraArgs: ['-collect-test-diagnostics', 'never', '-parallel-testing-enabled', 'NO'],
      description: 'XCUITest on iPhone: menu/settings/tutorial/gameplay/results/online fallbacks + iMessage landing & in-bubble game',
      tags: ['ui', 'regression'],
    },

    // ── Same suite on iPad (same universal binary), which also runs the
    //    iPadLayoutUITests (centred / width-capped columns, form sheet)
    //    that skip on iPhone.
    'ui-ipad': {
      type: 'xcodebuild-test',
      project: 'Ridgeshot.xcodeproj',
      scheme: 'RidgeshotUITests',
      platform: 'ios',
      destination: 'platform=iOS Simulator,name=iPad Pro 13-inch (M5),OS=latest',
      xcodegen: true,
      derivedDataPath: DD('ui-ipad'),
      extraArgs: ['-collect-test-diagnostics', 'never', '-parallel-testing-enabled', 'NO'],
      description: 'XCUITest on iPad: the iPhone suite + iPad layout checks',
      tags: ['ui', 'regression'],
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
  release: { requireGreen: ['core', 'coverage', 'ios', 'app', 'ui-iphone', 'ui-ipad', 'l10n'] },
};
