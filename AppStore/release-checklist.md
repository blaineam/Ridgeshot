# Ridgeshot release checklist

## Once before first build

- [ ] App Store Connect → create new app with bundle ID `com.blainemiller.ridgeshot`
- [ ] App Store Connect → Game Center → enable, create leaderboard `ridgeshot.global.wins`
- [ ] Apple Developer → register the bundle ID, enable Game Center + App Groups (no group needed yet but reserve `group.com.blainemiller.ridgeshot`)
- [ ] Set Team ID in `project.yml` and regenerate
- [ ] App icon is `Ridgeshot/AppIcon.icon` (Icon Composer), one file for every size and platform
- [ ] Add Messages icon set to `RidgeshotMessages/Assets.xcassets/iMessage App Icon.stickersiconset`
- [ ] Add Launch background color to `Ridgeshot/Assets.xcassets/LaunchBackground.colorset`

## Each release

- [ ] Bump `MARKETING_VERSION` in `project.yml`
- [ ] Bump `CURRENT_PROJECT_VERSION`
- [ ] `xcodegen generate`
- [ ] Archive on a release-signed device (Game Center requires real device for sandbox testing)
- [ ] Validate, upload, submit
- [ ] Update [listing.md](listing.md) "What's New" copy

## Smoke test before submitting

- [ ] Pass-and-play full match end-to-end on a real device
- [ ] Online match between two test Apple IDs through Game Center sandbox
- [ ] Send a match from iMessage and complete a turn
- [ ] Rematch flow
- [ ] Leaderboard view opens and shows the local win count
