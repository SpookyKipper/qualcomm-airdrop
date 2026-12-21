#!/bin/bash
# Exercises airdropd's send-progress parser against simulated send.log transcripts.
#
# The parser has to be tested this way because its input is produced by owly on a real
# device: owly writes the search line, the peer it picked, "\rN / M bytes" (carriage
# returns, not newlines) and the final delivered/declined/failed line. Here the real
# function is lifted out of airdropd and driven with a controlled clock, so the
# one-second throttle is deterministic instead of timing-dependent.
#
# Run: scripts/tests/test_airdropd_tx_progress.sh
set -u

REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
AIRDROP_D="$REPO_ROOT/poco-f8-pro-airdrop/bin/airdropd"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

export RUN_DIR="$WORK/run" CFG_DIR="$WORK/cfg" MODDIR="$WORK" APP=test.app
mkdir -p "$RUN_DIR"
BCASTS="$WORK/bcasts.txt"
: > "$BCASTS"

# Everything up to the line that starts the daemon loop: assignments, helpers, functions.
CUT="$(grep -n '^log "started pid=\$\$' "$AIRDROP_D" | cut -d: -f1)"
if [ -z "$CUT" ]; then
  echo "cannot locate the daemon loop in $AIRDROP_D" >&2
  exit 1
fi
sed -n "1,$((CUT - 1))p" "$AIRDROP_D" > "$WORK/daemon_part.sh"
# shellcheck disable=SC1091
. "$WORK/daemon_part.sh"

log() { :; }
update_now_secs() { :; }                    # the harness owns the clock: NOW_SECS
bcast() {                                   # record extras as key=value|key=value
  local out="" k
  while [ $# -gt 0 ]; do
    case "$1" in
      --es|--ei|--el) k="${1#--}"; out="$out$k.$2=$3|"; shift 3 ;;
      *) shift ;;
    esac
  done
  printf '%s\n' "$out" >> "$BCASTS"
}
field() { tail -n 1 "$BCASTS" | tr '|' '\n' | sed -n "s/^$1=//p"; }
ncasts() { wc -l < "$BCASTS" | tr -d ' '; }

pass=0
fail=0
eq() {
  if [ "$2" = "$3" ]; then
    pass=$((pass + 1)); printf 'ok   %s\n' "$1"
  else
    fail=$((fail + 1)); printf 'FAIL %s\n     want: [%s]\n     got:  [%s]\n' "$1" "$2" "$3"
  fi
}

SENDLOG="$RUN_DIR/send.log"

# 1. The search window: the card must say so, with an indeterminate ring.
NOW_SECS=1000
printf 'looking for "iPad" for 30 s...\n' > "$SENDLOG"
check_tx_log
eq "search -> stage" preparing "$(field es.stage)"
eq "search -> indeterminate" -1 "$(field ei.progress)"
eq "search -> detail" "Looking for device…" "$(field es.detail)"

# 2. Peer found, upload not started: still indeterminate, but the peer is known.
NOW_SECS=1001
printf 'sending to "iPad" at 192.168.1.7:8771\n' >> "$SENDLOG"
check_tx_log
eq "peer -> stage" sending "$(field es.stage)"
eq "peer -> name" iPad "$(field es.peer)"
eq "peer -> no pct" -1 "$(field ei.progress)"

# 3. Accepted: the detail changes even though no bytes have moved.
NOW_SECS=1002
printf 'accepted\n' >> "$SENDLOG"
check_tx_log
eq "accepted -> detail" "Accepted…" "$(field es.detail)"

# 4. Byte progress, written with \r separators and no newline at all.
NOW_SECS=1003
printf '\r250 / 1000 bytes' >> "$SENDLOG"
check_tx_log
eq "progress -> pct" 25 "$(field ei.progress)"
eq "progress -> bytes" 250 "$(field el.bytes)"
eq "progress -> detail" "250 B / 1000 B" "$(field es.detail)"

# 5. A second update inside the same second is held back rather than dropped...
n="$(ncasts)"
NOW_SECS=1003
printf '\r500 / 1000 bytes' >> "$SENDLOG"
check_tx_log
eq "same second is throttled" "$n" "$(ncasts)"
# ...and still lands on the next tick, even though the file has not grown since.
NOW_SECS=1004
check_tx_log
eq "throttled update lands next tick" 50 "$(field ei.progress)"

# 6. Completion.
NOW_SECS=1005
printf '\ndelivered\n' >> "$SENDLOG"
check_tx_log
eq "delivered -> done" done "$(field es.stage)"
eq "delivered -> 100" 100 "$(field ei.progress)"

# 7. Truncation means a new send: no stale broadcast, then the new search.
NOW_SECS=1010
n="$(ncasts)"
: > "$SENDLOG"
check_tx_log
eq "truncate -> no stale bcast" "$n" "$(ncasts)"
printf 'looking for "Kipper iPad" for 30 s...\n' > "$SENDLOG"
check_tx_log
eq "new send -> preparing" preparing "$(field es.stage)"

# 8. The peer refuses.
NOW_SECS=1011
printf 'sending to "Kipper iPad" at 192.168.1.9:8771\n' >> "$SENDLOG"
check_tx_log
NOW_SECS=1012
printf 'declined\n' >> "$SENDLOG"
check_tx_log
eq "declined -> stage" declined "$(field es.stage)"
eq "declined -> detail" "Declined on the other device" "$(field es.detail)"

# 9. Transport failure, and no repeat of an unchanged one.
NOW_SECS=1013
: > "$SENDLOG"
printf 'failed: connection reset\n' > "$SENDLOG"
txlog_log_size=0
check_tx_log
eq "failed -> stage" failed "$(field es.stage)"
eq "failed -> reason" "connection reset" "$(field es.detail)"
NOW_SECS=1014
n="$(ncasts)"
check_tx_log
eq "no repeat of an unchanged failure" "$n" "$(ncasts)"

# 10. A name that no longer matches: owly says who answered instead.
NOW_SECS=1015
: > "$SENDLOG"
printf 'looking for "Kipper iPad" for 30 s...\n"sending to "iPad" at 192.168.1.9:8771\n"iPad" answered, not "Kipper iPad"\n' > "$SENDLOG"
txlog_log_size=0
check_tx_log
eq "renamed -> failed" failed "$(field es.stage)"
eq "renamed -> names both sides" '"iPad" answered, not "Kipper iPad"' "$(field es.detail)"

# 11. airdropctl's retry marker, then the search restarts by address.
NOW_SECS=1016
printf 'ctl: no match for "Kipper iPad", retrying by MAC aa:bb:cc:dd:ee:ff\n' >> "$SENDLOG"
check_tx_log
eq "retry marker -> preparing" preparing "$(field es.stage)"
eq "retry marker -> detail" "Searching again by address…" "$(field es.detail)"

# 12. owly's final error line, which is the only thing a failed search prints.
NOW_SECS=1017
printf 'Error: no such receiver found\n' >> "$SENDLOG"
check_tx_log
eq "Error line -> failed" failed "$(field es.stage)"
eq "Error line -> reason" "no such receiver found" "$(field es.detail)"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
