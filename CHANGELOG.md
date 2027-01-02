# Changelog

All notable changes to Ridgeshot will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## Unreleased

### Fixed
- A plan bought in another app now shows here with iCloud off, and one bought here shows there: the shared
  plan is read from and saved to both places it has been kept.

### Security
- The app ships Apple's privacy manifest.
- Refunded plans and packs are recognised, and purchases are checked more strictly.
- Purchases count only from the App Store this copy came from.
- Locked 3D animal targets can no longer be played through a received match.

### Changed
- Cleaner pictures on the plans screen.
- The gem that opens plans and packs now shows on every screen, and the note about optional paid features is translated again.
- **Packs and plans is one tap from the main screen.** Once you own something it becomes a small quiet icon in the same place.
- **The plans screen no longer waits forever** when the App Store does not answer: after a moment it says so and offers **Try again**, Restore stays usable, and prices are asked for before anything else.
- **A new screen for packs and plans**, drawn with the game's own pictures: the packs, the free pick, and Player Won or Ultimate with the price, terms, Restore and legal links always in view. The plans are offered by themselves after the first finished game, never over a result.
- **A Player Won or Ultimate plan bought in another of the apps now follows you** to your other devices through your own iCloud.

### Fixed
- Paywall support note no longer says "in his spare time" (matches the shared wording); the sellable-product tests count the Ultimate Lifetime id.

Ultimate Lifetime now has its own card in the pack sheet: one payment, no subscription, every app and game, with the price straight from the store. The card stays hidden until the store returns the product, and a Redeem offer code button opens Apple's own sheet for gifted codes. It no longer sits as a plain button above the subscription note.

## [1.4.0] - 2026-12-11

Ridgeshot is now free to download. Optional one-time packs and the optional Player Won subscription are new; everything that existed before stays free.

### Added

- **Optional packs (one-time, $1.99 each).** Ridgeshot stays fully playable for
  free: every mode, scene, target, tracer colour and leaderboard it has today is
  still free. Six optional, non-consumable packs add looks and curated ranges:
  **Rifle Stocks** (five stock finishes) and **Tracers** (five more tracer
  colours), plus the ranges **Distance Ladder**, **Crosswind Course**, **Steel
  Run** and **Nightfall**. Nothing is consumable; no timers, ads or pay-to-win.
- **One free pick.** Every player may keep any one pack for free, chosen once,
  stored in the keychain and iCloud, never changed.
- **Player Won.** A Player Won subscription (shared `MillerSuite`) unlocks every
  pack while it is active. Every paywall carries the optional-support note in
  all nine languages.
- Pack ranges are fixed curated courses that travel with the match. Joining a
  friend's match is never gated, and pack-range rounds keep a local best per
  range instead of posting to Game Center.
- Tests: pure pack logic in `RidgeshotCore` (`PackTests`), `PackStoreTests` and
  range/gear selection tests, `PackUITests`; see `docs/PACKS.md`.

- **Play with friends (invite by link).** A new main-menu entry hosts a turn-based
  match a friend joins from a link or QR code — on another iPhone/iPad or in any
  web browser (Android included, no install). Matches run over the free Tether
  relay (`TetherKit` Swift package, local path `../Tether/swift/TetherKit`) and
  reuse the normal 3D match UI. Game Center and iMessage matches are untouched.
  - Fair play without a server: cross-play shots run on a pure fixed-step shot
    simulation (`RidgeshotCore/ShotSim`, bit-identical to the Rust
    `shooter-core` the web page runs). Each shot is sent with its recorded input
    script; the opponent re-simulates it and ignores anything that doesn't match.
  - A dropped opponent or connection shows a clear banner; the rest of the app
    stays fully offline-capable (the entry shows an offline screen with no network).
  - Localized in all nine languages.
  - Tests: golden vectors replayed bit-for-bit against the Rust core
    (`ShotSimGoldenTests`), the deterministic engine mode, the wire format and the
    shot-verification guards (`CrossPlayTests`).

## [1.3.8] - 2026-12-09

### Security

- Hardened decoding of hostile match data (iMessage bubble, `ridgeshot://` link, Game Center
  match data, cross-play relay). A crafted payload could crash the app (integer overflow or
  out-of-range index from `endIndex`/`shotIndex`, `Int()` of a huge or NaN double in a cross-play
  shot script) or hang it (a shot script with a giant tick count). `Match` decode now range-checks
  indices, shot counts, scores and geometry and bounds string lengths; shot-script wire decoding and
  replay are bounded; payload size is capped before base64/LZFSE work. Opponent-forged scores can no
  longer exceed legal ranges before reaching leaderboard submission.
