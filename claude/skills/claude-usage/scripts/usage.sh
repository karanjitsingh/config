#!/bin/bash
# Claude Code usage gate. Reads 5-hour / weekly utilization from the OAuth usage API
# and compares it to a user-set threshold (percent).
set -u

CONFIG="$HOME/.config/claude-usage/config.json"
CREDS="$HOME/.claude/.credentials.json"
API="https://api.anthropic.com/api/oauth/usage"

# The endpoint rate-limits hard (429, ~5 min), so cache and fall back to stale data.
CACHE="$HOME/.cache/claude-usage/usage.json"
TTL=300

fetch() {
    if [ -f "$CACHE" ] && [ $(( $(date +%s) - $(stat -c %Y "$CACHE") )) -lt "$TTL" ]; then
        cat "$CACHE"; return 0
    fi
    local tok out
    tok=$(jq -r '.claudeAiOauth.accessToken // empty' "$CREDS" 2>/dev/null)
    if [ -n "$tok" ] && out=$(curl -sf -m 15 "$API" -H "Authorization: Bearer $tok" \
            -H "anthropic-beta: oauth-2025-04-20" -H "User-Agent: claude-code/2.0") &&
            echo "$out" | jq -e '.five_hour' >/dev/null 2>&1; then
        mkdir -p "$(dirname "$CACHE")"
        echo "$out" > "$CACHE"
        echo "$out"; return 0
    fi
    [ -f "$CACHE" ] && { cat "$CACHE"; return 0; }
    return 1
}

threshold() { jq -r '.threshold // empty' "$CONFIG" 2>/dev/null; }

# Prints "<window> <pct> <seconds-until-reset>" per window.
windows() {
    local now; now=$(date +%s)
    echo "$1" | jq -r '[["5h", .five_hour], ["weekly", .seven_day]][]
        | select(.[1] != null) | "\(.[0]) \(.[1].utilization) \(.[1].resets_at)"' |
    while read -r name pct reset; do
        echo "$name $pct $(( $(date -d "$reset" +%s) - now ))"
    done
}

fmt() { printf '%dh%02dm' $(( $1 / 3600 )) $(( $1 % 3600 / 60 )); }

cmd_status() {
    local data; data=$(fetch) || { echo "usage unavailable (token expired? open Claude Code once to refresh)"; return 1; }
    windows "$data" | while read -r name pct secs; do
        printf '%-7s %5.1f%%  resets in %s\n' "$name" "$pct" "$(fmt "$secs")"
    done
    local t; t=$(threshold)
    if [ -n "$t" ]; then echo "threshold: $t%"; else echo "threshold: off"; fi
}

cmd_set() {
    local t=$1
    if [ "$t" = "off" ]; then rm -f "$CONFIG"; echo "threshold off"; return; fi
    [[ "$t" =~ ^[0-9]+$ ]] && [ "$t" -ge 1 ] && [ "$t" -le 100 ] || { echo "usage: set <1-100|off>" >&2; return 2; }
    mkdir -p "$(dirname "$CONFIG")"
    echo "{\"threshold\": $t}" > "$CONFIG"
    echo "threshold set to $t%"
}

# Exit 0: proceed. Exit 10: over threshold, prints "PAUSE <seconds>" until all exceeded windows reset.
cmd_gate() {
    local t; t=$(threshold)
    [ -n "$t" ] || { echo "OK (no threshold set)"; return 0; }
    local data; data=$(fetch) || { echo "OK (usage unavailable, not gating)"; return 0; }
    local wait=0 over=""
    while read -r name pct secs; do
        if awk -v p="$pct" -v t="$t" 'BEGIN { exit !(p >= t) }'; then
            over="$over $name=${pct}%"
            [ "$secs" -gt "$wait" ] && wait=$secs
        fi
    done < <(windows "$data")
    if [ -n "$over" ]; then
        echo "PAUSE $((wait + 60)) (over $t%:$over)"
        return 10
    fi
    echo "OK (under $t%)"
}

# Blocks until usage is back under the threshold (re-checks after each sleep).
cmd_wait() {
    local out rc
    while true; do
        out=$(cmd_gate); rc=$?
        [ "$rc" -eq 10 ] || { echo "$out"; return 0; }
        echo "$out" >&2
        sleep "$(echo "$out" | awk '{print $2}')"
    done
}

case "${1:-status}" in
    status) cmd_status ;;
    set)    cmd_set "${2:-}" ;;
    gate)   cmd_gate ;;
    wait)   cmd_wait ;;
    *)      echo "usage: usage.sh status|set <pct|off>|gate|wait" >&2; exit 2 ;;
esac
