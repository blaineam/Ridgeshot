# Ridgeshot — App Store listing kit

Copy/paste-ready text for App Store Connect. All copy is original, no IP entanglements.

---

## Names

- **App Name (30 chars max):** `Ridgeshot`
- **Subtitle (30 chars max):** `Compound bow 1v1 duels`
- **Promotional Text (170 chars):** `Tap, hold, hold steady, loose. Read the wind. Pick the right pin. First to 30 wins — alone, online, or right inside iMessage with a friend.`

## Category

- Primary: **Games → Sports**
- Secondary: **Games → Simulation**

## Age rating

4+ — no violence, no animal harm (animal targets are stylised foam blocks like a 3D archery range).

## What's New (1.0.0)

```
Welcome to Ridgeshot.

• 1v1 turn-based archery duels — pass-and-play, Game Center online, or right in iMessage
• Compound-bow sight zoom with four pin yardages
• Realistic wind + arrow trajectory across four scenic ranges
• Olympic ring boss + 3D foam animal targets
• Procedural soundtrack — every match has its own ambient feel
```

## Description (4,000 char max)

```
Ridgeshot is the easiest way to settle anything between two friends with a bow.

Hold to draw. Zoom into your compound-bow sight. Line up the right pin for the
distance, read the flag for the wind, and breathe — the longer you hold, the
more your finger sways. Lift to loose.

It's archery the way it actually feels.

A MATCH IS QUICK.
Three formats, the longest is twelve minutes. You and your opponent alternate
arrows, each on their own range, each fighting the same wind. First to thirty
points wins. Tie and we go to sudden death.

THREE WAYS TO PLAY.
• Pass-and-play on one device — perfect for kitchen-table tournaments.
• Online through Game Center — Apple matchmakes you in seconds. No accounts,
  no servers, no sketchy logins.
• Inside iMessage — start a match from any thread, your opponent takes their
  turn right in the bubble. The match keeps living in your messages until
  someone wins.

REAL ARCHERY MECHANICS.
• Four pins zeroed at 20, 30, 40, and 50 yards. Pick the right one or watch
  your arrow drop.
• Arrow drift from crosswind, head-wind drag, and gravity calculated
  per-shot.
• Sway grows the longer you hold at full draw. Overdraw and your shot is
  blown.

FOUR LOCATIONS.
Alpine meadow, desert canyon, forest clearing, coastal bluff. Each scene
shifts the light, the wind feel, and the terrain underfoot.

OLYMPIC AND 3D TARGETS.
Hit the gold ring on the classic 10-ring boss, or stick the kill-zone on
stylised foam whitetail, elk, and boar — same scoring conventions as IBO
3D archery.

PROCEDURAL EVERYTHING.
The music doesn't loop the same way twice. The wind never blows the same
direction twice in a row. Every match is its own.

NO ADS. NO SUBSCRIPTIONS. NO IAP.
One purchase, every feature, forever.

Privacy: Ridgeshot uses Game Center for online matchmaking and the global
leaderboard. We don't run servers. We don't collect telemetry. We can't
see your matches.

Built for iPhone and iPad, iOS 17 or later.
```

## Keywords (100 chars max, comma separated)

```
archery,bow,compound,target,olympic,1v1,turn,bowhunt,arrow,wind,sport,pvp,duel,imessage,gamecenter
```

## Support URL

`https://ridgeshot.app/support`  *(set up a one-pager — GitHub Pages is fine)*

## Marketing URL

`https://ridgeshot.app`

## Privacy policy URL

`https://ridgeshot.app/privacy`

## In-App Purchases

None. Premium app, ship for $2.99 or $3.99.

## Game Center

- Enable Game Center.
- Leaderboard:
  - ID: `ridgeshot.global.wins`
  - Reference Name: `Wins`
  - Format: Integer
  - Sort: High to low
  - Score Range: 0 — 999999
- Achievement ideas for v1.1:
  - "Robin Hood" — split your own arrow in a single end
  - "Bullseye Run" — five tens in a row
  - "Wind Whisperer" — win a match with ≥6 m/s average wind
  - "Sudden Death Hero" — win the sudden-death end

## Screenshots (6.7" iPhone, 1290 × 2796 px)

Six screens. Use the in-app screenshot mode (debug menu) to capture clean.

1. **Hero — full draw.** Player at full draw, sight zoom in, sway visible. Headline overlay: "Hold steady. Pick your pin."
2. **Hit confirmation.** Target close-up with arrow in the 10 ring. Headline: "Score Olympic gold or stick the kill zone."
3. **Wind in play.** Wide range with flag rippling. Headline: "Read the wind or eat the dirt."
4. **3D animal target.** Foam whitetail in forest clearing. Headline: "Olympic + 3D — same wind, different game."
5. **Online match.** Two-player score panel + Game Center dialog. Headline: "Online in seconds. No servers."
6. **iMessage extension.** Bubble preview in a Messages thread. Headline: "Take your turn right in iMessage."

## App Preview (video, 15–30s)

Suggested cut:
- 0:00 Logo punch with bowstring twang
- 0:01 Tap, draw, zoom-to-sight
- 0:05 Pin selection
- 0:07 Arrow flies, hits gold ring (cheer)
- 0:12 Cut to 3D elk target, hit kill zone
- 0:17 Cut to score 28-28, last arrow
- 0:22 Final arrow, win frame, "RIDGESHOT" lockup

## Press kit one-liner

> Ridgeshot is a 1v1 archery duel for iOS — read the wind, hold steady, beat your friend. No ads, no servers, plays right in iMessage.

## App icon brief

- 1024 × 1024 PNG, no transparency, no rounded corners.
- Composition: dark navy backdrop, a single archery-target gold center with a thin recurve-bow silhouette overlapping the right edge. Subtitle absent — icon = recognizable at home-screen size.
- Brand orange (#FFA500) accents only.

## Localization (phase 2)

Ship 1.0 English-only. Day-90 plan: French, German, Spanish, Portuguese, Japanese. All strings live in `Ridgeshot/Ridgeshot/Resources/Localizable.strings` (add when shipping localization PR).
