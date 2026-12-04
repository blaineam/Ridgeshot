#!/usr/bin/env bash
#
# capture_screenshots.sh — Ridgeshot App Store capture rig (all 9 listing
# locales × iPhone, iPad, iMessage-iPhone, iMessage-iPad).
#
# Writes screenshots/<key>/<locale>/NN-scene.png — each locale dir is that
# locale's COMPLETE set (the uploader deletes before it uploads) — and mirrors
# en-US into screenshots/<key>/ as the base set the .monkr designs embed.
#
# Why it looks like this (each line is a scar):
#   * DEDICATED simulators named for this app — a shared stock sim once
#     captured another app's UI (Luma). Nothing else is installed on them.
#   * The simulator's SYSTEM language is switched per locale (defaults -g +
#     reboot), not just the app's: the iPad status bar prints the date, and
#     Messages' own chrome must match the listing language.
#   * Gameplay scenes are shot ~9 s after launch: that lands inside the
#     scope-picture hold. 16 s (the old locale loop) landed after the engine
#     auto-fired — every localized "scope" shot was the post-shot lane view.
#   * One warm-up launch per locale — the first launch after a language switch
#     is slow and could lose the route or paint a blank first frame.
#   * simctl writes screenshots from the CoreSimulator daemon, which cannot
#     write into ~/Documents — capture to TMPDIR and mv (cap_screenshot).
#
# Usage:
#   ./Tools/capture_screenshots.sh                 # everything
#   ONLY_LOCALES="de-DE ja" ./Tools/capture_screenshots.sh
#   ONLY_DEVICES="iphone" SKIP_IMESSAGE=1 ./Tools/capture_screenshots.sh
#   SKIP_APP=1 ./Tools/capture_screenshots.sh      # iMessage only
#   ONLY_SCENES="02-scope-aim 03-gameplay" ./Tools/capture_screenshots.sh  # retake just these

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

SHARED=""; d="$ROOT"
while [ "$d" != "/" ]; do [ -d "$d/_shared/screenshots" ] && { SHARED="$d/_shared"; break; }; d="$(dirname "$d")"; done
[ -n "$SHARED" ] || { echo "could not locate _shared" >&2; exit 1; }
# shellcheck disable=SC1091
source "$SHARED/screenshots/capture-lib.sh"

BUNDLE_ID="com.blainemiller.ridgeshot"
EXT_BUNDLE="com.blainemiller.ridgeshot.messages"
STUB_KEY="ridgeshotIMessageScreenshotMode"
OUT="${SHOTS_OUT:-$ROOT/screenshots}"
WORK="${RIDGESHOT_SHOT_WORK:-${TMPDIR:-/tmp}/ridgeshot-shots}"   # outside iCloud
APP_DD="$WORK/dd-app"
HARNESS_DIR="$ROOT/Tools/iMessageHarness"
HARNESS_DD="$WORK/dd-harness"
DEMO_NUMBER="+18885551212"   # 555 fiction number (simctl addmedia of a contact hangs on 27 sims)
export CAP_APP_NAME="Ridgeshot"
# 24-hour locales (de, fr, it, pt-BR, es…) print the pinned clock as "09:41";
# the guard only knows "9:41" and would reject every clean frame.
export CAP_STATUSBAR_ALLOW="09:41"

LOCALES="${ONLY_LOCALES:-en-US de-DE es-ES fr-FR it ja ko pt-BR zh-Hans}"

# "<device-type id>|<sim name>|<app key>|<imessage key>|<short>"
DEVICES=(
  "com.apple.CoreSimulator.SimDeviceType.iPhone-18-Pro-Max|Ridgeshot Shots iPhone 18 Pro Max|iphone-6.9|imessage-iphone|iphone"
  "com.apple.CoreSimulator.SimDeviceType.iPad-Pro-13-inch-M5-12GB|Ridgeshot Shots iPad Pro 13-inch (M5)|ipad-13|imessage-ipad|ipad"
)

