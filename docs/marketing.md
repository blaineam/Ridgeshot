# Ridgeshot — App Store Marketing Copy

Everything App Store Connect's listing needs, in the order ASC asks for it.
Copy/paste-ready. Character counts noted where Apple enforces limits.

---

## App Name (30 char max)

```
Ridgeshot
```

**7 / 30**

## Subtitle (30 char max)

Three candidates, pick whichever resonates:

```
1v1 Compound Bow Archery
```
**24 / 30** — straightforward, keyword-rich.

```
Pin the Line. Win the Match.
```
**28 / 30** — playful, on-brand.

```
Compound Archery, Bubble by Bubble
```
**33 / 30** — too long, but holds for context.

**Recommended:** `1v1 Compound Bow Archery`

## Promotional Text (170 char max)

```
Trade arrows with friends one bubble at a time. Real compound-bow pins, lateral wind, sway under tension. Pass-and-play, iMessage, Game Center — your move.
```

**163 / 170**

> Promotional text is editable without resubmitting a binary — use it to push
> seasonal moments (e.g. "End-of-year tournament — climb the leaderboard")
> after launch.

## Description (4000 char max)

```
Ridgeshot is real 1v1 compound-bow archery for iPhone and iPad. No tap-to-fly.
No quiver props. Just pins, wind, and a held breath at full draw.

EVERY ARROW MATTERS

Pick the right pin for the distance. Read the wind off the lane flag. Hold
steady, fight the sway, find the line. Release early and you'll be forgiving;
hold for the perfect moment and the bow starts to shake — your call.

REAL COMPOUND-BOW MECHANICS

• Five-pin compound sight at 20, 30, 40, 50, and 60 yards
• Pin spacing physically calibrated to the bow's actual angular drop
• Lateral wind compensation with a rotating direction arrow + lane flag
• Sway under tension: random anchor, brownian drift, fatigue jerks
• Hold past six seconds and the engine auto-releases — usually a miss
• Continuous bow-angle physics — pin choice = elevation, no hidden tricks

TWO TARGET STYLES

• Olympic 10-ring boss for the classic feel
• 3D animal targets — whitetail, turkey, boar — with painted kill zones
  and proper heart-shot scoring

A LIVING RANGE

Every match takes you to one of four scene themes — pine forest, alpine
meadow, coastal bluff, or desert canyon — at one of four times of day, and
under clear / rain / snow weather. Grass bends in the wind. Trees stretch
into a tree-wall silhouette behind the target. The sky picks up the time of
day. SceneKit, not a backdrop image.

THREE WAYS TO COMPETE

• Pass-and-play — two shooters, one device, per-arrow handoff screen
• iMessage — send a Ridgeshot bubble, take one arrow, send it back. Each
  turn is a single arrow, like a Wordle group chat with a compound bow
• Game Center — quick-match or invite, asynchronous turn-based 1v1,
  push notifications when it's your shot

GLOBAL LEADERBOARD

Every online win submits to the Ridgeshot wins leaderboard. Climb the global
ranks one bubble at a time.

UNIVERSAL & POLISHED

• Built for iPhone and iPad
• Imperial or metric units
• Customizable bow colour per player
• Procedural soundtrack, one track per scene theme
• Granular haptics throughout the draw, full-draw, and release cycle
• Optional first-launch tutorial with a practice shot
• No ads. No tracking. No in-app purchases. No subscriptions.

If you've ever picked up a compound bow at a range and wondered why no
mobile game gets it right — this one's for you.
```

**~2,100 / 4,000**

## Keywords (100 char max, comma-separated)

```
archery,bow,compound,1v1,turn based,wind,target,game center,imessage,sports,animal,olympic,multiplayer
```

**100 / 100** ← tight, optimized for archery + multiplayer / turn-based discovery

> Notes:
> - Singular forms — Apple expands plurals automatically.
> - `game center` (no hyphen) matches Apple's own naming.
> - `compound` doubles for compound-bow + math-curious queries.
> - Avoid the word **arrow** — it's redundant given `archery` + `bow` and
>   would eat a character slot.