- Closed an age-gate bypass in hostile match data: a payload marked Olympic/Steel/Bottle could carry
  a recorded opponent shot at an animal target, and the opponent-shot replay swaps the scene to that
  shot's station, so a non-verified user could be shown 3D animal targets. `Match` decode now rejects
  animal-target shots in a non-animal match. Shot wind speed/heading is also range-checked (a forged
  1e308 wind fed the replay trajectory and SceneKit).

## [1.3.7]

## [1.3.6] - 2026-11-06

No more crash when the audio output changes while Ridgeshot is in the background.

### Fixed

- **Crash on an audio configuration change with no output hardware.**
  An App Store crash report for 1.3.5 (iPad, iOS 27.0.1, app in the background). When the audio engine's
  configuration changed while the app was backgrounded or mid route change
  (headphones, AirPlay, a display with audio), the output node reported a
  0 Hz / 0-channel format and the SFX player pool was reconnected with it —
  `AVAudioEngine.connect` raises an uncatchable
  `IsFormatSampleRateAndChannelCountValid` exception on such a format, so the
  app aborted. The SFX pool, the procedural music player and the iMessage SFX
  pool now check the format first (`AVAudioFormat.isUsableForConnection`),
  leave the audio graph alone while it is unusable, and rebuild on the next
  sound or the next foreground. Covered by `AudioManagerTests`.

- **Sound effects going silent after the audio output's sample rate changed.**
  The pre-synthesised SFX buffers stayed at the launch-time rate, so after a
  route change to a different rate every cached buffer failed the player's
  format check and was dropped. The cache is now re-synthesised whenever the
  pool reconnects at a new rate (the iMessage SFX pool too). Covered by
  `AudioManagerTests`.

## [1.3.5] - 2026-10-23

Faster loading and no more freeze when a round ends.

### Fixed

- **Round-end freeze (5–15 s) when the 3D range is torn down.** The scene was
  handed to a background queue to free, but `uiView.scene = nil` and the
  SCNView's own dealloc still released the renderer's per-node resources
  synchronously on the main thread. The finished view and scene are now parked,
  rendering is paused, and the node tree is removed leaf-first in ~3 ms
  slices per frame (`SceneGraveyard`), so the results screen stays responsive.
  Teardown time and worst slice are logged under the `SceneGraveyard` category.

- **Slow scope-in and slow "shoot again" load.** Every tree was built from
  hundreds of individual leaf-card nodes, each with its own geometry and
  material — tens of thousands of nodes per scene. That made the scenery build
  hog the main thread (taps on the sight "jumped" seconds later), the rematch
  load slow, and the round-end teardown expensive. Trees, bushes and desert
  plants are now built as a few pooled variants, each merged into a single
  mesh, and placed as clones that share that geometry. Covered by
  `TreeMakerTests`.

## [1.3.4] - 2026-10-14

Optimized for iPhone Duo.

### Added

- **Optimized for iPhone Duo.** Wide-canvas layouts for the opened Duo and
  iPad landscape, plus iPhone Duo App Store screenshots in all nine listing
  languages.

### Fixed

- **Close button crowding the score card in-game.** The X in the top-left
  overlapped the "You" score chip on the gameplay HUD (most visible on the
  iPhone Duo opened panel). The HUD top row now leaves room for the button
  plus a 12pt gap on every layout; the trailing inset is unchanged so controls
  stay clear of the Duo status column.
- **Close button clipped by the rounded screen corner.** On wide canvases
  (iPhone Duo panels, iPad) the X now sits 28pt in / 24pt down instead of
  12 / 4, so it is fully inside the visible screen.
- **Main menu is no longer a scrolling single column on wide canvases.** When
  the view is at least 1.25x wider than tall, 600pt+ wide and 400pt+ tall
  (iPhone Duo opened, iPad landscape) the title, tagline and target/format
  pickers sit on the left and the play buttons on the right. Phones, portrait
  and the folded Duo cover keep the stacked layout.

## [1.3.3] — 2026-09-23

### Fixed

