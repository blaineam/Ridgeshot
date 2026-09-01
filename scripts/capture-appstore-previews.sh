#!/usr/bin/env zsh
# capture-appstore-previews.sh
#
# Automated App Store screenshot capture for Ridgeshot.
#
# Boots the iPad Pro 13" and iPhone 17 Pro Max simulators, installs the
# current Ridgeshot build, launches the app with a `ridgeshotScreenshotRoute`
# UserDefaults override that GameSession.bootstrap reads to route directly
# to the screen we want — no user interaction required.
#
# Apple's current screenshot requirements:
#   * iPhone 6.9" Display (1320 × 2868) — primary, satisfies 6.5"/6.7"/6.9"
#   * iPad 13" Display  (2064 × 2752) — required for iPad
#
# Output: docs/appstore-screenshots/<device-label>-<scene>.png
#
# Usage:
#   ./scripts/capture-appstore-previews.sh
#
# Requirements:
#   * Ridgeshot.app already built for the iOS Simulator
#     (auto-built if missing)

set -euo pipefail

ROOT="${0:A:h:h}"
OUTDIR="$ROOT/docs/appstore-screenshots"
SCHEME="Ridgeshot"
CONFIG="Debug"
BUNDLE_ID="com.blainemiller.ridgeshot"

mkdir -p "$OUTDIR"

# Shared capture helpers (cap_locales / cap_locale_args for localized heroes).
source "$ROOT/../_shared/screenshots/capture-lib.sh"


log()  { print -P "%F{cyan}▶%f $*" }
ok()   { print -P "%F{green}✓%f $*" }
warn() { print -P "%F{yellow}⚠%f $*" }

# simctl's screenshot service writes the file itself and has no TCC grant for
# ~/Documents — a direct capture there fails "Operation not permitted" and the
# run silently keeps STALE frames. Capture to TMPDIR, mv from this shell, and
# fail loudly (set -e aborts the run) if the capture itself failed.
capture_to() {
  local udid="$1" outpath="$2"
  local tmp="${TMPDIR:-/tmp}/.ridgeshot-shot-$$-$RANDOM.png"
  if ! xcrun simctl io "$udid" screenshot "$tmp"; then
    warn "screenshot FAILED for $outpath"
    return 1
  fi
  mv -f "$tmp" "$outpath"
  ok "saved $outpath"
}

# (label|device-name) — pipe separator avoids any ambiguity with the
# space-containing device names. iPhone 17 Pro Max satisfies Apple's
# 6.9" requirement, which is the primary set; uploading that one
# auto-covers 6.7" and 6.5".
typeset -a DEVICES=(
  "iphone-17-pro-max|iPhone 17 Pro Max"
  "ipad-13|iPad Pro 13-inch (M5)"
)

# (slug|screenshot-route)
typeset -a SCENES=(
  "01-menu|menu"
  "02-scope-aim|scope-aim"
  "03-gameplay-olympic|game-olympic"
  "04-gameplay-animals|game-animals"
  "05-results|results"
)

build_for_simulator() {
  local device="$1"
  # Sanitize device name into a directory name (spaces, parens → dashes).
  local devdir="${device//[ ()]/-}"
  local out_path="$ROOT/build/sim-${devdir}/Build/Products/$CONFIG-iphonesimulator/Ridgeshot.app"
  if [[ -d "$out_path" ]]; then
    log "Using existing build at $out_path" >&2
    print -- "$out_path"
    return
  fi
  log "Building $SCHEME for Simulator ($device)…" >&2
  # Stream build output to a log so failures are debuggable.
  local log_path="$ROOT/build/sim-${devdir}/build.log"
  mkdir -p "$ROOT/build/sim-${devdir}"
  if ! xcodebuild \
    -project "$ROOT/Ridgeshot.xcodeproj" \
    -scheme "$SCHEME" \
    -configuration "$CONFIG" \
    -destination "platform=iOS Simulator,name=$device" \
    -derivedDataPath "$ROOT/build/sim-${devdir}" \
    CODE_SIGN_IDENTITY="" CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=NO \
    build >"$log_path" 2>&1; then
    warn "Build failed — last 30 lines from $log_path:" >&2
    tail -30 "$log_path" >&2
    print -- ""
    return
  fi
  print -- "$out_path"
}

