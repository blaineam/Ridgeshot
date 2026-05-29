# Changelog

All notable changes to Ridgeshot will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [1.0.0] — 2026-05-28

Initial App Store release.

### Added

- **First-person compound-bow archery.** Tap-and-hold to draw, drag to fine-tune
  aim, release to loose. Camera FOV crunches from 60° to 10° during the draw —
  matches the angular drop between yardage pins so the pin spacing reads
  correctly at scale.
- **Real five-pin compound sight.** Fluorescent peep ring with 20, 30, 40, 50,
  60 yard pins on horizontal arms extending from a vertical mount bar. Pin
  spacing is physically calibrated to the actual angular drop between yardages
  at the bow's 88 m/s (290 fps) launch speed.
- **Lateral wind compensation.** Wind direction restricted to ±90° (pure
  lateral) — head/tail winds don't contribute meaningfully on a competition
  lane. HUD shows a rotating arrow pointing in the wind's direction + total
  speed in mph or m/s (per imperial/metric setting). A lane flag confirms
  visually.
- **Sway under tension.** Each draw has a random anchor offset (0.04–0.08m
  Cartesian) plus Brownian motion + fatigue-scaled jerks during hold. Quick
  releases land near the anchor; held releases get progressively more chaotic.
- **Overdraw auto-release.** Hold past 6 seconds and the engine fires
  automatically. Sway is maxed at that point — typically a wild miss.
- **Olympic 10-ring target.** Classic paper boss with concentric scoring rings
  (X / 10 / 9 / 8 / 7 / 6 / 5 / 4 / 3 / 2 / 1). X (centre) scores 10 + counts
  as tiebreaker.
- **3D Animal targets.** Whitetail deer, turkey, and boar with painted kill
  zones on the body and proper heart/lung/gut scoring. 11/10 for heart shot,
  decreasing rings outward. Animals rotate two arrows each through the match.
- **Atmospheric range generator.** Four scene themes (forest, alpine,
  coastal bluff, desert canyon), four times of day (sunrise / noon / sunset /
  night), three weather conditions (clear / rain / snow). Theme + time + weather
  are locked per-match for visual continuity.
- **Procedural music + SFX.** AVAudioEngine ambient music (one track per scene
  theme) with a pre-attached SFX node pool. No graph mutations during play, so
  no audible crackle when shots fire.
- **Pass-and-play mode.** Two shooters on one device with a per-arrow handoff
  screen showing the next shooter's bow colour + display name. Per-player bow
  colour customization in Settings.
- **iMessage extension.** Send Ridgeshot challenge bubbles with chosen format
  (Quickfire / Classic / Tournament) and target style (Olympic / 3D Animals).
  Tap to take a turn → opens main app via `ridgeshot://match?payload=...` URL
  scheme → play one arrow → return to Messages → extension auto-detects the
  pending turn via App Group shared storage → tap to send the bubble back.
- **Game Center turn-based 1v1.** Quick-match or matchmaker lobby. After each
  arrow, `endTurn` hands off to the opponent. `GKLocalPlayerListener` receives
  opponent turn events and routes the game forward. "Waiting for opponent"
  overlay blocks the bow controls when it's not the local player's turn.
- **Global wins leaderboard** (`ridgeshot.global.wins`) on Game Center.
- **First-launch tutorial** with coachmarks + practice shot.
- **Universal app.** iPhone + iPad (portrait only).
- **Imperial / metric units toggle** in Settings.
- **Privacy manifest** included. No tracking, no third-party SDKs, no analytics.

### Performance

- SCN render capped to 60 fps (was implicitly 120 Hz on ProMotion devices).
- MSAA dropped 4× → 2× for lower fragment cost on a fragment-heavy scene.
- Sun shadow casting disabled — saves the shadow pass + the shadow map
  allocation.
- SCN scene release moved to a background queue so the main thread isn't held
  during route transitions.
- All `.ultraThinMaterial` backgrounds replaced with opaque tinted fills —
  eliminates offscreen Gaussian blur passes during view teardown.
- Coordinator `update()` early-exits when SCN values haven't changed (no more
  per-tick `SCNTransaction.commit()` during full-draw hold).
- Scenery counts trimmed (trees, bushes, snow drifts) for better mid-range
  device performance.
- Per-shot diagnostic logging stripped from gameplay paths.
- Trajectory sample count cut 96 → 48 (visually identical at our launch
  speed, half the allocation per shot).

### Architecture

- `RidgeshotCore` Swift package isolates domain logic from the iOS shell.
- `IMessageMatchBridge` lives in `Shared/`, compiled into both targets.
- SwiftUI route-driven navigation via `GameSession.Route` enum.
- `XcodeGen` for regenerable project file.

[1.0.0]: https://github.com/blaineam/Ridgeshot/releases/tag/v1.0.0
