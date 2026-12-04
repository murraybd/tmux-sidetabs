#!/usr/bin/env bash
# An idle, visible sidebar must not write to its pane or set session options.
#
# Rewriting identical frames every tick, or bumping the @sidetabs_sum_* cache
# options (every set-option redraws every attached client), makes terminals
# such as Alacritty drop the user's mouse selection. After the first draw a
# sidebar with nothing changing should be silent; a real change (a rename)
# must still repaint.
#
# Uses -f /dev/null so ~/.tmux.conf can't autoload other copies of the plugin.

set -euo pipefail

SOCKET="sidetab_test_$$"
PLUGIN_DIR="$(cd "$(dirname "$0")/.." && pwd)"
RAW="${TMPDIR:-/tmp}/sidetab_idle_raw_$$"
T() { tmux -L "$SOCKET" "$@"; }

cleanup() {
    T kill-server 2>/dev/null || true
    rm -f "$RAW"
}
trap cleanup EXIT

fail() { echo "FAIL: $*"; exit 1; }
pass() { echo "PASS: $*"; }

raw_size() { wc -c < "$RAW" | tr -d ' '; }
sum_writes() { T show-messages | grep -c 'set-option.*@sidetabs_sum_at' || true; }

# Zero clients on the server => the ACTIVE window's sidebar counts as visible
# and ticks on the fast 0.5s loop, rebuilding (summary included) every tick.
T -f /dev/null new-session -d -s main -n win0 -x 200 -y 50 -c "$PLUGIN_DIR"
T set -g message-limit 10000
T run-shell "$PLUGIN_DIR/sidetabs.tmux"
sleep 3   # first draw + first summary write settle

win="$(T display-message -p -t main '#{window_id}')"
sb="$(T list-panes -t "$win" -F '#{pane_id} #{@is_sidetab}' | awk '$2 == "1" { print $1; exit }')"
[ -n "$sb" ] || fail "setup: no sidetab in the active window"

: > "$RAW"
T pipe-pane -t "$sb" "cat >> '$RAW'"
writes_before="$(sum_writes)"
sleep 4   # 8 visible ticks, 2 summary TTLs

[ "$(raw_size)" -eq 0 ] || fail "idle sidebar wrote $(raw_size) bytes in 4s (expected none)"
pass "idle sidebar does not repaint"

[ "$(sum_writes)" -eq "$writes_before" ] \
    || fail "idle sidebar set @sidetabs_sum_at $(( $(sum_writes) - writes_before )) times in 4s (expected 0)"
pass "idle sidebar does not rewrite the summary cache"

T rename-window -t "$win" renamed-now
sleep 1.5
[ "$(raw_size)" -gt 0 ] || fail "rename did not repaint the sidebar"
T capture-pane -p -t "$sb" | grep -q 'renamed-now' || fail "repainted sidebar does not show the new name"
pass "a real change still repaints"

echo "ALL RENDER IDLE SMOKE TESTS PASSED"