device_udid_for() {
  local device="$1"
  # `grep -F` does a literal substring match so device names with regex
  # metachars like parens (e.g. "iPad Pro 13-inch (M5)") work as-is.
  # The UDID is the last parenthesised group on the line.
  xcrun simctl list devices available \
    | grep -F " $device (" \
    | head -1 \
    | sed -E 's/.*\(([0-9A-F][0-9A-F-]+)\).*/\1/'
}

capture_one_device() {
  local label="$1" device="$2"
  log "==== $label ($device) ===="

  local udid
  udid="$(device_udid_for "$device")"
  if [[ -z "$udid" ]]; then
    warn "device '$device' not found — skipping"
    return 1
  fi

  local app_path
  app_path="$(build_for_simulator "$device")"
  if [[ ! -d "$app_path" ]]; then
    warn "build failed for $device — skipping"
    return 1
  fi

  log "Booting $device ($udid)…"
  xcrun simctl boot "$udid" 2>/dev/null || true
  # We don't open Simulator.app here — simctl can install + launch + capture
  # without it, which keeps the run faster and headless.
  xcrun simctl bootstatus "$udid" -b >/dev/null

  # App-Store-clean status bar: 9:41, full signal, full battery.
  xcrun simctl status_bar "$udid" override \
    --time "9:41" --cellularMode active --cellularBars 4 \
    --operatorName "" --wifiBars 3 --batteryState charged --batteryLevel 100 \
    2>/dev/null || true

  log "Installing app…"
  xcrun simctl install "$udid" "$app_path"

  for scene in "${SCENES[@]}"; do
    local slug=${scene%%|*}
    local route=${scene#*|}

    log "Capturing $slug (route=$route)…"
    # Terminate any prior instance + clear the route setting so the launch
    # arg below is what wins.
    xcrun simctl terminate "$udid" "$BUNDLE_ID" 2>/dev/null || true

    # Launch with `-ridgeshotScreenshotRoute <route>` — UserDefaults picks
    # this up automatically when the app reads `string(forKey:)`.
    xcrun simctl launch "$udid" "$BUNDLE_ID" \
      "-ridgeshotScreenshotRoute" "$route" \
      >/dev/null

    # Wait for the route to settle. Menu paints fast; gameplay routes
    # need to wait for MarksmanScene's decorate() pass to add the
    # heavy scenery (grass / mountains / trees / clouds / weather)
    # across its staggered runloop ticks, the screenshotAutoScope
    # path to drive the engine into holding (begins after 1.5 s, ~0.3 s
    # ramp), AND the SwiftUI FOV-crunch animation (~0.2 s) to finish
    # so the scope picture is fully zoomed by capture time. 12 s
    # cleared most cases but the iPad simulator was occasionally
    # firing before the FOV settled — 16 s gives the worst-case
    # device comfortable headroom.
    case "$route" in
      menu|results|lobby) sleep 4 ;;
      # 9 s lands inside the .holding stage with the scope fully
      # zoomed — long enough for the heavy decorate() pass + scope
      # FOV crunch (~1.5 s + 0.3 s ramp) to settle, short enough
      # that we capture before the engine auto-fires (default
      # holdToOverheld is 9 s + 1 s overheld). Earlier 16 s caused
      # the capture to land on the post-fire .fired state with the
      # FOV back at 60° (no scope picture).
      *)                  sleep 9 ;;
    esac

    local outpath="$OUTDIR/${label}-${slug}.png"
    capture_to "$udid" "$outpath"
  done

  # Localized hero captures (CAP_LOCALES from capture-lib; big8) for the OS 27
  # creative-asset variants → $OUTDIR/<locale>/<label>-<slug>.png
  if [ -n "$(cap_locales)" ]; then
    for LOCALE in $(cap_locales); do
      log "locale $LOCALE"
      mkdir -p "$OUTDIR/$LOCALE"
      for pair in "${SCENES[@]}"; do
        slug="${pair%%|*}"; route="${pair#*|}"
        xcrun simctl terminate "$udid" "$BUNDLE_ID" 2>/dev/null || true
        # shellcheck disable=SC2046
        xcrun simctl launch "$udid" "$BUNDLE_ID" \
          "-ridgeshotScreenshotRoute" "$route" $(cap_locale_args "$LOCALE") \
          >/dev/null
        sleep 16
        capture_to "$udid" "$OUTDIR/$LOCALE/${label}-${slug}.png"
      done
    done
  fi

  log "Shutting down $device…"
  xcrun simctl shutdown "$udid" 2>/dev/null || true
}

