<div align="center">

<img src="scripts/icon/icon-1024.png" width="160" alt="Ridgeshot" />

# Ridgeshot

**Long-range rifle marksmanship for iPhone and iPad.**
True ballistic drop, lateral wind, illuminated holdover — and a bubble you can send to a friend.

[![iOS](https://img.shields.io/badge/iOS-17%2B-1A1A1A?style=for-the-badge&logo=apple&logoColor=white)](https://www.apple.com/ios)
[![iPadOS](https://img.shields.io/badge/iPadOS-17%2B-1A1A1A?style=for-the-badge&logo=apple&logoColor=white)](https://www.apple.com/ipados)
[![Swift](https://img.shields.io/badge/Swift-5.10-F05138?style=for-the-badge&logo=swift&logoColor=white)](https://swift.org)
[![SceneKit](https://img.shields.io/badge/SceneKit-3D-7B68EE?style=for-the-badge&logo=apple&logoColor=white)](https://developer.apple.com/scenekit/)
[![Game Center](https://img.shields.io/badge/Game%20Center-Enabled-34C759?style=for-the-badge&logo=gamecenter&logoColor=white)](https://developer.apple.com/game-center/)

[**Product Page**](https://wemiller.com/apps/ridgeshot/) · [**Other Apps**](https://wemiller.com/apps/)

</div>

---

## The Pitch

Most "sniper" games on mobile are arcade headshot reels with cinematic
slow-mo and zero ballistics. Ridgeshot is the opposite — a quiet,
deliberate marksmanship sim built around the parts of long-range
shooting that actually take practice:

- **The reticle does the work.** A second-focal-plane glass etched with
  a Christmas-tree subtension grid. Hash marks for elevation, lateral
  windage stadia for hold-off. Illumination toggles between red, green,
  and amber. Read the distance, count the hashes, send it.
- **The drop is real.** 800 m/s muzzle velocity, 200-yard zero, 0.05
  drag coefficient on the wind term. The bullet flies a continuous
  parabolic arc — there is no auto-snap to a yardage hash. If you hold
  on the wrong stadia line, you miss low or high.
- **Wind matters more than range.** Lateral wind is what eats your
  group at distance. A flag in the scene and a HUD chip tell you how
  hard and which way; you hold off in the reticle accordingly.
- **The animals walk.** Whitetail, elk, pronghorn, and wild boar move
  through the scene on procedural waypoint paths with a four-beat gait.
  Your lead is on you.
- **A real wilderness range.** SceneKit scenes between 100 and 800
  yards across four biomes, all built procedurally — no third-party
  models, no canned textures.
- **Four ways to play.** Solo rounds chasing a local personal best,
  pass-and-play on one device, iMessage bubbles (one shot per bubble),
  and asynchronous Game Center 1v1.
- **Nine languages.** English, Simplified Chinese, Japanese, German,
  French, Spanish, Korean, Brazilian Portuguese and Italian — the app,
  the iMessage extension and the store listing.

## Stack

| Layer | Tech |
|---|---|
| Shell | SwiftUI app + scene routes driven by `GameSession` |
| 3D | SceneKit — one `ArcheryScene` per match, mutated in place per shot |
| Domain logic | `RidgeshotCore` — pure-Swift package: `Match`, `Shot`, `BulletPhysics`, `WindModel`, `Scoring`, `AnimalPath` |
| Audio | `AVAudioEngine` with a procedural ambient bed + a pre-attached SFX node pool (no graph mutations during play) |
| Online | GameKit (`GKTurnBasedMatch`, `GKLocalPlayerListener`) — one shot per turn |
| Play with friends | TetherKit relay lobby (link / QR); iOS or web opponent; shots verified by re-simulating a recorded script (`RidgeshotCore/ShotSim`) |
| iMessage | Messages extension hosts the full SceneKit gameplay inline; App Group bridges the turn payload back |
| Haptics | `UINotificationFeedbackGenerator` on trigger break, recoil, and impact |
| Project | XcodeGen (`project.yml`) — regenerable; entitlements + Info.plist tracked in-repo |
| Devices | Universal iPhone + iPad — iPhone portrait-only; iPad all four orientations, freely resizable (Split View / Stage Manager / windowing) |

## Project Layout

```
Ridgeshot/
├── Ridgeshot/                       # iOS app target
│   ├── RidgeshotApp.swift            # @main + URL-scheme handler
│   ├── ContentView.swift             # Route switch (menu / lobby / game / results)
│   ├── GameSession.swift             # Top-level state, route enum, match origin
│   ├── UnitsPreference.swift         # Imperial / metric toggle
│   ├── Audio/                        # AudioManager, procedural music, SFX pool
│   ├── Game/                         # SceneKit scene builders
│   │   ├── ArcheryScene.swift        # Range builder (100–800 yd)
│   │   ├── FirstPersonRig.swift      # Rifle + scope rig
│   │   ├── TargetGeometry.swift      # Olympic boss + walking animal targets
│   │   ├── TreeMaker.swift           # Vegetation
│   │   ├── MountainMaker.swift       # Distant terrain
│   │   ├── WeatherMaker.swift        # Wind flags, snow, rain, fog
│   │   └── …                         # Clouds, grass, palette, procedural textures
│   ├── Multiplayer/
│   │   ├── GameCenterManager.swift   # Auth + endTurn + listener
│   │   ├── LeaderboardStats.swift    # Per-board score aggregation
│   │   └── TurnBasedLobbyView.swift  # GKTurnBasedMatchmakerViewController wrap
│   └── UI/                           # SwiftUI screens
│       ├── MainMenuView.swift
│       ├── LobbyView.swift
│       ├── GameView.swift             # Engine host + post-shot flow
│       ├── ArcherySceneView.swift     # UIViewRepresentable for SCNView
│       ├── HUDView.swift              # Distance / wind / illumination chips
│       ├── SightView.swift            # Christmas-tree reticle overlay
│       ├── RifleControlOverlay.swift  # Touch handler (aim drag + trigger pad)
│       ├── EndSummaryOverlay.swift
│       ├── ResultsView.swift
│       ├── SettingsView.swift         # Reticle colour, units, accessibility
│       ├── TutorialOverlay.swift
│       ├── LeaderboardView.swift
│       └── iPadAdapt.swift
├── RidgeshotCore/                    # Local Swift package (pure logic)
│   ├── Sources/RidgeshotCore/
│   │   ├── Models/                    # Match, Shot, Wind, Target, AnimalSpecies
│   │   └── Game/                      # BulletPhysics, WindModel, AnimalPath, Scoring
│   └── Tests/RidgeshotCoreTests/      # `swift test` — domain rules, 108 cases
├── RidgeshotTests/                   # Hosted XCTest bundle: app + Shared/ logic
├── RidgeshotUITests/                 # XCUITests for the app (DEBUG -UITestMode)
├── RidgeshotMessagesUIHost/          # Test-only host for the iMessage UI
├── RidgeshotMessagesUITests/         # XCUITests for the iMessage landing + in-bubble game
├── RidgeshotMessages/                # iMessage extension target
│   ├── MessagesViewController.swift
│   ├── MessagesLandingViewController.swift
│   └── MessageImageBuilder.swift      # Bubble preview art
├── Shared/                           # Code compiled into both app + extension
│   ├── IMessageMatchBridge.swift     # App Group pending-turn storage
│   ├── IMessageScreenshotStub.swift
│   ├── InMessageGameView.swift       # SwiftUI host for in-bubble SceneKit play
│   └── MatchPayloadCodec.swift       # URL / App Group payload codec
├── AppStore/
│   ├── listing.md                    # App Store copy + keywords
│   └── release-checklist.md
├── docs/
│   ├── marketing.md
│   └── appstore-screenshots/
├── Tools/
│   ├── capture_screenshots.sh        # Localized App Store capture rig
│   └── iMessageHarness/              # UI-test harness that drives Messages
├── scripts/
│   ├── coverage-check.sh             # RidgeshotCore line-coverage ratchet
│   ├── l10n-check.sh                 # String Catalog completeness gate
│   ├── asc-leaderboards.swift        # Game Center board provisioning
│   └── generate-icon.swift           # Procedural app icon renderer
└── project.yml                       # XcodeGen config
```

## Building

```bash
# Generate the .xcodeproj
brew install xcodegen
xcodegen generate

# Build for the iOS simulator
xcodebuild -project Ridgeshot.xcodeproj \
           -scheme Ridgeshot \
           -configuration Debug \
           -destination 'generic/platform=iOS Simulator' \
           build

# Install on a booted simulator
xcrun simctl install booted \
  "<derived-data>/Build/Products/Debug-iphonesimulator/Ridgeshot.app"
xcrun simctl launch booted com.blainemiller.ridgeshot
```

Or just open `Ridgeshot.xcodeproj` and hit ⌘R.

### App Store Connect upload

```bash
# Configure your ASC API key at ~/.appstoreconnect/private_keys/AuthKey_<KEY_ID>.p8
# then export:
export ASC_API_KEY_ID=YOUR_KEY_ID
export ASC_API_ISSUER_ID=YOUR_ISSUER_UUID

# Archive + export, then validate / upload the resulting .ipa:
xcodebuild -project Ridgeshot.xcodeproj \
           -scheme Ridgeshot \
           -configuration Release \
           -destination 'generic/platform=iOS' \
           -archivePath build/Ridgeshot.xcarchive \
           archive

xcodebuild -exportArchive \
           -archivePath build/Ridgeshot.xcarchive \
           -exportPath build/export \
           -exportOptionsPlist AppStore/ExportOptions.plist

xcrun altool --upload-app -f build/export/Ridgeshot.ipa \
             --type ios \
             --apiKey "$ASC_API_KEY_ID" \
             --apiIssuer "$ASC_API_ISSUER_ID"
```

Transporter.app accepts the same `.ipa` if you prefer a GUI upload.

### App Store screenshots

```bash
# Raw captures for every listing locale (en-US + the Big 8) on iPhone 6.9",
# iPad 13", and the iMessage app on both — screenshots/<key>/<locale>/.
# Dedicated "Ridgeshot Shots …" simulators; the system language is switched
# per locale so Messages and the status bar match the listing.
./Tools/capture_screenshots.sh
# Frame with Monkr (+ upload to the editable ASC version):
../_shared/update-screenshots.sh --skip-capture --no-upload
```

The iMessage scenes are driven by a standalone UI-test harness
(`Tools/iMessageHarness`, generated with XcodeGen) that opens the
simulator's sample Messages thread and launches the extension; the scene
comes from the extension's `ridgeshotIMessageScreenshotMode` stub.

## Testing

Suites are declared in `soren.config.mjs` and run with Soren
(`node ../_shared/soren/soren.mjs run Ridgeshot [suite…]`):

| Suite | What it runs |
| --- | --- |
| `core` | `swift test` in `RidgeshotCore` — ballistics, scoring, match rules, legacy payload decoding, age-gate policy |
| `coverage` | `scripts/coverage-check.sh` — the same suite with a line-coverage ratchet |
| `ios` | compile gate for the app + iMessage extension (generic simulator) |
| `app` | `RidgeshotTests` on an iPhone simulator — payload codec, iMessage anti-tamper, age-gate service/store, GameSession routing + deep links, Game Center seeding |
| `ui-iphone` / `ui-ipad` | `RidgeshotUITests` scheme on iPhone 17 Pro / iPad Pro 13" — every screen and flow (menu, Settings, tutorial, live shots and their overlays, results, signed-out Game Center fallbacks, iPad layout) plus the iMessage landing states and in-bubble shot via the test-only `RidgeshotMessagesUIHost` |
| `l10n` | `scripts/l10n-check.sh` — every catalog key translated into all 8 languages with matching format specifiers |

The UI tests launch the app with `-UITestMode` (DEBUG builds only — see
`Ridgeshot/UITestMode.swift`): defaults wiped, Game Center signed out,
audio off, a sway-free rifle, a stub age-range requester, and fixed-seed
routes (`-UITestRoute game-solo`, `results`, `deeplink-animals`, …).
Xcode suites keep their DerivedData under
`~/Library/Developer/Xcode/DerivedData/soren-ridgeshot-<suite>` so it
survives a reboot.

## Optional Packs

The core game is free. Optional one-time packs (gear looks and curated ranges, $1.99 each, one free pick, unlocked by Player Won) are documented in [docs/PACKS.md](docs/PACKS.md).

## Capabilities Required

Both targets need these enabled in **Signing & Capabilities** — `xcodegen`
wires the entitlements file, but the App Store Connect provisioning
profile still has to grant them, so open Xcode once after adding any
new capability:

| Target | Capability | Identifier |
|---|---|---|
| Ridgeshot | Game Center | (no identifier) |
| Ridgeshot | App Groups | `group.com.blainemiller.ridgeshot` |
| RidgeshotMessages | App Groups | `group.com.blainemiller.ridgeshot` |
| RidgeshotMessages | iMessage app | (declared via `app-extension.messages` target type) |

The App Group carries the pending-outgoing-turn payload from the main
app back into the iMessage extension so the bubble can close the loop
without a second app launch.

## Game Center Setup

Leaderboards are defined in `AppStore/gamecenter.json` and synced to App
Store Connect with `rocket gc Ridgeshot` (idempotent — creates whatever's
missing). All boards are integer, descending sort, larger-is-better:

| ID | Meaning |
|---|---|
| `ridgeshot.global.wins` | Cumulative turn-based wins |
| `ridgeshot.longest.shot` | Longest scoring shot (yards) |
| `ridgeshot.tenring.count` | Total ten-ring (X) hits |
| `ridgeshot.accuracy.percent` | Lifetime hit-rate × 100 |
| `ridgeshot.season.score` | Rolling season aggregate (1v1 only — solo never posts here) |
| `ridgeshot.solo.bestRound` | Best full SOLO round total — Olympic + Steel Plates only (both score 10-max per shot); 3D Animals (IBO 11-point, age-gated) and Bottle Blast (15-point bottles) keep local personal bests instead (`RidgeshotCore.SoloLeaderboard`) |

(`scripts/asc-leaderboards.swift` is the older standalone provisioning
path; `rocket gc` is the maintained one.)

## Age Gate (3D Animal Targets)

The hunting-style 3D targets are age-gated behind Apple's **Declared Age
Range** API (iOS 26.2+):

- `RidgeshotCore/ContentGate` holds the policy: only a verified 18+
  bracket unlocks animal content; any other bracket, declined sharing, or
  an OS without the API ⇒ the 3D Animals mode doesn't exist (pickers,
  match seeding, auto-match pools, incoming bubbles — everything filters).
  Olympic / Steel Plates / Bottle Blast are inanimate and never gated.
- **Hidden entirely, never locked.** Non-verified users see NO trace of
  animal modes — no locked/disabled picker entries. The single discovery
  path for adults is Settings → **Age Verification** (visible only while
  verification is possible; gone once verified), which runs the one-time
  system age sheet — on success the 3D Animals mode simply appears in the
  pickers.
- `Ridgeshot/AgeGateService` wraps the system request behind the
  `AgeRangeRequesting` protocol (mock-injectable); the verdict is cached in
  the App Group per Apple's guidance, and the iMessage extension reads that
  cache (`Shared/AgeGateStore`) — it never runs the sheet itself.
- **Entitlement.** The main app declares
  `com.apple.developer.declared-age-range` (`Ridgeshot.entitlements`) and the
  matching capability is enabled on the `com.blainemiller.ridgeshot` App ID —
  without both, `requestAgeRange` throws at runtime on device (the build-52
  QA fail). The extension does NOT carry the entitlement: it only reads the
  cached verdict.
- **Failures are surfaced, never cached.** Only real determinations
  (verified / under-18 / declined) persist; a failed request keeps the prior
  state and raises an actionable alert that distinguishes app-config errors,
  "no age range on this Apple Account" (with the Settings path to add one),
  declines, and OS-too-old (`AgeVerificationOutcome` /
  `AgeGatePolicy.feedbackMessage` in RidgeshotCore; raw errors logged via
  os.Logger, category `AgeGate`).
- Incoming animal-target matches a non-verified user can't play are
  **declined with a message** (verify inline on iOS 26.2+); they're never
  silently re-targeted, because both clients derive identical stations from
  the shared `rangeSeed` + `targetMode`.
- Game Center auto-match uses per-mode `playerGroup` pools so a
  non-verified player can't be paired into an animals match.
- Screenshot/demo runs pin the gate with `-ridgeshotAgeGateOverride
  adult|minor` (screenshot routes default to adult so captures match the
  shipping adult experience).

PermissionKit is deliberately **not** integrated: Ridgeshot has no custom
communication features — matchmaking is Apple's system GameKit UI (which
already honours Screen Time communication limits) and iMessage play stays
inside the user's existing conversations.

## Architecture Notes

A few decisions worth flagging:

- **Everything is procedural.** No third-party 3D models, no canned
  audio loops, no licensed fonts, no premade textures. The animals,
  rifle, reticle glass, mountains, vegetation, weather, music bed, and
  app icon are all generated in code at build or scene-construction
  time. The repo stays small and the look stays consistent.
- **One `ArcheryScene` per match, not per shot.** Rebuilding several
  hundred SCN nodes between shots was a visible hitch. The scene
  mutates in place — target position, animal waypoint, wind flag, and
  camera lookAt are the only things that move per turn.
- **Continuous-angle BulletPhysics.** The bullet follows a closed-form
  parabolic arc from 800 m/s muzzle velocity with a 200-yard zero and a
  0.05 wind drag coefficient. There is no auto-snap to a Christmas-tree
  hash. If the player's hold is between two hashes, the bullet lands
  between two hashes. The reticle is a tool, not a guarantee.
- **In-bubble SceneKit for iMessage.** The Messages extension links the
  same `Ridgeshot/Game` SceneKit folder as the host app and hosts the
  shooting flow inside `InMessageGameView` — the recipient takes their
  shot inside the bubble. Returning the turn flips a pending-payload
  flag in the App Group; the extension picks it up on next presentation
  and ships the reply. No URL-scheme redirect for the common case.
- **Reticle illumination is a shader uniform, not a separate node.**
  Toggling red / green / amber recolours the etched glass in place,
  so the FPS cost is constant regardless of choice.
- **`SCNScene` release on a background queue.** Dropping the last
  strong reference on a utility queue keeps the recursive node /
  geometry / material deinit off the SwiftUI route-swap commit.

## Development Notes

- **`xcodegen` regen invalidates provisioning.** When adding a new
  capability, open Xcode once to re-resolve profiles.
- **`SWIFT_TREAT_WARNINGS_AS_ERRORS=YES`** is on for both targets.
- **Strip-xattrs post-compile phase** runs before codesign to clear
  `com.apple.provenance` attributes that iCloud-tracked source files
  pick up — codesign refuses to sign anything tagged with provenance.
- See `CHANGELOG.md` for the version history.

## License

Ridgeshot is free software under the [GNU AGPL, version 3 or later](LICENSE). Copyright (C) Blaine Miller.
The name, icon and artwork are not part of that license: see [TRADEMARKS.md](TRADEMARKS.md).
Third-party parts keep their own licenses: see [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).
Outside contributions need the [contributor agreement](CLA.md).
