# Ridgeshot — Internal Marketing Brief

The positioning document for Ridgeshot 1.0. Use this to brief writers,
producers, and PR — and as the source of truth for social/press copy.

---

## Elevator Pitch

Ridgeshot is a long-range marksman simulator for iPhone and iPad that
treats the rifle scope like an Olympic instrument. You look through a
second-focal-plane illuminated Christmas-tree reticle at targets from 100
to 800 yards — concentric competition rings and 3D animated wildlife
moving through dense, dusk-lit wilderness. Range, hold, wind, breath.
There is no aim-assist and no auto-fire. There is the reticle, the bullet,
and your patience. A full iMessage extension lets two players pass an
entire match through a Messages conversation, one shot per bubble.

## Target Audience

**Primary — the precision-curious sportsman (25–55).**
Hunters, club-range shooters, biathlon viewers, and people who watched the
Olympic shooting events and wondered what those reticles actually do.
They want a mobile experience that respects how long-range shooting
actually works: range, MILs, wind, holdover. They do not want a tactical
power-fantasy. They will pay for an honest tool.

**Secondary — the patient-game player (18–45).**
The Wordle / chess.com / Golf Clash demographic who already runs
turn-based matches inside iMessage threads. They like the social ritual of
a slow back-and-forth. The iMessage extension is the doorway, and the
deep ballistics are the reason they stay.

## Key Features

- Long-range rifle marksman simulation from 100 to 800 yards
- Second-focal-plane illuminated reticle (red / green / amber)
  with adjustable brightness
- Christmas-tree subtension for elevation **and** windage holds
- Honest ballistics — 800 m/s muzzle velocity, 200-yard zero, MIL-based
  holdovers, real drop past 300 yards
- Olympic-style concentric-ring targets for competition discipline
- 3D animated wildlife — whitetail deer, elk, pronghorn, wild boar —
  that walk through procedurally generated wilderness scenes
- Forest-and-brass aesthetic: charcoal forest greens, copper / brass
  accents, dusk silhouette ridgelines
- Full iMessage extension — entire match playable in a Messages bubble
- 5 Game Center leaderboards: global wins, longest confirmed shot
  (meters), season high score, rolling accuracy %, Olympic 10-ring hits
- Procedural everything: SceneKit-generated rifle, scope, animals,
  scenery; AVAudioEngine procedural rifle SFX and frontier-feel music
- Universal iPhone + iPad, iOS 17+
- No ads, no tracking, no IAP, no subscriptions
- No human targets, no real-world weapon instruction, no glorification

## Differentiators

| What others ship | What Ridgeshot does instead |
|---|---|
| Tactical / military framing, kill-cam glamour | Olympic-marksman framing — discipline, patience, breath |
| Aim-assist, auto-zero, magnetic crosshairs | Honest MIL holdovers on a Christmas-tree reticle, no assist |
| Static photo backdrops | Procedural SceneKit wilderness with walking 3D wildlife |
| Generic crosshair | Second-focal-plane illuminated reticle with selectable colour and brightness |
| Multiplayer as a separate lobby screen | The entire match plays inside an iMessage bubble |
| Licensed real firearm brands | Generic, stylized hardware — no IP entanglements |
| Loot boxes / unlocks / season passes | One-time purchase, no IAP, no tracking |
| Sampled stock audio | AVAudioEngine procedural rifle report and procedural soundtrack |

The three things to lean on in any single sentence about Ridgeshot:
**the Christmas-tree reticle, the walking wildlife, the in-bubble 1v1.**

## Social Media One-Liners

Five ready-to-post lines. Each works standalone on X, Threads, Bluesky,
or as an Instagram caption.

1. Range it. Hold it. Squeeze it. Ridgeshot is the long-range marksman
   sim that treats your iPhone scope like an Olympic instrument. Out now.

2. The Christmas-tree reticle is doing the work. You just have to read it.
   Ridgeshot, available on the App Store.

3. Whitetail at 540 yards, walking left to right, light wind out of the
   aspens. What's your hold? Try it in Ridgeshot.

4. The first long-range rifle game where the whole 1v1 lives inside a
   Messages bubble. One shot, one bubble, one winner. Ridgeshot.

5. No aim-assist. No auto-zero. No human targets. Just MILs, wind, and
   the patience to wait for the broadside. Ridgeshot on iOS.

## Press One-Pager

**What it is.** Ridgeshot is a long-range rifle marksman simulator for
iPhone and iPad. It places the player behind a second-focal-plane
illuminated scope with a Christmas-tree subtension reticle, looking out at
targets between 100 and 800 yards in procedurally generated dusk
wilderness scenes. Half the targets are Olympic-style concentric rings;
half are 3D animated wildlife — whitetail, elk, pronghorn, wild boar —
that walk through the scene and have to be led.

**Why it is interesting.** Three reasons:

1. **The reticle is the gameplay.** Most mobile shooters give you a
   crosshair and an aim-assist. Ridgeshot gives you a real Christmas-tree
   subtension and asks you to read it. The hold ticks correspond to
   honest MIL drop on an 800 m/s round zeroed at 200 yards, so the same
   mental model that works at a club range works in Ridgeshot.

2. **Multiplayer lives in iMessage.** The full game — not a preview, not
   a thumbnail — plays inside a single Messages bubble. Two players can
   pass a match across a week of texting, one shot per turn. This is the
   "Wordle group chat" pattern applied to long-range shooting, and as far
   as we can tell no other shooting game has shipped it.

3. **It is procedural top to bottom.** Rifle, scope, animals, wilderness,
   rifle report, soundtrack — all generated in code with SceneKit and
   AVAudioEngine. No third-party assets, no canned loops, no licensed
   firearms. That means every match is its own evening on the ridge.

**Who built it.** Ridgeshot is built by Blaine Miller (wemiller.com), an
independent iOS / macOS developer who ships small, self-contained,
no-tracking apps. Ridgeshot is built on the same procedural-everything
engine pattern as his archery game Pinline, and shares that game's
no-IAP, no-ads, one-time-purchase model.

**Availability.** iOS 17 and later, iPhone and iPad, App Store worldwide.
12+ rating. One-time purchase. No ads, no tracking, no in-app purchases,
no subscriptions.

**Press contact.** press@wemiller.com
**Marketing site.** https://wemiller.com/apps/ridgeshot/

## Stack

| Layer | Choice | Why |
|---|---|---|
| Language | Swift 5.10 | First-class iOS, Sendable concurrency, modern strict-concurrency-clean codebase |
| Minimum OS | iOS 17 | SwiftUI Observable, modern SceneKit features, current Game Center API surface |
| 3D | SceneKit | First-party, procedural geometry friendly, no runtime asset pipeline |
| Audio | AVAudioEngine (procedural) | Rifle report + frontier music synthesized at runtime — no sample licensing, smaller binary |
| Multiplayer (real-time) | iMessage extension | The whole match plays in-bubble; conversations are the lobby |
| Multiplayer (async) | Game Center | 5 leaderboards, OS-level identity, no servers to run |
| Devices | Universal iPhone + iPad | One binary, adaptive layout; iPhone portrait, iPad all orientations |
| Monetization | Paid up-front | No ads, no IAP, no subscriptions, no tracking |
| 3rd-party assets | None | All geometry / audio / copy generated or original |
</content>
</invoke>