# "<file slug>|<route>|<settle seconds>"
APP_SCENES=(
  "01-menu|menu|6"
  "02-scope-aim|scope-aim|9"
  "03-gameplay-olympic|game-olympic|9"
  "04-gameplay-animals|game-animals|9"
  "05-results|results|6"
)

# "<file slug>|<extension stub mode>"
# (The bubble-insert stub modes are not used: MSConversation.insert stages
# nothing in the simulator's sample SMS thread on iOS 27, so those frames
# would show an empty conversation.)
IMESSAGE_SCENES=(
  "01-new-challenge|new-challenge"
  "02-take-turn|landing-take-turn"
  "03-gameplay|expanded-gameplay"
  "04-game-over|game-over-bubble"
)

launch_scene() {  # udid route — a launch right after a reboot can bounce (FBS code 4)
  local n=0
  until cap_launch "$1" "$BUNDLE_ID" "$2" ridgeshotScreenshotRoute; do
    n=$((n + 1)); [ $n -ge 3 ] && return 1
    echo "  … launch failed — retrying ($n)" >&2; sleep 5
  done
}

log() { printf '\033[36m▶\033[0m %s\n' "$*"; }

sim_udid() {  # name devicetype -> udid (creates the dedicated sim if missing)
  local name="$1" dtype="$2" udid
  udid=$(xcrun simctl list devices -j | python3 -c "
import json,sys
for devs in json.load(sys.stdin)['devices'].values():
    for d in devs:
        if d['name']=='''$name''' and d.get('isAvailable',True): print(d['udid']); sys.exit()")
  [ -n "$udid" ] || udid=$(xcrun simctl create "$name" "$dtype" "$(cap_pick_runtime)")
  echo "$udid"
}

lang_of() {  # ASC locale -> AppleLanguages value / AppleLocale value
  case "$1" in
    en-US) echo "en en_US" ;;
    zh-Hans) echo "zh-Hans zh_CN" ;;
    pt-BR) echo "pt-BR pt_BR" ;;
    it) echo "it it_IT" ;;
    ja) echo "ja ja_JP" ;;
    ko) echo "ko ko_KR" ;;
    *) echo "${1%%-*} ${1//-/_}" ;;
  esac
}

set_system_language() {  # udid locale — needs a reboot to reach SpringBoard
  local udid="$1" lang locale
  read -r lang locale <<<"$(lang_of "$2")"
  xcrun simctl spawn "$udid" defaults write -g AppleLanguages -array "$lang"
  xcrun simctl spawn "$udid" defaults write -g AppleLocale -string "$locale"
  xcrun simctl shutdown "$udid" >/dev/null 2>&1 || true
  xcrun simctl boot "$udid"
  xcrun simctl bootstatus "$udid" -b >/dev/null
  sleep 3
  cap_clean_statusbar "$udid" "$BUNDLE_ID"
}

build_app() {
  log "building Ridgeshot for the simulator"
  mkdir -p "$APP_DD"
  xcodebuild -project Ridgeshot.xcodeproj -scheme Ridgeshot -sdk iphonesimulator \
    -configuration Debug -destination 'generic/platform=iOS Simulator' \
    -derivedDataPath "$APP_DD" CODE_SIGNING_ALLOWED=NO build >"$WORK/app-build.log" 2>&1 \
    || { echo "app build failed — see $WORK/app-build.log" >&2; exit 1; }
}

build_harness() {
  log "building the iMessage UI-test harness"
  ( cd "$HARNESS_DIR" && xcodegen generate --spec project.yml >/dev/null )
  xcodebuild build-for-testing -project "$HARNESS_DIR/RidgeshotShotHarness.xcodeproj" \
    -scheme RidgeshotShotHarness -destination 'generic/platform=iOS Simulator' \
    -derivedDataPath "$HARNESS_DD" CODE_SIGNING_ALLOWED=NO >"$WORK/harness-build.log" 2>&1 \
    || { echo "harness build failed — see $WORK/harness-build.log" >&2; exit 1; }
}