## Support URL

```
https://wemiller.com/apps/ridgeshot/
```

## Marketing URL (optional)

```
https://wemiller.com/apps/ridgeshot/
```

## Privacy Policy URL

```
https://wemiller.com/privacy/
```

## Copyright

```
© 2026 Blaine Miller
```

## What's New (4000 char max, per version)

```
Welcome to Ridgeshot 1.0.

• Real compound-bow archery with five-pin sight (20–60 yd)
• Olympic and 3D animal targets
• Pass-and-play, iMessage, and Game Center turn-based 1v1
• Atmospheric SceneKit range — four themes, four times of day, three weather
• Global wins leaderboard on Game Center
• iPhone + iPad universal, portrait, no ads, no tracking

Aim true.
```

---

## Categories

| Slot | Value |
|---|---|
| Primary category | Games |
| Subcategory 1 | Sports |
| Subcategory 2 | Simulation |

## Age Rating

**4+** — no objectionable content. Target archery; animals are 3D stylized
deer/turkey/boar (no blood, no graphic detail).

## Content Rights

No third-party content. All assets generated or original.

## Game Center

- Enabled.
- Leaderboard: **Ridgeshot Wins** (id `ridgeshot.global.wins`).
  - Score format: integer
  - Sort: descending (higher is better)

## Pricing & Availability

- Paid app — one-time purchase
- Available in all territories
- Family Sharing: **on**

## Screenshots Checklist

Required sizes (each in portrait):

| Device | Resolution | Notes |
|---|---|---|
| iPhone 6.9" (iPhone 17 Pro Max / iPhone 16 Pro Max) | 1320 × 2868 | Required |
| iPhone 6.7" (iPhone 14/15 Plus / 15 Pro Max) | 1290 × 2796 | Required if 6.9" missing |
| iPad Pro 13" (M4) | 2064 × 2752 | Required for iPad |
| iPad Pro 12.9" (gen 6) | 2048 × 2732 | Accepted as fallback |

Use `./scripts/capture-appstore-previews.sh` to generate these from the iOS
Simulator. Apple will reuse the iPhone 6.9" set for smaller iPhones if no
device-specific shots are provided.

### Suggested screenshot order

1. **Hero** — full-draw on the bullseye, peep ring + pins visible, distance
   chip showing yardage. Title overlay: "Pin the Line."
2. **Sway** — full-draw with a clear lateral drift; subtitle "Hold steady."
3. **3D Animals** — broadside whitetail with painted kill zones at distance.
4. **iMessage** — the bubble in a conversation + the "Take my turn" CTA.
5. **Game Center** — the waiting-for-opponent overlay or a match in the lobby.
6. **Atmospheric range** — coastal bluff at sunset, peep ring around the
   target.

### App Preview Video (optional)

15–30 seconds, portrait, no music if you want Apple's autoplay-with-sound-off
preview to look clean. Record on-device using the Simulator's screen
recording (⌘R) or QuickTime → New Movie Recording → device source.

---

## Review Notes (for App Review)

```
Demo account: Game Center sign-in is OS-level — please review using your own
sandbox account on a signed-in test device.

iMessage round-trip relies on the App Group `group.com.blainemiller.ridgeshot`
being shared between the main app and the RidgeshotMessages extension. Both
targets have the entitlement enabled.

The "Waiting for opponent" overlay shows after a Game Center arrow is fired
and before GKLocalPlayerListener delivers the opponent's response. This is
expected — Ridgeshot is one-arrow-per-turn, so each tap of "release" ends the
local turn and hands off via endTurn(withNextParticipants:turnTimeout:match:).

Quick smoke test path:
1. Launch → Pass-and-play → Classic → Send Challenge
2. Take an arrow — bow rises, peep ring + pins visible, release fires the
   arrow and the score popup confirms
3. Pass screen shows the opponent's bow colour, tap "I'm Ready"
4. Repeat until the match ends; the Results screen shows totals
```