- **Untranslated interface in every non-English language.** Strings held as
  plain `String` never reached the String Catalogs, so the main menu
  buttons, tutorial cards, wind readout (CALM / LEFT / RIGHT / HEAD / TAIL),
  shot-stage prompts ("Press and hold to aim", "Holding • 3.7s"), MISS popups,
  results headlines ("You won!"), player names ("You" / "Challenger"),
  trail-colour and unit names, the Game Center sign-in error, and the
  iMessage buttons and bubble prompt all showed English. They are now
  `String(localized:)` / `LocalizedStringKey` with translations for all
  eight languages (69 new catalog entries across the app, the iMessage
  extension and RidgeshotCore).
- Translation slips: the Japanese "Choose a format" header contained a
  Russian word; the "Clear" weather label read "erase" in French, Italian,
  Japanese and Korean.
- iOS 27 SDK: the age-check error mapping no longer relies on an
  exhaustive `switch` over `AgeRangeService.Error` (new cases fall back to
  the generic "didn't finish" message), clearing a compiler warning.

### Changed

- App Store screenshots re-captured in all nine listing languages for
  iPhone, iPad and — new — the iMessage app on both, with the device's
  system language set per locale. The old localized scope shots had been
  taken after the shot fired; screenshot mode now holds the scope picture.
- New capture rig `Tools/capture_screenshots.sh` + `Tools/iMessageHarness`
  replace `scripts/capture-appstore-previews.sh`. The iMessage screenshot
  stub gains a `new-challenge` mode and a daytime range seed for the
  gameplay frame.

## [1.3.2] — 2026-09-01

Maintenance release: refreshed, fully localized App Store screenshots across all eight additional languages, and small under-the-hood refinements.

## [1.2.0] — Unreleased

### Added (build 54)

- **Solo Game Center leaderboard.** One universal public board,
  `ridgeshot.solo.bestRound` ("Solo Best Round", best full-round total,
  INTEGER/DESC) — created in App Store Connect via `rocket gc` from the
  new `AppStore/gamecenter.json` (which now mirrors all five live boards
  too). On finishing a solo round signed into Game Center, the round
  total submits automatically; the solo results screen gains a "View
  Leaderboard" button (`GKAccessPoint.trigger(leaderboardID:)` on
  iOS 18+, classic GC view controller fallback on iOS 17). Deliberately
  ONE board, not per-target-mode: a mode-specific public board would
  advertise the age-gated 3D-Animals content. Scale rule: only modes on
  the universal 10-points-per-shot scale post — Olympic (0–10) and Steel
  Plates ({0,8,9,10}) submit; 3D Animals (IBO 11-point) and Bottle Blast
  (15-point bottles) never post — they'd outscale 10-point rounds — and
  keep their local personal bests instead. Gating + score mapping live in
  `RidgeshotCore.SoloLeaderboard` with hermetic tests (auth gating via
  mock submitter, board-id constant, full-round score mapping); local
  `SoloPersonalBests`, the per-shot boards, and the solo-free
  `season.score` policy are unchanged.

### Fixed (build 53)

- **Age verification failed on device — missing Declared Age Range
  entitlement.** Build 52's Settings → "Age Verification" row (and the
  blocked-incoming-match "Verify Age" flow) failed on real iPhones (the
  same QA fail as Pinline build 17): the app never declared
  `com.apple.developer.declared-age-range`, so
  `AgeRangeService.requestAgeRange` threw at runtime and the failure was
  silently swallowed as "not adult" — no sheet, no error, nothing
  unlocked. The entitlement is now declared (and the matching capability
  enabled on the App ID so signing embeds it). The iMessage extension
  intentionally does NOT carry it: it never calls the API, it only reads
  the cached verdict via the App Group store.
- **Verification failures are no longer silent or cached.** A failed
  request previously persisted `notAdult` — indistinguishable from a
  real under-18 determination. Failures now (a) persist nothing, so a
  transient/config error can't wedge the gate, and (b) surface an
  actionable alert that distinguishes: app-config error (missing
  entitlement → "update the app / contact support"), "your Apple
  Account has no age range to share yet" (with the Settings ›
  Personal Information › Age Range for Apps path), user declined,
  sub-18 bracket, and OS-too-old. The raw `AgeRangeService.Error` is
  logged via os.Logger (subsystem = bundle id, category `AgeGate`) for
  diagnostics. New outcome→status and feedback-copy policy mappings live
  in RidgeshotCore with unit tests.

### Added (build 52)

- **Solo round.** New main-menu mode: a single-player round with the same
  three formats and deterministic station rotation as a match — no opponent,
  no networking. Single-chip HUD, solo end summaries, and a results screen
  with a local personal best per format + target mode ("NEW PERSONAL BEST"
  badge / "Personal best: N" line) and a "Shoot again" loop. The per-shot
  Game Center boards (longest shot, ten-ring count) and the accuracy board
  still accrue from solo play; solo totals are deliberately NOT submitted
  to the season-score board (a full solo round isn't comparable to
  threshold-capped 1v1 totals) nor to the online-only wins board.