prepare_sim() {  # udid — clean install (the demo thread is opened per scene)
  local udid="$1"
  cap_boot "$udid"
  xcrun simctl bootstatus "$udid" -b >/dev/null
  xcrun simctl uninstall "$udid" "$BUNDLE_ID" >/dev/null 2>&1 || true
  xcrun simctl install "$udid" "$APP_DD/Build/Products/Debug-iphonesimulator/Ridgeshot.app"
}

capture_app_scenes() {  # udid key locale
  local udid="$1" key="$2" loc="$3" slug route settle
  local dir="$OUT/$key/$loc"
  [ -n "${ONLY_SCENES:-}" ] || rm -rf "$dir"
  mkdir -p "$dir"
  export CAP_EXTRA_LAUNCH_ARGS="$(cap_locale_args "$loc")"
  [ "$loc" = "en-US" ] && export CAP_EXTRA_LAUNCH_ARGS="-AppleLanguages (en) -AppleLocale en_US"
  cap_boot "$udid"
  xcrun simctl terminate "$udid" com.apple.MobileSMS >/dev/null 2>&1 || true
  # The OCR guard knows English status-bar text only; the iPad bar spells out
  # the localized weekday/date ("Mittwoch 23. Sept."), which it rejects.
  # Those frames are checked by eye on the contact sheet instead.
  if [ "$key" = "ipad-13" ] && [ "$loc" != "en-US" ]; then export CAP_STATUSBAR_GUARD=0; else unset CAP_STATUSBAR_GUARD; fi
  # warm-up: first launch after a language switch compiles shaders/caches
  launch_scene "$udid" menu; sleep 8
  for sc in "${APP_SCENES[@]}"; do
    IFS='|' read -r slug route settle <<<"$sc"
    [ -n "${ONLY_SCENES:-}" ] && [[ " $ONLY_SCENES " != *" $slug "* ]] && continue
    local tries=0
    while :; do
      launch_scene "$udid" "$route"
      cap_screenshot "$udid" "$dir/$slug.png" "$settle"
      # A black Dynamic Island pill = a system animation was mid-flight.
      python3 "$ROOT/Tools/island_check.py" "$dir/$slug.png" && break
      tries=$((tries + 1)); [ $tries -ge 3 ] && { echo "  ✗ $slug: island never cleared" >&2; return 1; }
      echo "  … $slug caught the Dynamic Island mid-animation — retaking" >&2
    done
  done
  xcrun simctl terminate "$udid" "$BUNDLE_ID" >/dev/null 2>&1 || true
  unset CAP_EXTRA_LAUNCH_ARGS
}

imessage_one() {  # udid key locale slug mode -> 0 when a frame was kept
  local udid="$1" key="$2" loc="$3" slug="$4" mode="$5"
  local log="$WORK/imsg-$key-$loc-$slug.log" out="$OUT/$key/$loc/$slug.png"
  cap_boot "$udid"
  xcrun simctl spawn "$udid" defaults write "$EXT_BUNDLE" "$STUB_KEY" -string "$mode"
  xcodebuild test-without-building -project "$HARNESS_DIR/RidgeshotShotHarness.xcodeproj" \
    -scheme RidgeshotShotHarness -destination "platform=iOS Simulator,id=$udid" \
    -only-testing:RidgeshotShotUITests/IMessageCaptureUITests/testOpenRidgeshotInMessages \
    -derivedDataPath "$HARNESS_DD" CODE_SIGNING_ALLOWED=NO >"$log" 2>&1 &
  local testpid=$! waited=0 ok=1
  # The test prints RIDGESHOT-OPENED once it has tapped the app, then holds
  # 40 s. Under load the runner can crash/restart before that — then retry.
  while [ $waited -lt 150 ] && kill -0 "$testpid" 2>/dev/null; do
    grep -q RIDGESHOT-OPENED "$log" 2>/dev/null && break
    sleep 2; waited=$((waited + 2))
  done
  if grep -q RIDGESHOT-OPENED "$log" 2>/dev/null; then
    # iPadOS prints the FOREGROUND app's (localized) name in the status bar —
    # here that is Messages, which the guard reads as a leak. The frames are
    # reviewed by eye on the contact sheet instead.
    local guard=1; [ "$key" = "imessage-ipad" ] && guard=0
    CAP_STATUSBAR_GUARD=$guard cap_grab_best "$udid" "$out" 10 16 2 \
      && python3 "$ROOT/Tools/island_check.py" "$out" && ok=0
  fi
  kill "$testpid" >/dev/null 2>&1 || true; wait "$testpid" 2>/dev/null || true
  return $ok
}

