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

log()  { print -P "%F{cyan}▶%f $*" }
ok()   { print -P "%F{green}✓%f $*" }
warn() { print -P "%F{yellow}⚠%f $*" }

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
    # need to wait for ArcheryScene's decorate() pass on the next runloop
    # tick, plus enough time for the bow to fade in (~1s into the draw).
    case "$route" in
      menu|results|lobby) sleep 2 ;;
      *)                  sleep 6 ;;
    esac

    local outpath="$OUTDIR/${label}-${slug}.png"
    xcrun simctl io "$udid" screenshot "$outpath"
    ok "saved $outpath"
  done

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

IMESSAGE_OUTDIR="$OUTDIR/imessage"
typeset -a IMESSAGE_SCENES=(
  "01-bubble-in-thread|Conversation with Ridgeshot bubble — recipient about to tap"
  "02-app-drawer-landing|iMessage drawer open, Ridgeshot app selected, landing UI visible"
  "03-expanded-gameplay|Expanded mode, full-draw on target (peep ring + pins on the bullseye)"
  "04-bubble-game-over|Conversation showing the final 🏆 game-over bubble"
)

capture_imessage_set() {
  local label="iphone-17-pro-max-imessage"
  local device="iPhone 17 Pro Max"

  log "==== iMessage screenshots ($device) ===="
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

  log "Installing Ridgeshot (the iMessage extension travels in PlugIns/)…"
  xcrun simctl install "$udid" "$app_path"

  log "Opening Messages app + Simulator window…"
  open -a Simulator
  # The Messages app's bundle id is com.apple.MobileSMS.
  xcrun simctl launch "$udid" com.apple.MobileSMS >/dev/null
  sleep 2

  # Timer-based mode — works from non-interactive shells (no `read`
  # required). Gives you `FRAME_SECONDS` (default 45) to navigate the
  # simulator to each frame; the script counts down out loud and grabs
  # the screenshot when the timer hits zero. Override via env:
  #   FRAME_SECONDS=60 ./scripts/capture-appstore-previews.sh imessage-only
  local frame_seconds="${FRAME_SECONDS:-45}"
  cat <<EOF

──────────────────────────────────────────────────────────────────────
iMessage screenshot capture — timer mode ($frame_seconds s per frame)
──────────────────────────────────────────────────────────────────────

The Simulator window is now open with Messages running. There's no
simctl hook for driving the iMessage drawer, so navigate to each frame
manually while the timer counts down.

If the sim has no test conversations: tap the compose icon
(square-and-pencil), pick any contact, and send yourself a starter
message — content is irrelevant, you just need a thread.

For each shot you'll get $frame_seconds seconds to position the
simulator. The terminal will print a countdown every 5 seconds.

EOF

  for scene in "${IMESSAGE_SCENES[@]}"; do
    local slug=${scene%%|*}
    local desc=${scene#*|}
    print -P "\n%F{magenta}▶%f $slug"
    print -P "  %F{yellow}$desc%f"
    print -P "  Navigate the simulator now — capturing in $frame_seconds s…"

    local remaining=$frame_seconds
    while (( remaining > 0 )); do
      if (( remaining % 5 == 0 || remaining <= 3 )); then
        print -P "    %F{cyan}…$remaining s%f"
      fi
      sleep 1
      remaining=$(( remaining - 1 ))
    done

    local outpath="$IMESSAGE_OUTDIR/${label}-${slug}.png"
    xcrun simctl io "$udid" screenshot "$outpath"
    ok "saved $outpath"
  done

  log "Shutting down $device…"
  xcrun simctl shutdown "$udid" 2>/dev/null || true
}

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
    xcrun simctl io "$udid" screenshot "$outpath"
    ok "saved $outpath"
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
  xcrun simctl io "$udid" screenshot "$outpath"
  ok "saved $outpath"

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

  if [[ "$mode" != "imessage-only" ]]; then
    for entry in "${DEVICES[@]}"; do
      local label=${entry%%|*}
      local device=${entry#*|}
      capture_one_device "$label" "$device" || warn "device $device failed"
      echo
    done
  fi

  if [[ "$mode" == "all" || "$mode" == "imessage-only" || "$mode" == "imessage" ]]; then
    capture_imessage_set || warn "iMessage capture failed"
  fi

  ok "Done. Screenshots in $OUTDIR"
  ls -la "$OUTDIR"
  if [[ -d "$IMESSAGE_OUTDIR" ]]; then
    echo
    log "iMessage shots:"
    ls -la "$IMESSAGE_OUTDIR"
  fi
}

main "$@"
