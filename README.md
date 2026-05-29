<div align="center">

<img src="Ridgeshot/Assets.xcassets/AppIcon.appiconset/icon-1024.png" width="160" alt="Ridgeshot" />

# Ridgeshot

**1v1 compound-bow archery for iPhone and iPad.**
Real pin yardages, lateral wind, sway under tension — and three ways to compete.

[![iOS](https://img.shields.io/badge/iOS-17%2B-1A1A1A?style=for-the-badge&logo=apple&logoColor=white)](https://www.apple.com/ios)
[![iPadOS](https://img.shields.io/badge/iPadOS-17%2B-1A1A1A?style=for-the-badge&logo=apple&logoColor=white)](https://www.apple.com/ipados)
[![Swift](https://img.shields.io/badge/Swift-6-F05138?style=for-the-badge&logo=swift&logoColor=white)](https://swift.org)
[![SwiftUI](https://img.shields.io/badge/SwiftUI-26-0066CC?style=for-the-badge&logo=swift&logoColor=white)](https://developer.apple.com/swiftui/)
[![SceneKit](https://img.shields.io/badge/SceneKit-3D-7B68EE?style=for-the-badge&logo=apple&logoColor=white)](https://developer.apple.com/scenekit/)
[![App Store](https://img.shields.io/badge/App%20Store-Download-007AFF?style=for-the-badge&logo=appstore&logoColor=white)](https://apps.apple.com/us/app/ridgeshot/id6772773442)

[**Download on the App Store**](https://apps.apple.com/us/app/ridgeshot/id6772773442) · [**Product Page**](https://wemiller.com/apps/ridgeshot/) · [**Other Apps**](https://wemiller.com/apps/)

</div>

---

## The Pitch

Most "archery games" on mobile are tap-to-fly platformers with a quiver prop,
or shovelware re-skins of a fishing app. Ridgeshot is built around the things
that make compound-bow target archery actually fun:

- **Pins.** Not a crosshair — a real fluorescent five-pin compound sight at 20,
  30, 40, 50, 60 yards. You read the distance on the HUD, you pick the pin,
  you align it on the target. Wrong pin = wrong elevation.
- **Wind.** Lateral only — head/tail wind on a competition lane is mostly a
  vibe killer, not a scoring factor. A rotating arrow + a flag on the lane
  show you exactly where it's blowing. Aim into it; let the arrow drift back.
- **Sway.** Hold at full draw and your aim wanders — random anchor, brownian
  motion, fatigue jerks. The longer you hold, the harder the bow shakes.
  Quick releases are forgiving; held releases are precise but punish hesitation.
- **A real range.** A SceneKit lane with trees, mountains, grass that bends in
  the wind, time-of-day lighting, and four scene themes (forest / alpine /
  coastal bluff / desert canyon).

…and **three ways to compete:**

1. **Pass-and-play.** Two shooters, one device. Per-arrow handoff in each
   player's bow colour.
2. **iMessage.** Send a Ridgeshot bubble. They open it, take one arrow, send the
   bubble back. Each turn = one arrow.
3. **Game Center.** Asynchronous turn-based 1v1. Push notifications keep both
   sides in sync.

## Stack

| Layer | Tech |
|---|---|
| Engine | SwiftUI + SceneKit, MVVM-ish with `ObservableObject` + `CADisplayLink` |
| Domain logic | `RidgeshotCore` — pure-Swift package: `Match`, `Shot`, `ArrowPhysics`, `SwayCalculator`, `Scoring`, `DeterministicRange` |
| Audio | `AVAudioEngine` with a procedural music player + a pre-attached SFX node pool (no graph mutations during play → no crackle) |
| Online | GameKit (`GKTurnBasedMatch`, `GKLocalPlayerListener`) — one arrow per turn, full async loop |
| iMessage | Messages app extension with App Group shared storage for round-trip turn submission |
| Haptics | `UINotificationFeedbackGenerator` throughout the draw / release cycle |
| Project | XcodeGen (`project.yml`) — regenerable; entitlements + Info.plist tracked in-repo |

## Project Layout

```
Ridgeshot/
├── Ridgeshot/                       # iOS app target
│   ├── RidgeshotApp.swift            # @main + URL-scheme handler
│   ├── ContentView.swift           # Route switch (menu / lobby / game / results)
│   ├── GameSession.swift           # Top-level state, route enum, match origin
│   ├── Audio/                      # AudioManager, ProceduralMusicPlayer, SFXGenerator
│   ├── Game/                       # SceneKit scene builders
│   │   ├── ArcheryScene.swift      # Range builder
│   │   ├── FirstPersonRig.swift    # Compound bow rig (hidden at idle)
│   │   ├── TargetGeometry.swift    # Olympic boss + 3D animals
│   │   ├── TreeMaker.swift         # Trees / vegetation
│   │   └── …                       # Mountains, grass, weather, etc.
│   ├── Multiplayer/
│   │   ├── GameCenterManager.swift # Auth + endTurn + turn listener
│   │   └── TurnBasedLobbyView.swift # GKTurnBasedMatchmakerViewController wrap
│   └── UI/                         # SwiftUI screens
│       ├── MainMenuView.swift
│       ├── LobbyView.swift
│       ├── GameView.swift           # Engine host + post-arrow flow
│       ├── ArcherySceneView.swift   # UIViewRepresentable for SCNView
│       ├── HUDView.swift            # Score / distance / wind chips
│       ├── SightView.swift          # Compound sight overlay
│       ├── BowControlOverlay.swift  # Touch handler
│       ├── ResultsView.swift
│       └── LeaderboardView.swift
├── RidgeshotCore/                    # Local Swift package (pure logic)
│   └── Sources/RidgeshotCore/
│       ├── Models/                  # Match, Shot, Wind, Target, Player
│       └── Game/                    # ArrowPhysics, SwayCalculator, Scoring
├── RidgeshotMessages/                # iMessage extension target
│   ├── MessagesViewController.swift
│   └── MessagesLandingViewController.swift
├── Shared/                         # Code compiled into BOTH targets
│   └── IMessageMatchBridge.swift   # App Group pending-turn storage
├── project.yml                     # XcodeGen config
├── scripts/
│   └── capture-appstore-previews.sh  # iOS Simulator screenshot grabber
└── docs/
    ├── marketing.md                 # App Store copy + keywords
    └── …
```

## Building

```bash
# Generate the .xcodeproj
brew install xcodegen
xcodegen generate

# Build for device
xcodebuild -project Ridgeshot.xcodeproj \
           -scheme Ridgeshot \
           -configuration Debug \
           -destination 'generic/platform=iOS' \
           build

# Install on a connected device
xcrun devicectl device install app --device <DEVICE-UUID> \
  "<derived-data>/Build/Products/Debug-iphoneos/Ridgeshot.app"
```

Or just open `Ridgeshot.xcodeproj` and hit ⌘R.

### App Store Connect upload

```bash
# Configure your ASC API key at ~/.appstoreconnect/private_keys/AuthKey_<KEY_ID>.p8
# then export:
export ASC_API_KEY_ID=YOUR_KEY_ID
export ASC_API_ISSUER_ID=YOUR_ISSUER_UUID

# Archive + export + upload (uses the shared local-ci pipeline):
~/Documents/mine/Personal/Apps/_shared/local-ci-archive.sh
```

Config overrides live in `.local-ci.conf` at the repo root.

### App Store screenshots

```bash
# Captures App Store-ready PNGs for iPhone 6.7"/iPad 12.9" simulators
# into docs/appstore-screenshots/.
./scripts/capture-appstore-previews.sh
```

## Capabilities Required

Both targets need these enabled in **Signing & Capabilities** (Xcode regenerates
the entitlements file from these — `xcodegen` alone won't suffice the first
time you wire a new capability):

| Target | Capability | Identifier |
|---|---|---|
| Ridgeshot | Game Center | (no identifier) |
| Ridgeshot | App Groups | `group.com.blainemiller.ridgeshot` |
| RidgeshotMessages | App Groups | `group.com.blainemiller.ridgeshot` |

The App Group is what carries the "pending outgoing turn" payload from the
main app back to the iMessage extension so the round-trip closes.

## Game Center Setup

The leaderboard ID `ridgeshot.global.wins` must be registered in App Store
Connect → Game Center → Leaderboards before `submitWin()` will succeed. One
integer leaderboard, descending sort, score format "integer", larger is better.

## Architecture Notes

A few decisions worth flagging:

- **One `ArcheryScene` per match, NOT per shot.** Rebuilding 400+ SCN nodes
  per arrow was a 1-2s freeze. The scene now mutates in place via
  `updateForStation(_:)` — only target position, camera lookAt, fog distance,
  and wind flag move per shot.
- **`decorate()` runs on the next runloop tick.** Trees / grass / clouds /
  weather are deferred so the LoadingSplash → core scene transition paints a
  frame before the heavy backdrop allocation kicks in.
- **SCN scene release is on a background queue.** Drop the last strong ref on
  a utility queue so the recursive node/geometry/material deinit doesn't block
  SwiftUI's view-swap commit (was a 10s Results→Menu freeze).
- **Bow hidden at idle.** `FirstPersonRig` opacity = 0 + `isHidden = true` when
  `drawProgress == 0`. Fades in over the first 15% of draw. Player sees a
  clean range between shots.
- **Continuous bow-angle physics.** No discrete pin snapping. Trajectory uses
  `hit.y = aim.y + (g/2v²)·d·(40yd_m − d)` with a fixed 40yd baseline. Pin
  choice doesn't affect the trajectory directly — it's the player's job to
  physically align the right pin.
- **All `.ultraThinMaterial` removed.** Replaced with opaque tinted fills.
  Each material was an offscreen Gaussian-blur pass that compounded during
  route transitions.

## Development Notes

- **`xcodegen` regen invalidates provisioning.** When adding capabilities,
  open Xcode once to re-resolve profiles.
- **`SWIFT_TREAT_WARNINGS_AS_ERRORS=YES`** is on.
- See `CHANGELOG.md` for the version history.

## License

All rights reserved. Source visible on GitHub; redistribution / re-publishing
requires written permission.

---

<sub>Built with 🎯 by [Blaine Miller](https://wemiller.com)</sub>