capture_imessage_scenes() {  # udid key locale
  local udid="$1" key="$2" loc="$3" slug mode n
  mkdir -p "$OUT/$key/$loc"
  [ -n "${ONLY_SCENES:-}" ] || rm -f "$OUT/$key/$loc/"*.png
  xcrun simctl terminate "$udid" "$BUNDLE_ID" >/dev/null 2>&1 || true
  for sc in "${IMESSAGE_SCENES[@]}"; do
    IFS='|' read -r slug mode <<<"$sc"
    [ -n "${ONLY_SCENES:-}" ] && [[ " $ONLY_SCENES " != *" $slug "* ]] && continue
    log "  iMessage $slug ($mode)"
    n=0
    until imessage_one "$udid" "$key" "$loc" "$slug" "$mode"; do
      n=$((n + 1))
      [ $n -ge 3 ] && { echo "  ✗ $key/$loc/$slug — gave up after 3 tries" >&2; return 1; }
      echo "  … retry $n ($key/$loc/$slug)" >&2
    done
    echo "  → $key/$loc/$slug.png"
  done
  xcrun simctl spawn "$udid" defaults delete "$EXT_BUNDLE" "$STUB_KEY" >/dev/null 2>&1 || true
  xcrun simctl terminate "$udid" com.apple.MobileSMS >/dev/null 2>&1 || true
}

mkdir -p "$WORK"
[ "${SKIP_BUILD:-0}" = "1" ] || build_app
[ "${SKIP_IMESSAGE:-0}" = "1" ] || [ "${SKIP_BUILD:-0}" = "1" ] || build_harness

for entry in "${DEVICES[@]}"; do
  IFS='|' read -r dtype name appkey imkey short <<<"$entry"
  [ -n "${ONLY_DEVICES:-}" ] && [[ " $ONLY_DEVICES " != *" $short "* ]] && continue
  udid="$(sim_udid "$name" "$dtype")"
  log "==== $name ($udid)"
  prepare_sim "$udid"
  for loc in $LOCALES; do
    log "[$short] $loc"
    set_system_language "$udid" "$loc"
    [ "${SKIP_APP:-0}" = "1" ] || capture_app_scenes "$udid" "$appkey" "$loc"
    [ "${SKIP_IMESSAGE:-0}" = "1" ] || capture_imessage_scenes "$udid" "$imkey" "$loc"
  done
  # leave the sim in English so the next run starts from a known state
  set_system_language "$udid" en-US
  cap_clear_statusbar "$udid"
  xcrun simctl shutdown "$udid" >/dev/null 2>&1 || true
done

# base (en-US) sets = what the .monkr designs embed
for key in iphone-6.9 ipad-13 imessage-iphone imessage-ipad; do
  [ -d "$OUT/$key/en-US" ] || continue
  find "$OUT/$key" -maxdepth 1 -name '*.png' -delete
  cp "$OUT/$key/en-US/"*.png "$OUT/$key/"
done
log "done — raw sets under $OUT/<key>/<locale>/"