# MARK: - iMessage screenshots
#
# App Store Connect has a separate iMessage tab that wants screenshots
# of the extension running inside the Messages app context (so the
# bubble + system chrome are visible). The Messages simulator can't be
# fully scripted — there's no `simctl` verb for "tap the iMessage app
# drawer" — so this mode is hybrid:
#
#   1. Boot the iPhone simulator + install Ridgeshot (extension travels
#      along inside the .app's PlugIns).
#   2. Launch Messages.app via simctl + open the Simulator window so
#      you can actually see + tap.
#   3. Pause and print instructions for the four shots we want:
#        a. Conversation thread with a sent Ridgeshot bubble visible
#        b. iMessage drawer open, Ridgeshot icon selected (landing UI)
#        c. Expanded in-bubble game — full draw on target
#        d. Game-over bubble in the conversation
#      For each one, navigate to the frame, then press Enter in the
#      terminal — we grab the simulator screen with `simctl io
#      screenshot` at iPhone 6.9" Display dimensions (1320 × 2868).
#
# Output: docs/appstore-screenshots/imessage/<slug>.png
# (Owned by the user's manual capture — the previous FRAME_SECONDS
# timer-mode helper was removed since it produced unreliable shots
# and the stub-mode paths below are kept for the deterministic
# bubble-state captures.)

IMESSAGE_OUTDIR="$OUTDIR/imessage"

# MARK: - iMessage stub-mode capture
#
# Newer, more reliable iMessage capture path. The extension itself
# detects a UserDefault key (`ridgeshotIMessageScreenshotMode`) at
# willBecomeActive and short-circuits to a deterministic visual state.
# See `Shared/IMessageScreenshotStub.swift` for the available modes.
#
# Per frame we:
#   1. defaults write <ext bundle> ridgeshotIMessageScreenshotMode <mode>
#   2. Wait for the user to (re)open the Ridgeshot iMessage drawer so
#      willBecomeActive fires and applies the stub
#   3. Capture
#
# Mode → expected on-screen result:
#   landing-take-turn  → drawer expanded, "Take my turn" landing UI
#                        with synthetic 21–13 mid-match score
#   expanded-gameplay  → drawer expanded, in-bubble SceneKit game with
#                        the bow auto-drawn and the peep on the bullseye
#   in-progress-bubble → drawer collapses, a fresh Ridgeshot·Classic
#                        in-progress bubble appears in the thread
#   game-over-bubble   → drawer collapses, a 🏆 Final score bubble
#                        appears in the thread (You 27 – 19 Challenger)
#
# Final visible drawer state and the thread state vary by frame, so
# the script tells you exactly what to do before each capture.

EXT_BUNDLE_ID="com.blainemiller.ridgeshot.messages"
STUB_KEY="ridgeshotIMessageScreenshotMode"

# (slug|stub-mode|instructions)
typeset -a IMESSAGE_STUB_SCENES=(
  "01-bubble-in-thread|in-progress-bubble|Open the Ridgeshot drawer once. The extension will insert an in-progress bubble + collapse back to the thread. Scroll so the new bubble sits centered."
  "02-app-drawer-landing|landing-take-turn|Open the Ridgeshot drawer. The landing UI with 'Take my turn' will appear automatically — leave it open."
  "03-expanded-gameplay|expanded-gameplay|Open the Ridgeshot drawer. The extension auto-requests expanded and starts a draw — peep should fill the screen with the target centered. Capture before ~5s hold expires."
  "04-bubble-game-over|game-over-bubble|Open the Ridgeshot drawer once. A 🏆 game-over bubble will be inserted + the drawer will collapse. Scroll so the bubble is centered."
)