### Changed (build 52)

- **Age-gated content is now hidden entirely — no locked menu items.**
  The locked "3D Animals" chip is gone from the target picker: non-verified
  users see no trace of animal modes on any surface (Olympic, Steel Plates,
  and Bottle Blast are unaffected). The one-time Declared Age Range check
  moved to a Settings → "Age Verification" row (visible only while
  verification is possible on iOS 26.2+; it disappears once verified, and
  3D Animals then simply appears in the pickers). All enforcement is
  unchanged: decode-time gating, rematch sanitising, per-mode Game Center
  auto-match pools, and the iMessage decline flow.

### Fixed (build 52)

- **Background crash during the opponent-turn replay** (reported in QA on
  this app). A Game Center turn event arriving while the app was
  backgrounded started the opponent's replay immediately — SceneKit
  transactions and SFX from a non-active app, which iOS terminates for
  background GPU access (the reported "a game sound played from the
  background, then it crashed"). Turn events now funnel through a
  scene-phase gate (`ScenePhaseGate` in RidgeshotCore, unit-tested):
  queued while inactive, replayed in arrival order on the next
  activation. Belt-and-braces: the SCNView render loop + scene pause on
  didEnterBackground and resume on foreground, and the audio engine
  suppresses SFX / defers ambient-music starts while the app isn't
  active.

### Internal

- **Coverage ratchet**: `scripts/coverage-check.sh` runs the hermetic
  RidgeshotCore suite with code coverage and fails below `MIN_COVERAGE`
  (76% of package Sources lines; the SwiftUI/SceneKit app shell is
  explicitly out of scope — see the script header). Wired into the local
  archive pipeline via `PREBUILD_CMD` in `.local-ci.conf`. Raise the
  ratchet as coverage grows; never lower it.
- **ShotEngine/SwayCalculator tests**: 5 hermetic tests for the live shot
  loop (distance-scaled sway anchor band, clamp/finiteness through
  overhold, raise-state machine, full raise→fire cycle) — RidgeshotCore
  Sources coverage rose from 51% to 77%.

### Added

- **Age-gated 3D animal targets (Declared Age Range).** The hunting-style
  3D targets (Whitetail Deer, Bull Elk, Wild Turkey, Wild Boar) now require
  a one-time verified 18+ age bracket via Apple's Declared Age Range API
  (iOS 26.2+). Without verification — any under-18 bracket, declined
  sharing, or an OS older than 26.2 — the 3D Animals mode is removed
  everywhere: the main-menu target picker, the iMessage composer, new-match
  seeding (pass-and-play / Game Center / iMessage), Game Center auto-match
  (now split into per-mode `playerGroup` pools), and incoming matches.
  Olympic, Steel Plates, and Bottle Blast are inanimate and unaffected.
  An incoming animal-targets challenge that can't be played is declined
  with a clear message (with an inline verify option on iOS 26.2+) —
  targets can't be silently substituted because both clients derive
  identical stations from the shared seed + mode. The system age sheet
  runs from the Settings "Age Verification" row (see build 52 above); the
  verdict is cached per Apple's guidance in the App Group so the iMessage
  extension follows the same gate. Screenshot/demo runs pin the gate via
  `-ridgeshotAgeGateOverride adult|minor`.

### Notes

- **PermissionKit:** not adopted. Ridgeshot has no custom communication
  surface — online matchmaking uses Apple's `GKTurnBasedMatchmakerViewController`
  / turn-based auto-match (system UI that already honours Screen Time
  communication limits for child accounts), and iMessage matches ride the
  user's existing Messages conversations. There is no in-app chat, custom
  invite, or contact-discovery flow to route through PermissionKit.
- **Liquid Glass:** no `UIDesignRequiresCompatibility` opt-out present;
  the app already builds against the 26 SDK without compatibility flags.

## [1.1.0] — 2026-06-10

### Added

- **iPad landscape support.** The iPad build now supports all four
  orientations (`UISupportedInterfaceOrientations~ipad`); previously iPad was
  locked to portrait like iPhone. The SceneKit camera's vertical FOV keeps the
  scope aperture and follow-cam tuning valid in landscape — verified in-game
  on the iPad Pro 13" simulator (menu, range, scope-aim view, scored shot).
  iPhone remains portrait-only.

- **iPad free resizing.** Dropped `UIRequiresFullScreen` so the window
  resizes freely in Split View / Stage Manager / iPadOS 26 windowing.
- **Main menu scrolls in short windows.** Small resizable windows can be
  shorter than the menu's fixed content — it now falls back to scrolling
  (`ViewThatFits`) instead of clipping.

### Infrastructure

- **Strip-xattrs build phase now runs on every build**
  (`basedOnDependencyAnalysis: false`). The previous stamp-file output let
  Xcode skip the phase on incremental builds while iCloud re-tagged files
  with `com.apple.provenance`, failing codesign with "resource fork, Finder
  information, or similar detritus not allowed".

## [1.0.9] — 2026-05-30

### Fixed

- **Crash on Rematch / Main menu after a finished match.** Tapping either
  button in `ResultsView` could raise an `NSException` out of
  `AVAudioPlayerNodeImpl::StartImpl` — `AVAudioPlayerNode.play()` was being
  called before any buffer had been scheduled, and the `.ambient`
  `AVAudioSession` could be quietly suspended between matches, leaving the
  audio unit unplayable. `ProceduralMusicPlayer.start()` now schedules its
  first buffer before calling `play()`, and `AudioManager.startAmbient()`
  re-activates the audio session before kicking the player back on.

## [1.0.8] — 2026-05-29

### Fixed

- **3D animal hit marker is now visible.** The player-tracer-coloured
  bullet hole on whitetail / elk / turkey / boar was rendering BEHIND
  the painted broadside scoring patch — the bullet's world impact z
  was tuned for the 5 cm Olympic paper boss but the animal patches sit
  at 16-21 cm in front of the body centre. New
  `TargetGeometry.bulletHoleFrontZ(for:)` returns a per-kind front-of-
  body z (deer 16.5 cm, elk 21.5 cm, turkey 17.5 cm, boar 16.5 cm)
  and `MarksmanScene.spawnBulletHole` uses it whenever the station's
  target is an animal. Olympic / steel / bottles still use the
  original 3 mm bump.

### Changed

- **Faster cold-start into matches.** Three procedural-texture builders
  (SkyMaker, OlympicFaceMaker, AnimalKillZoneMaker) now cache their
  generated UIImages keyed by their input parameters. Each was being
  re-rendered every station change AND every rematch even though the
  inputs are deterministic — the first scene of a match pays the
  render cost once, every subsequent scene with the same target kind /
  palette gets an instant cache hit.
- **Bullet node allocation deferred off the cold-start path.** The
  brass capsule + tracer cylinder for `flyingBullet` is hidden until
  the first shot fires, so building it during scene init was wasted
  work on the critical path. Moved into `decorate()` which runs one
  runloop tick later — still well before any first shot can be taken
  (the player has to draw aim through `.raising` for 0.3 s before
  release is even possible).

## [1.0.7] — 2026-05-29

### Fixed

- **Match-end "mostly black for 30 s" gap.** The previous transition
  fix put the black curtain inside GameView's body — the moment SwiftUI
  removed GameView in favour of ResultsView the curtain disappeared,
  exposing the BackgroundGradient for however long the route swap +
  ResultsView mount actually took. On slow rebuilds that could read as
  30 s of "mostly black" before the results UI showed up.
  The curtain is now driven by `GameSession.routeTransitionFading`
  and rendered at the ContentView level, so it stays painted through
  the entire `.game → .results` route swap — SceneKit teardown,
  ResultsView compose, and any GC submission can all take their time
  behind a true black overlay instead of leaking a gradient flicker.
  Combined with: the completed-match path now routes to `.results`
  IMMEDIATELY (post-shot delay 0.25 s → 0 s) since the curtain is
  already up, GC submission moved from `Task { ... }` to
  `Task.detached(priority: .utility)` so it cannot contend with the
  main actor, and the curtain is dropped one runloop tick after
  `route = .results` so ResultsView gets a frame to paint underneath.

## [1.0.6] — 2026-05-29

### Fixed

- **Bullet-hole decal on animal targets now lands at the perceived hit
  spot.** Two compounding bugs: (1) `spawnBulletHole` computed the
  decal's local position as `worldImpact - targetNode.position` and
  parented to `targetFaceNode`, which has its own walk + bob transform
  running. That stacked the walk offset on top of itself, so the decal
  rendered at roughly 2× the walk distance away from the real impact
  point. (2) Even with the offset fix, the animal kept walking through
  the bullet's ~quarter-second flight, sliding the body a couple of cm
  by the time the round arrived — which the user saw as the marker
  drifting off the hit zone.
  Fix: use SceneKit's `convertPosition(worldPos, from: nil)` to map the
  bullet's world impact into the face's CURRENT local space so the
  decal anchors correctly regardless of where the walk has carried the
  body, AND pause `targetFaceNode.isPaused` for the duration of the
  bullet's flight so the face holds its trigger-time pose until the
  decal is stamped (animation resumes immediately after). Scoring was
  already correct — only the visual marker placement changed.

## [1.0.5] — 2026-05-29

### Changed

- **Game → Results no longer reads as a freeze.** The moment the final
  shot lands the match-end transition raises a fast 250 ms black-fade
  overlay on top of the lane so the user gets immediate visual feedback
  that the round is over. The actual SwiftUI route swap (which has to
  tear down the SceneKit scene + compose ResultsView) happens behind
  the curtain, so the previously-perceived freeze on the static last
  frame is gone. Final-shot post-delay also cut 0.6 s → 0.25 s.
- **Bottle mode auto-zoom 2.4× tighter.** A beer bottle is 7 cm and the
  Olympic boss is 1.22 m — at the base 8–50× curve the small bottles
  read as 2–3 pt on screen and were effectively invisible. Bottle mode
  now applies a 2.4× multiplier on top of the base zoom curve, so a
  7 cm bottle at 100 yd lifts from ~2.5 pt to ~6 pt and a 14 cm at
  100 yd from ~5 pt to ~12 pt. Reticle, drag scale, and scope FOV all
  read the new zoom through `AimCalibration.holdingFOVDegrees(...,
  target:)` so the math agrees end-to-end. Olympic / steel / animals
  modes pass through at the base 1.0× zoom unchanged.

### Fixed

- **iMessage match payload JSON encode no longer runs on main.** The
  `IMessageMatchBridge.savePendingTurn(_:)` call (which fires after
  every iMessage turn and on match completion) was a synchronous
  JSONEncoder.encode + UserDefaults.set on the main thread, competing
  with the route-swap compose. Now dispatched to a utility-priority
  detached Task.

## [1.0.4] — 2026-05-29

### Added

- **Per-player tracer + bullet-hole colors.** Each player in a 1v1 match
  now has their own assigned trail color so you can immediately tell
  whose shot was whose on the target — your hits read in your chosen
  color, the challenger's in a contrasting color. Applied to both the
  in-flight tracer streak and the bullet-hole decal that persists on
  the boss.
- **Forced-contrast challenger color.** If your tracer preference is
  amber, the challenger is automatically assigned green (and vice
  versa). The same rule runs in pass-and-play (where both players
  otherwise share the device's SharedDefaults pick), in Game Center
  online matches, and in iMessage matches — every Match-creation path
  guarantees the two players' colors are visually distinct on the
  target face, no matter what either device's preference is. Color is
  carried on `Player.trailColorRaw` so it stays consistent across
  match save/restore.

## [1.0.3] — 2026-05-29

### Fixed

- **Music wawawawa "alien spaceship" feel.** The pad was stacking the 3rd
  harmonic of D2 (220.26 Hz) against the 2nd harmonic of A2 (220.00 Hz),
  producing a 0.26 Hz amplitude beat — one wow every 4 seconds. Compounded
  by a 0.04 Hz "breathing" LFO on the pad amplitude and a 5 Hz sine
  vibrato on every string note (classic synth-lead tells) plus a 3.3 s
  wind flutter LFO. All four LFOs are gone. The pad is now locked to a
  single just-intonation harmonic series of D2 (root + octave + perfect
  twelfth) so every partial is an exact integer multiple of one
  fundamental — nothing can beat with anything else. Note voices use
  pure sustained drones with no vibrato and the same harmonic-series
  pitches (146.83 / 220.26 / 293.66 / 367.10 Hz) so they don't beat
  against the pad either. Wind keeps only one very slow gust at 14 s
  per cycle. Result is a patient pedal-tone drone instead of a
  wobbling synth bed.

## [1.0.2] — 2026-05-29

### Changed

- **Rifle shot SFX now reads as a high-powered cartridge.** The previous
  300 ms muzzle report decayed in 100 ms and sounded like a BB gun. The
  new shot is 900 ms with six stacked layers (click + supersonic crack +
  slow-decay body + harder sub-thump + mid resonance + rolling tremolo
  tail), so the report kicks then rolls out across the terrain the way
  a real centerfire .308 / 6.5 Creedmoor / .300 Win Mag would.
- **Music timbre fixed.** The previous loop had a high-pitched downward-
  glissando "bird call" plus pure-sine string voices and an upper-
  octave shimmer on the pad, which combined to read as an old alien
  cartoon. Bird call removed entirely, the brass pad now has 2nd and
  3rd harmonics (french-horn-like body), the string voices use a 3-
  partial harmonic stack with a slower attack/release, and the note
  rate is stretched 5.5–9 s between events so adjacent notes overlap
  into a patient orchestral bed.
- **Longer hold window.** Overdraw kicks in at 9 s now instead of 6 s
  — long-range shooters need time to settle the reticle, read the
  wind, and break the shot. Fatigue still ramps sway past that mark.
- **Heavier aim onset.** Initial aim-follower stiffness dropped from
  4.0 to 2.5 so the rifle takes a moment to start tracking when you
  begin a drag. The earlier 4.0 felt like nudging a cursor; this reads
  as the inertia of a shouldered long-range rifle. Fatigue still
  decays stiffness to ~0.9 by overdraw, so end-of-hold corrections
  remain sluggish.

### Fixed

- **Bullet hole is now visible on dark target faces.** The previous
  pure-black dot disappeared on the ISSF Olympic boss's black aiming
  bull (and on dark animal hide). The decal is now the player's
  selected tracer color with a thin dark halo behind it, so the hole
  reads as a personal mark on any background.

## [1.0.1] — 2026-05-29

### Fixed

- **Music scheduler crash on launch.** `ProceduralMusicPlayer` now
  caches the player's connection format at init and synthesises buffers
  against that fixed format instead of reading the audio engine's live
  `outputFormat`, which can drift after route changes (headphones,
  AirPlay, simulator reboot) and was throwing an NSException from
  `scheduleBuffer` on the first loop. Mirrors the same defence
  `AudioManager` already had for SFX.

### Changed

- **Bullet + tracer disappear at impact.** Previously the bullet and
  its tracer trail sat lodged on the target face through the hold and
  return phases of the follow-cam — visually wrong for a long-range
  rifle round, which either smashes or passes through. Both now hide
  at the instant of impact.
- **Black bullet hole stamps on the target face.** A small dark dot
  appears at the precise impact point on the boss; holes accumulate
  through the current target and clear when the station rolls over.
- **Reticle is now true second-focal-plane.** The Christmas-tree hash
  positions are baked in screen points rather than derived from the
  current scope FOV, so the reticle stays the same visual size
  regardless of the auto-zoom magnification. Hashes are calibrated so
  the matching yardage hash sits exactly where the bullet lands at
  that station's auto-zoom — drag the 600 yd hash onto a 600 yd target
  and the round hits, the same way a real SFP BDC reticle works at its
  calibrated power.

## [1.0.0] — 2026-05-28

Initial App Store release.

### Added

- **Long-range rifle marksmanship loop.** Shots ranging from 100 to 800
  yards across procedurally generated wilderness scenes. Aim with a
  drag gesture, settle the reticle, tap the trigger pad to break the
  shot. Camera FOV crunches into the scope on draw so the reticle
  subtension reads at true angular scale.
- **Second-focal-plane Christmas-tree reticle.** Etched-glass illusion
  with a centre crosshair, vertical elevation hash stack, and lateral
  windage stadia branching off each elevation line. User-selectable
  illumination in red, green, or amber; brightness adjusts in
  Settings.
- **Continuous-angle bullet physics.** 800 m/s muzzle velocity, 200-yard
  zero, 0.05 wind drag coefficient. The trajectory is a smooth closed-form
  parabola — there is no auto-snap to the nearest hash. Holdover and
  hold-off are entirely on the shooter.
- **Lateral wind model.** Direction restricted to ±90° (head/tail wind
  doesn't move the round meaningfully at our muzzle velocity). HUD
  shows a rotating arrow and a speed chip in mph or m/s; a flag in
  the scene confirms the call visually.
- **Olympic concentric-ring targets.** ISSF rifle-style paper face —
  white card with a solid black aiming bull surrounded by thin
  concentric scoring rings. X / 10 / 9 / 8 / 7 / 6 / 5 / 4 / 3 / 2 / 1
  scoring; X centre counts as 10 + tiebreaker.
- **Steel Plate mode.** AR500-style hanging steel plate with concentric
  scoring (10 / 9 / 8 rings at 5 / 10 / 15 cm). Procedural plate
  geometry includes hanging chains and a wood post frame. Hits use
  the bright steel-ping confirmation tone.
- **Bottle Blast mode.** Fence rail of glass bottles cycling small
  (beer), medium, and large (wine) sizes at varying distances.
  Smaller bottle = more points (15 / 10 / 5). Hits trigger a
  procedurally-synthesised glass-shatter SFX (sharp transient + three
  inharmonic high-freq partials + cascading shards + faint rail
  rumble) and an `SCNParticleSystem` shard burst tinted to the
  bottle's glass colour.
- **Walking 3D animal targets.** Whitetail deer, elk, pronghorn, and
  wild boar — each with a procedural four-beat gait and a waypoint
  pathing system that loops them through the visible scene. Painted
  heart / lung / gut kill zones; 11 for a heart shot, decreasing
  outward.
- **Four wilderness theme variants.** Mountain pine basin, alpine
  meadow, high desert plateau, and boreal river bottom. Each pairs
  with a time-of-day (sunrise / noon / sunset / dusk) and a weather
  state (clear / wind / overcast / light snow). Theme + time +
  weather are locked per-match for visual continuity.
- **Procedural-everything assets.** Rifle, scope, reticle glass,
  vegetation, mountains, animals, app icon, music bed, and sound
  effects are all generated in code. No third-party 3D models, no
  canned audio loops, no licensed fonts.
- **Pass-and-play mode.** Two shooters on one device with a
  per-shot handoff card showing the next shooter's display name and
  preferred reticle illumination.
- **iMessage extension with in-bubble gameplay.** Send a Ridgeshot
  challenge from Messages; the recipient takes their shot inside the
  iMessage bubble using the full SceneKit gameplay flow — no app
  redirect required. The turn payload round-trips back through an App
  Group shared store.
- **Game Center turn-based 1v1.** Quick-match and matchmaker lobby.
  `endTurn` hands off after each shot; `GKLocalPlayerListener` routes
  incoming opponent turns. A "Waiting for opponent" overlay locks the
  rifle controls when it isn't the local player's turn.
- **Five Game Center leaderboards.** `ridgeshot.global.wins`,
  `ridgeshot.longest.shot`, `ridgeshot.tenring.count`,
  `ridgeshot.accuracy.percent`, and `ridgeshot.season.score`.
- **First-launch tutorial.** Coachmarks for reticle reading, wind
  call, and trigger break, followed by a guided practice shot.
- **Universal app.** iPhone + iPad (portrait optimised, landscape
  supported on iPad).
- **Imperial / metric units toggle** in Settings — distance, wind,
  and elevation labels switch globally.
- **Accessibility.** VoiceOver labels on HUD chips, Dynamic Type for
  menu text, reduced-motion path for the scope-zoom transition.
- **Privacy manifest** included. No tracking, no third-party SDKs,
  no analytics.

### Performance

- SceneKit render capped to 60 fps (was implicitly 120 Hz on
  ProMotion devices).
- MSAA tuned from 4× to 2× given the fragment-heavy procedural
  vegetation.
- Sun shadow casting disabled — saves the shadow pass and the
  shadow-map allocation on long-distance scenes.
- `SCNScene` release moved to a background utility queue so the
  recursive deinit doesn't block the SwiftUI route-swap commit.
- `.ultraThinMaterial` backgrounds replaced with opaque tinted fills
  to remove offscreen Gaussian blur passes during teardown.
- Coordinator `update()` early-exits when SceneKit-bound values
  haven't changed (no per-tick `SCNTransaction.commit()` while
  holding aim).
- Animal animation transforms are precomputed per waypoint segment
  and replayed via `CAKeyframeAnimation` rather than recomputed each
  frame.
- Trajectory sample count tuned for a smooth tracer at half the
  per-shot allocation of a naive 96-step integration.

### Architecture

- `RidgeshotCore` Swift package isolates ballistics, scoring, and
  match models from the iOS shell — fully unit-testable on macOS.
- `IMessageMatchBridge` and `MatchPayloadCodec` live in `Shared/`,
  compiled into both the app and the iMessage extension.
- `InMessageGameView` hosts the same SceneKit `ArcheryScene` inside
  the iMessage bubble that the host app uses on the main route.
- SwiftUI route-driven navigation via `GameSession.Route` enum.
- XcodeGen for a regenerable project file; entitlements and
  Info.plists tracked in-repo.

[1.0.0]: https://github.com/blaineam/Ridgeshot/releases/tag/v1.0.0
