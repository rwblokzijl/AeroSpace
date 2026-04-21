#!/usr/bin/env bash
set -euo pipefail

# Validation notes:
# - Do not trust only AeroSpace workspace/layout output for this bug.
# - Validate the real macOS location too:
#   1. the new window should end as a normal tiled window on TARGET_WORKSPACE
#   2. the old fullscreen window should still exist and be onscreen in CGWindowList
# - Useful checks after a run:
#   "$AEROSPACE_BIN" list-windows --monitor all --app-bundle-id "$BROWSER_BUNDLE_ID" \
#     --format '%{window-id} | %{workspace} | %{window-parent-container-layout} | %{window-title}'
#   swift -e 'import Cocoa; import CoreGraphics; let infos=(CGWindowListCopyWindowInfo([.optionAll],kCGNullWindowID) as? [[String: Any]]) ?? []; for info in infos { let owner=info[kCGWindowOwnerName as String] as? String ?? ""; if owner == "Brave Browser" { print(info) } }'

AEROSPACE_BIN="${AEROSPACE_BIN:-aerospace}"
BROWSER_APP="${BROWSER_APP:-Brave Browser}"
BROWSER_BUNDLE_ID="${BROWSER_BUNDLE_ID:-com.brave.Browser}"
BRAVE_PROFILE_DIR="${BRAVE_PROFILE_DIR:-}"
TARGET_WORKSPACE="${TARGET_WORKSPACE:-3}"
WINDOW_URL="${WINDOW_URL:-about:blank}"
OPEN_TIMEOUT_SECONDS="${OPEN_TIMEOUT_SECONDS:-10}"
POLL_INTERVAL_SECONDS="${POLL_INTERVAL_SECONDS:-0.2}"
RESTORE_FULLSCREEN_WINDOW="${RESTORE_FULLSCREEN_WINDOW:-0}"
SETTLE_TIMEOUT_SECONDS="${SETTLE_TIMEOUT_SECONDS:-5}"
RESTORE_TRIGGER_TIMEOUT_SECONDS="${RESTORE_TRIGGER_TIMEOUT_SECONDS:-2}"
FULLSCREEN_BOUNDS_LEFT="${FULLSCREEN_BOUNDS_LEFT:-1920}"
FULLSCREEN_BOUNDS_TOP="${FULLSCREEN_BOUNDS_TOP:-30}"
FULLSCREEN_BOUNDS_RIGHT="${FULLSCREEN_BOUNDS_RIGHT:-3630}"
FULLSCREEN_BOUNDS_BOTTOM="${FULLSCREEN_BOUNDS_BOTTOM:-987}"

list_browser_window_ids() {
    "$AEROSPACE_BIN" list-windows --monitor all \
        --app-bundle-id "$BROWSER_BUNDLE_ID" \
        --format '%{window-id}'
}

window_layout() {
    "$AEROSPACE_BIN" list-windows --monitor all \
        --format '%{window-id} | %{window-parent-container-layout}' \
    | awk -F'|' -v id="$1" '
        {
            gsub(/ /, "", $1)
            gsub(/^ +| +$/, "", $2)
            if ($1 == id) {
                print $2
                exit
            }
        }
    '
}

window_workspace() {
    "$AEROSPACE_BIN" list-windows --monitor all \
        --format '%{window-id} | %{workspace}' \
    | awk -F'|' -v id="$1" '
        {
            gsub(/ /, "", $1)
            gsub(/^ +| +$/, "", $2)
            if ($1 == id) {
                print $2
                exit
            }
        }
    '
}

lookup_fullscreen_window_id() {
    "$AEROSPACE_BIN" list-windows --monitor all \
        --app-bundle-id "$BROWSER_BUNDLE_ID" \
        --format '%{window-id} | %{window-parent-container-layout}' \
    | awk -F'|' '
        {
            gsub(/ /, "", $1)
            gsub(/^ +| +$/, "", $2)
            if ($2 == "macos_native_fullscreen") {
                print $1
                exit
            }
        }
    '
}

window_onscreen() {
    local window_id="$1"
    swift -e '
import Cocoa
import CoreGraphics
let target = Int(CommandLine.arguments[1])!
let infos = (CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]]) ?? []
for info in infos {
  let owner = info[kCGWindowOwnerName as String] as? String ?? ""
  let id = info[kCGWindowNumber as String] as? Int ?? -1
  if owner == "Brave Browser" && id == target {
    let onscreen = info[kCGWindowIsOnscreen as String] as? Int ?? -1
    print(onscreen)
    exit(0)
  }
}
print("missing")
' "$window_id"
}