# Stub-mode capture for one device. Args:
#   $1 = device label slug used in output filenames (e.g. iphone-17-pro-max)
#   $2 = simctl device name (e.g. "iPhone 17 Pro Max" or "iPad Pro 13-inch (M5)")
#
# Defaults to iPhone 17 Pro Max when no args are provided so the existing
# `imessage-stub` mode keeps working unchanged.
capture_imessage_stub_set() {
  local label_slug="${1:-iphone-17-pro-max}"
  local device="${2:-iPhone 17 Pro Max}"
  local label="${label_slug}-imessage"

  log "==== iMessage stub capture ($device) ===="
  mkdir -p "$IMESSAGE_OUTDIR"

  local udid
  udid="$(device_udid_for "$device")"
  if [[ -z "$udid" ]]; then
    warn "device '$device' not found — skipping"
    return 1
  fi

  local app_path
  app_path="$(build_for_simulator "$device")"
  if [[ ! -d "$app_path" ]]; then
    warn "build failed — skipping iMessage capture"
    return 1
  fi

  log "Booting $device ($udid)…"
  xcrun simctl boot "$udid" 2>/dev/null || true
  xcrun simctl bootstatus "$udid" -b >/dev/null

  log "Installing Ridgeshot…"
  xcrun simctl install "$udid" "$app_path"

  log "Opening Messages app + Simulator window…"
  open -a Simulator
  xcrun simctl launch "$udid" com.apple.MobileSMS >/dev/null
  sleep 2

  local frame_seconds="${FRAME_SECONDS:-30}"
  cat <<EOF

──────────────────────────────────────────────────────────────────────
iMessage stub capture — $frame_seconds s per frame
──────────────────────────────────────────────────────────────────────

The extension reads a UserDefault to know what visual state to present.
The script sets the key BEFORE each frame, then you open / re-open the
Ridgeshot iMessage drawer and the extension does the rest.

If the sim has no test conversations, send yourself any starter message
first so you have a thread to open.

You'll get $frame_seconds seconds per frame. Per-frame instructions are
printed below.

EOF

  for scene in "${IMESSAGE_STUB_SCENES[@]}"; do
    local slug=${scene%%|*}
    local rest=${scene#*|}
    local stub_mode=${rest%%|*}
    local instructions=${rest#*|}

    # Set the screenshot-mode key on the extension's prefs domain.
    xcrun simctl spawn "$udid" defaults write "$EXT_BUNDLE_ID" "$STUB_KEY" "$stub_mode" 2>/dev/null || true

    print -P "\n%F{magenta}▶%f $slug  %F{cyan}[stub=$stub_mode]%f"
    print -P "  %F{yellow}$instructions%f"
    print -P "  Open / re-open the Ridgeshot drawer now — capturing in $frame_seconds s…"

    local remaining=$frame_seconds
    while (( remaining > 0 )); do
      if (( remaining % 5 == 0 || remaining <= 3 )); then
        print -P "    %F{cyan}…$remaining s%f"
      fi
      sleep 1
      remaining=$(( remaining - 1 ))
    done

    local outpath="$IMESSAGE_OUTDIR/${label}-${slug}.png"
    capture_to "$udid" "$outpath"
  done

  # Clear the stub so the extension is back to production behaviour
  # the next time someone launches it.
  xcrun simctl spawn "$udid" defaults delete "$EXT_BUNDLE_ID" "$STUB_KEY" 2>/dev/null || true

  log "Shutting down $device…"
  xcrun simctl shutdown "$udid" 2>/dev/null || true
}

# Single-frame stub capture — useful when you've already captured 1/2/3
# manually and just want to re-shoot one (most often the game-over
# bubble). Usage:
#   ./scripts/capture-appstore-previews.sh imessage-stub-one game-over-bubble
# Single-frame stub-mode capture. Args:
#   $1 = stub mode (landing-take-turn / expanded-gameplay / in-progress-bubble / game-over-bubble)
#   $2 = OPTIONAL device label slug (e.g. ipad-13)
#   $3 = OPTIONAL simctl device name (e.g. "iPad Pro 13-inch (M5)")
#
# When $2/$3 are omitted the iPhone 17 Pro Max is used so existing usage
# stays compatible.
capture_imessage_stub_one() {
  local stub_mode="$1"
  local label_slug="${2:-iphone-17-pro-max}"
  local device="${3:-iPhone 17 Pro Max}"
  local label="${label_slug}-imessage"
  if [[ -z "$stub_mode" ]]; then
    warn "imessage-stub-one needs a stub mode argument."
    warn "  e.g. ./scripts/capture-appstore-previews.sh imessage-stub-one game-over-bubble"
    return 1
  fi

  # Pick the matching slug from the stub table so the output file lands
  # in the same naming convention as the full set.
  local slug=""
  local instructions=""
  for scene in "${IMESSAGE_STUB_SCENES[@]}"; do
    local s=${scene%%|*}
    local rest=${scene#*|}
    local m=${rest%%|*}
    if [[ "$m" == "$stub_mode" ]]; then
      slug="$s"
      instructions=${rest#*|}
      break
    fi
  done
  if [[ -z "$slug" ]]; then
    warn "unknown stub mode '$stub_mode'. Valid: landing-take-turn, expanded-gameplay, in-progress-bubble, game-over-bubble"
    return 1
  fi

  log "==== iMessage stub single-frame ($slug · $stub_mode · $device) ===="
  mkdir -p "$IMESSAGE_OUTDIR"

  local udid
  udid="$(device_udid_for "$device")"
  if [[ -z "$udid" ]]; then
    warn "device '$device' not found — skipping"
    return 1
  fi

  local app_path
  app_path="$(build_for_simulator "$device")"
  if [[ ! -d "$app_path" ]]; then
    warn "build failed — skipping iMessage capture"
    return 1
  fi

  log "Booting $device ($udid)…"
  xcrun simctl boot "$udid" 2>/dev/null || true
  xcrun simctl bootstatus "$udid" -b >/dev/null

  log "Installing Ridgeshot…"
  xcrun simctl install "$udid" "$app_path"

  log "Opening Messages app + Simulator window…"
  open -a Simulator
  xcrun simctl launch "$udid" com.apple.MobileSMS >/dev/null
  sleep 2

  xcrun simctl spawn "$udid" defaults write "$EXT_BUNDLE_ID" "$STUB_KEY" "$stub_mode" 2>/dev/null || true

  local frame_seconds="${FRAME_SECONDS:-45}"
  print -P "\n%F{magenta}▶%f $slug  %F{cyan}[stub=$stub_mode]%f"
  print -P "  %F{yellow}$instructions%f"
  print -P "  Open / re-open the Ridgeshot drawer now — capturing in $frame_seconds s…"

  local remaining=$frame_seconds
  while (( remaining > 0 )); do
    if (( remaining % 5 == 0 || remaining <= 3 )); then
      print -P "    %F{cyan}…$remaining s%f"
    fi
    sleep 1
    remaining=$(( remaining - 1 ))
  done

  local outpath="$IMESSAGE_OUTDIR/${label}-${slug}.png"
  capture_to "$udid" "$outpath"

  xcrun simctl spawn "$udid" defaults delete "$EXT_BUNDLE_ID" "$STUB_KEY" 2>/dev/null || true
  log "Shutting down $device…"
  xcrun simctl shutdown "$udid" 2>/dev/null || true
}

main() {
  log "Ridgeshot App Store screenshot capture"
  log "Output → $OUTDIR"
  echo

  # Allow the user to request just the iMessage set via flag.
  local mode="${1:-all}"

  if [[ "$mode" == "imessage-stub-one" ]]; then
    capture_imessage_stub_one "${2:-}" "${3:-}" "${4:-}" || warn "iMessage stub-one capture failed"
    ok "Done. Screenshots in $OUTDIR"
    if [[ -d "$IMESSAGE_OUTDIR" ]]; then
      echo
      log "iMessage shots:"
      ls -la "$IMESSAGE_OUTDIR"
    fi
    return 0
  fi

  if [[ "$mode" == "imessage-stub-ipad-one" ]]; then
    # Convenience shortcut: same as imessage-stub-one but targets the
    # iPad Pro 13" simulator so the output filename slug + device
    # match what App Store Connect expects for the iPad 13" set.
    capture_imessage_stub_one "${2:-}" "ipad-13" "iPad Pro 13-inch (M5)" \
      || warn "iMessage iPad stub-one capture failed"
    ok "Done. Screenshots in $OUTDIR"
    if [[ -d "$IMESSAGE_OUTDIR" ]]; then
      echo
      log "iMessage shots:"
      ls -la "$IMESSAGE_OUTDIR"
    fi
    return 0
  fi

  if [[ "$mode" == "imessage-stub" ]]; then
    # Run the full 4-frame stub set on both required device sizes —
    # App Store Connect's iMessage tab wants a 6.9" iPhone set AND a
    # 13" iPad set (the iPhone shot does NOT satisfy the iPad
    # requirement the way it does in the main app tab).
    capture_imessage_stub_set "iphone-17-pro-max" "iPhone 17 Pro Max" \
      || warn "iMessage iPhone stub capture failed"
    capture_imessage_stub_set "ipad-13" "iPad Pro 13-inch (M5)" \
      || warn "iMessage iPad stub capture failed"
    ok "Done. Screenshots in $OUTDIR"
    if [[ -d "$IMESSAGE_OUTDIR" ]]; then
      echo
      log "iMessage shots:"
      ls -la "$IMESSAGE_OUTDIR"
    fi
    return 0
  fi

  if [[ "$mode" == "imessage-stub-ipad" ]]; then
    capture_imessage_stub_set "ipad-13" "iPad Pro 13-inch (M5)" \
      || warn "iMessage iPad stub capture failed"
    ok "Done. Screenshots in $OUTDIR"
    if [[ -d "$IMESSAGE_OUTDIR" ]]; then
      echo
      log "iMessage shots:"
      ls -la "$IMESSAGE_OUTDIR"
    fi
    return 0
  fi

  # iMessage shots are now captured manually by the user (open the
  # extension in the sim and ⌘S whatever frames you want). The
  # previous `imessage-only` / `imessage` modes called the timer-based
  # helper that has been removed.
  if [[ "$mode" == "imessage" || "$mode" == "imessage-only" ]]; then
    warn "Timer-mode iMessage capture was removed — open the Messages"
    warn "app in the simulator and capture frames manually (⌘S), or"
    warn "use one of the imessage-stub* modes for deterministic state."
    return 0
  fi

  for entry in "${DEVICES[@]}"; do
    local label=${entry%%|*}
    local device=${entry#*|}
    capture_one_device "$label" "$device" || warn "device $device failed"
    echo
  done

  ok "Done. Screenshots in $OUTDIR"
  ls -la "$OUTDIR"
}

main "$@"

# Mirror the flat capture layout into the shared pipeline's screenshots/<key>/
# tree (locale dirs included; iMessage sets stay English by design) so
# update-screenshots.sh frames + uploads the MAIN-app sets per locale.
mirror_for_pipeline() {
  local label="$1" key="$2"
  local dst="$ROOT/screenshots/$key"
  rm -rf "$dst"; mkdir -p "$dst"
  for f in "$OUTDIR/$label"-*.png; do
    [ -e "$f" ] || continue
    cp "$f" "$dst/$(basename "$f" | sed "s/^$label-//")"
  done
  for locdir in "$OUTDIR"/*/; do
    local loc; loc="$(basename "$locdir")"
    case "$loc" in imessage|framed) continue ;; esac
    [[ "$loc" =~ ^[a-z][a-z](-[A-Z][A-Za-z]+)?$ ]] || continue
    mkdir -p "$dst/$loc"
    for f in "$locdir$label"-*.png; do
      [ -e "$f" ] || continue
      cp "$f" "$dst/$loc/$(basename "$f" | sed "s/^$label-//")"
    done
  done
}
mirror_for_pipeline "iphone-17-pro-max" "iphone-6.9"
mirror_for_pipeline "ipad-13" "ipad-13"
