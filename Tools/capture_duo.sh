#!/usr/bin/env bash
#
# Captures Ridgeshot on the iPhone Duo — the COVER panel (1398x2034) and the INNER panel
# (2853x2007 landscape when unfolded) — App Store slot APP_IPHONE_DUO.
# Mirrors the main-app iPhone leg of Tools/capture_screenshots.sh (same routes, settle times,
# launch arguments, clean 9:41 status bar). The iMessage extension legs are NOT mirrored.
#
# PRECONDITION: two booted iPhone Duo simulators, one folded (cover live) and one unfolded
# (inner live). A fresh boot always comes up folded and the fold cannot be scripted, so unfold
# one in Xcode's device hub once; this script never boots, reboots or shuts a Duo sim down (that
# would drop the posture). So, unlike capture_screenshots.sh, there is NO system-language switch
# + reboot: per-language sets use launch arguments only (-AppleLanguages/-AppleLocale).
# See _shared/screenshots/capture-lib.sh (cap_duo_*).
#
# Output: screenshots/iphone-duo-cover/ and screenshots/iphone-duo-inner/ (+ <locale>/ when
# CAP_LOCALES is set, e.g. CAP_LOCALES=big8 or a space list). CAP_SKIP_CLEAN=1 keeps existing frames.
# Usage: ./Tools/capture_duo.sh
set -euo pipefail

PROJECT_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$PROJECT_ROOT"
# shellcheck disable=SC1091
source "$PROJECT_ROOT/../_shared/screenshots/capture-lib.sh"

BUNDLE_ID="com.blainemiller.ridgeshot"
export CAP_APP_NAME="Ridgeshot"
# 24-hour locales print the pinned clock as "09:41"; the guard only knows "9:41".
export CAP_STATUSBAR_ALLOW="09:41"
export CAP_STATUSBAR_STRIP=0.032   # wide panels: keep the OCR leak band shallow
OUT_DIR="$PROJECT_ROOT/screenshots"

# "<file slug>|<route>|<settle seconds>" — identical to APP_SCENES in capture_screenshots.sh
# (gameplay is shot ~9 s after launch, inside the scope-picture hold).
SCENES=(
    "01-menu|menu|6"
    "02-scope-aim|scope-aim|9"
    "03-gameplay-olympic|game-olympic|9"
    "04-gameplay-animals|game-animals|9"
    "05-results|results|6"
)

cap_duo_prepare "Ridgeshot.xcodeproj" "Ridgeshot" "$BUNDLE_ID" \
    "$HOME/Library/Developer/Xcode/DerivedData/ridgeshot-shots-duo"

# Each screen is shown ONCE, opened (inner) or folded (cover) — the plan lives in .local-screenshots.conf
# (DUO_PLAN=(01:inner 02:cover ...)); only the planned panel is captured for each scene.
# shellcheck disable=SC1091
source "$PROJECT_ROOT/.local-screenshots.conf"
plan_posture() { local e; for e in "${DUO_PLAN[@]}"; do [ "${e%%:*}" = "$1" ] && { echo "${e##*:}"; return; }; done; }

launch_scene() {  # udid route — a launch can bounce (FBS code 4); retry
    local n=0
    until cap_launch "$1" "$BUNDLE_ID" "$2" ridgeshotScreenshotRoute; do
        n=$((n + 1)); [ $n -ge 3 ] && return 1
        echo "  … launch failed — retrying ($n)" >&2; sleep 5
    done
}

for POSTURE in cover inner; do
    [ "${CAP_SKIP_CLEAN:-0}" = 1 ] || rm -rf "$OUT_DIR/iphone-duo-$POSTURE"
    mkdir -p "$OUT_DIR/iphone-duo-$POSTURE"
done

capture_locale() {  # capture_locale <locale or "" for the English base>
    local locale="$1" entry file route settle nn posture udid dir args
    args="-AppleLanguages (en) -AppleLocale en_US"
    [ -n "$locale" ] && [ "$locale" != "en-US" ] && args="$(cap_locale_args "$locale")"
    echo "  — ${locale:-en-US}"
    # Warm-up once per posture (first launch is slow and could paint a blank first frame).
    for POSTURE in cover inner; do
        udid="$(cap_duo_udid "$POSTURE")"
        CAP_EXTRA_LAUNCH_ARGS="$args" launch_scene "$udid" menu; sleep 8
    done
    for entry in "${SCENES[@]}"; do
        IFS='|' read -r file route settle <<<"$entry"
        nn="${file%%-*}"; posture="$(plan_posture "$nn")"
        [ -n "$posture" ] || { echo "  ✗ $file is not in DUO_PLAN" >&2; return 1; }
        udid="$(cap_duo_udid "$posture")"
        dir="$OUT_DIR/iphone-duo-$posture"; [ -n "$locale" ] && dir="$dir/$locale"; mkdir -p "$dir"
        cap_terminate_foreign "$udid" "$BUNDLE_ID"
        CAP_EXTRA_LAUNCH_ARGS="$args" launch_scene "$udid" "$route"
        cap_duo_shot "$posture" "$dir/$file.png" "$settle"
    done
}

capture_locale ""
for LOCALE in $(cap_locales); do capture_locale "$LOCALE"; done
for POSTURE in cover inner; do xcrun simctl terminate "$(cap_duo_udid "$POSTURE")" "$BUNDLE_ID" >/dev/null 2>&1 || true; done
echo "✓ Duo captures: $OUT_DIR/iphone-duo-{cover,inner}"