wait_for_window_settle() {
    local window_id="$1"
    local deadline=$((SECONDS + SETTLE_TIMEOUT_SECONDS))
    while (( SECONDS < deadline )); do
        local layout
        local workspace
        layout="$(window_layout "$window_id")"
        workspace="$(window_workspace "$window_id")"
        if [[ "$workspace" == "$TARGET_WORKSPACE" && "$layout" != "macos_native_fullscreen" && -n "$layout" ]]; then
            return 0
        fi
        sleep "$POLL_INTERVAL_SECONDS"
    done
    return 1
}

wait_for_window_onscreen_state() {
    local window_id="$1"
    local expected="$2"
    local timeout_seconds="$3"
    local deadline=$((SECONDS + timeout_seconds))
    while (( SECONDS < deadline )); do
        local onscreen
        onscreen="$(window_onscreen "$window_id")"
        if [[ "$onscreen" == "$expected" ]]; then
            return 0
        fi
        sleep "$POLL_INTERVAL_SECONDS"
    done
    return 1
}

lookup_fullscreen_window_script_id() {
    osascript <<OSA
tell application id "$BROWSER_BUNDLE_ID"
    repeat with w in every window
        try
            if (bounds of w) is {$FULLSCREEN_BOUNDS_LEFT, $FULLSCREEN_BOUNDS_TOP, $FULLSCREEN_BOUNDS_RIGHT, $FULLSCREEN_BOUNDS_BOTTOM} then
                return (id of w) as text
            end if
        end try
    end repeat
end tell
OSA
}

before_ids="$(list_browser_window_ids | sort -n || true)"

fullscreen_window_script_id=""
fullscreen_window_id=""

if [[ "$RESTORE_FULLSCREEN_WINDOW" == "1" ]]; then
    fullscreen_window_id="$(lookup_fullscreen_window_id || true)"
    fullscreen_window_script_id="$(lookup_fullscreen_window_script_id || true)"
fi

if [[ -n "$BRAVE_PROFILE_DIR" ]]; then
    open -na "$BROWSER_APP" --args --profile-directory="$BRAVE_PROFILE_DIR" --new-window
else
    osascript \
        -e "tell application id \"$BROWSER_BUNDLE_ID\" to activate" \
        -e "tell application id \"$BROWSER_BUNDLE_ID\" to make new window"
fi

if [[ "$WINDOW_URL" != "about:blank" ]]; then
    open -a "$BROWSER_APP" "$WINDOW_URL"
fi

deadline=$((SECONDS + OPEN_TIMEOUT_SECONDS))
new_window_id=""

while (( SECONDS < deadline )); do
    after_ids="$(list_browser_window_ids | sort -n || true)"
    new_window_id="$(
        comm -13 \
            <(printf '%s\n' "$before_ids") \
            <(printf '%s\n' "$after_ids") \
        | tail -n 1
    )"

    if [[ -n "$new_window_id" ]]; then
        break
    fi

    sleep "$POLL_INTERVAL_SECONDS"
done

if [[ -z "$new_window_id" ]]; then
    echo "Failed to detect a newly created $BROWSER_APP window" >&2
    exit 1
fi

"$AEROSPACE_BIN" move-node-to-workspace \
    --window-id "$new_window_id" \
    --focus-follows-window \
    "$TARGET_WORKSPACE"

if [[ "$(window_layout "$new_window_id")" == "macos_native_fullscreen" ]]; then
    "$AEROSPACE_BIN" macos-native-fullscreen --window-id "$new_window_id" off || true
fi

wait_for_window_settle "$new_window_id" || true

if [[ -n "$fullscreen_window_id" && -n "$fullscreen_window_script_id" ]]; then
    wait_for_window_onscreen_state "$fullscreen_window_id" "-1" "$RESTORE_TRIGGER_TIMEOUT_SECONDS" || true
    osascript <<OSA || true
tell application id "$BROWSER_BUNDLE_ID"
    set index of (first window whose id is $fullscreen_window_script_id) to 1
    activate
end tell
OSA
fi

printf 'window_id=%s workspace=%s\n' "$new_window_id" "$TARGET_WORKSPACE"
