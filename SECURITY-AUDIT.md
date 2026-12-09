# Security Audit

- **Last audit:** 2026-12-09 (AI-assisted, Claude, iterative loop)
- **Audited commit:** 9e43f2ac2c8d02d720320be292779218e73d70c2 (main at audit start)
- **Result:** owner action pending (fixes unbuilt; see QA list)
- **Method:** see AUDIT-PROMPT.md template (checklist + fix-until-clean loop); static review only, no builds run

## Findings fixed
| # | Severity | Area | Summary |
|---|----------|------|---------|
| 1 | High | Cross-play wire | `ShotSegment(wire:)` called `Int()` on peer doubles: `1e300`/NaN traps, remote crash by any room peer |
| 2 | High | Cross-play replay | Unbounded segment `n` with no begin action spun forever on the main actor (remote hang); script length/ticks now capped, non-finite or huge aim rejected |
| 3 | High | Match decode | `endIndex`/`shotIndex` unchecked: `Int.max` overflow or negative index trapped in `MatchEngine.currentStation` / `ShotNet.shotSeed` (reachable via any `ridgeshot://match?payload=` link, bubble, GC data, relay). Decode now range-checks; engine uses overflow-safe math |
| 4 | Medium | Leaderboards | Opponent-authored payload could carry forged local-player shots (score, distance) that feed Game Center season/accuracy boards; shot scores/geometry/counts now bounded |
| 5 | Medium | Codec | `MatchPayloadCodec` had no input or output size limits (LZFSE 8x expansion on arbitrary link data); capped |
| 6 | Low | Decode | Unbounded player/id strings and relay JSON text; truncated/capped. `Scoring.olympicScore` NaN trap guarded |

Regression tests: `RidgeshotCore/Tests/RidgeshotCoreTests/HostilePayloadTests.swift` (not yet run).

## Accepted risks (do not re-raise)
See `knox.config.mjs` acceptedRisks (no payload authentication, legacy raw-JSON fallback, peer can cheat own score, local defaults, no backend, screenshot launch-arg overrides). Note: the persisted-defaults read of `ridgeshotIMessageScreenshotMode`/`ridgeshotScreenshotRoute` is only writable by the device owner; left as is because the capture scripts rely on it.

## Owner action required
- Relay-side auth, room size, message size/rate limits and origin checks live in the Tether repo (`TetherKit`, relay worker, web client); not in this repo and not audited here. `project.yml` depends on `../Tether/swift/TetherKit` by local path, so a clean checkout cannot build; consider pinning.
- No `SECURITY.md`/Dependabot/CI workflows exist (private repo, Xcode Cloud + local archive). Optional.
- Pre-existing uncommitted PNG changes in the live checkout were left untouched.

## History
| Date | Commit | Passes | Result |
|------|--------|--------|--------|
| 2026-12-09 | see branch sec-audit-2026-12 | 2 | fixes applied, unbuilt |
