# Ridgeshot packs

Optional one-time packs. Core stays free; nothing here is consumable, timed, ad-funded or pay-to-win.
Template: Tilebreak `game-packs`; Player Won via `_shared/MillerSuite`.

## Products (non-consumable, $1.99, family shareable)

| Pack | Product id | Kind | Contents |
|---|---|---|---|
| Rifle Stocks | `com.blainemiller.ridgeshot.pack.stocks` | gear | Walnut, Carbon, Gold, Teal, Copper stock finishes |
| Tracers | `...pack.tracers` | gear | Orange, Teal, Pink, Gold, Cyan tracer colours |
| Distance Ladder | `...pack.ladder` | range | 100 to 800 yd in eight rungs, calm |
| Crosswind Course | `...pack.crosswind` | range | 400 yd, wind swinging both ways, building |
| Steel Run | `...pack.steelrun` | range | steel plates walking back, 200 to 700 yd |
| Nightfall | `...pack.nightfall` | range | forest at night, four distances |

Free forever (unchanged): every scene, target mode, tracer white/amber/green/red/blue, the rifle slot colours, every leaderboard. Ridgeshot has no animal targets, so no age-gated pack.

## Access (`RidgeshotCore/Packs`, pure and unit-tested)

`unlocked = bundleActive (Player Won) || owned || freeClaim`.

- **Free pick:** `FreeClaimLedger` over keychain + iCloud key-value store; once, never changed, not wasted on an owned pack, self-healing across stores.
- **Grandfathering:** `AppTransaction.originalAppVersion < PackAccess.firstPaidBuild` is recorded (`PackStore.isLegacyBuyer`) but unlocks no pack: every existing feature stays free, every new pack costs everyone. **Set `firstPaidBuild` = highest ASC build + 1 before release.**
- **Multiplayer:** only the creator is checked (`PackAccess.canStartMatch`, in `GameSession.effectiveRange`/`rangeForNewMatch`). `Match.rangePack` travels with the match; joiners and incoming iMessage/Game Center/friend matches are never gated. Unknown slugs fall back to the random range.
- **Leaderboards:** a range match has `countsForGlobalBoards == false`: no Game Center, no cumulative stats; local best per pack and format (`GameSession.rangeBests`).
- **Gear fallback:** a locked saved tracer/finish falls back (amber / standard stock) without overwriting the choice (`GearCatalog`). `PackUnlockCache` (shared App Group defaults, so the iMessage extension reads it) lets match creation and the iMessage extension read the set without StoreKit. Random opponent colours are always free ones.

## App layer

`Ridgeshot/Store`: `PackStore` (StoreKit 2, offline cache, `Transaction.updates`, refresh on foreground), `PlayerWonBridge` (MillerSuite `SuiteAccess`, bundled Apple Root CA G3, keychain group `8ZVSPZYSVF.com.blainemiller.suite`), `FreeClaimStorages`. UI: `UI/Store/PackSheet.swift`, range chips in `MainMenuView`, gear rows and a Packs row in `SettingsView`. Support note (`SuiteCopy.supportNote`) is in all 9 locales. Local StoreKit config: `Ridgeshot.storekit` (packs only; Player Won products come from ASC).

## Adding a pack

Append a `PackID` case, a `RangeCatalog`/`GearCatalog` definition, a title/detail/symbol in `PackSheet.swift`, strings in the 9 locales, a `.storekit` product, an ASC product via `create-iap.mjs`. The validator test (`RangeCatalogTests`) checks distances, wind and animal flags.

## Testing

`core` (PackTests), `unit-ios` (PackStoreTests, BulletTrailColor tests), `ui-iphone`/`ui-ipad` (PackUITests, hermetic mode runs unlocked, `-RidgeshotUITestFree 1` shows the free app), `l10n`.

## Release checklist (not done in this branch)

IAP creation, `firstPaidBuild`, iCloud key-value capability on the App ID, suite subscription products in ASC, store copy labelling paid features (2.3.2), then rocket submit + `rocket price ridgeshot free` together. CloudKit sharing of the Player Won entitlement is not wired (needs the shared container entitlement); keychain-group sharing is.
