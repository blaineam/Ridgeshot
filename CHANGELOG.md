# Changelog

All notable changes to Ridgeshot will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [1.1.0] — 2026-05-28

### Added

- **Steel Plate mode.** New target kind + match mode: an AR500-style
  hanging plate with concentric scoring (10/9/8 rings at 5/10/15 cm).
  Reuses the existing `thwack` ping for hit feedback. Procedural plate
  geometry includes hanging chains and a wood post frame.
- **Bottle Blast mode.** New match mode that cycles small (beer),
  medium, and large (wine) glass bottles on a fence rail at varying
  distances. Smaller bottle = more points (15 / 10 / 5). Hits trigger
  a procedurally-synthesized glass-shatter SFX (sharp transient,
  three inharmonic high-freq partials, cascading shards, faint rail
  rumble) and a `SCNParticleSystem` shard burst tinted to the bottle's
  glass colour.

### Fixed

- **Rifle distance range.** Station generator was still drawing from
  Pinline's 18–50 m archery range. Now draws from 100–800 yd with a
  cube-biased distribution toward closer shots — most rounds sit in
  100–500 yd with occasional bombers stretching the reticle's
  Christmas tree.

### Changed

- `playImpact` is now target-aware: bottle targets route to
  `glassBreak`, steel/Olympic/animals continue to use intensity-mapped
  `thwack`, misses still use the dirt-thud `miss`.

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
- **Olympic concentric-ring targets.** Classic ten-ring boss with
  X / 10 / 9 / 8 / 7 / 6 / 5 / 4 / 3 / 2 / 1 scoring. X centre counts
  as 10 + tiebreaker.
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
