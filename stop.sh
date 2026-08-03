#!/usr/bin/env bash
# hook: Stop — bank this turn's reps onto the running debt and talk shit.
# No gate: only `pu` clears it.
. "$(cd "$(dirname "$0")" && pwd)/lib.sh"
sid=$(pu_sid "$(jq -r '.session_id // "default"' 2>/dev/null)")
pu_tier
pu_reps "$sid" || exit 0
rm -f "$PU_STATE/$sid.start" "$PU_STATE/$sid.cache"

# Daily cap: trim this turn to whatever headroom is left today.
pu_today
left=$(( PU_DAILY - PU_TODAY ))
[ "$left" -lt 0 ] && left=0
maxed=0
if [ "$PU_REPS" -gt "$left" ]; then PU_REPS=$left; maxed=1; fi

if [ "$PU_REPS" -gt 0 ]; then
  mkdir -p "$PU_DIR"
  printf '+%s\t%s\tearn\t%s\n' "$PU_REPS" "$PU_CAPPED" "$(date +%F)" >> "$PU_LEDGER"
fi
pu_settle   # anything above a day's worth rots, and is logged as such

# ── what to say ──────────────────────────────────────────────────────────────
if [ "$PU_REPS" -gt 0 ]; then
  msg=$(pu_talk "$PU_REPS")
else
  # Earned nothing this turn. Saying "nothing owed" while owing 75 is nonsense,
  # so talk about the standing debt instead.
  msg="$PU_DEBT still owed"
fi
[ "${PU_LAPSED:-0}" -gt 0 ] && msg="$msg — $PU_LAPSED lapsed, you let them rot"

# The daily cap line is worth saying once, not on every turn after it.
today=$(date +%F)
if [ "$maxed" = 1 ] && [ "$(pu_read "$PU_DIR/capped-on")" != "$today" ]; then
  echo "$today" > "$PU_DIR/capped-on"
  msg="$msg — daily cap of $PU_DAILY hit, you are off the hook until tomorrow"
fi

# A total is a fact; a challenge is something you might actually do.
if [ "$PU_DEBT" -gt 0 ]; then
  pu_challenge "$PU_DEBT"
  msg="$msg · drop and give me $PU_CHALLENGE, then: pu done"
fi

echo "$msg"   # Stop-hook stdout only shows in transcript mode

# ── whether to interrupt them ────────────────────────────────────────────────
# A notification every turn is spam and gets muted, which kills the whole point.
# Only interrupt when something actually changed, and at most once every 10min —
# unless reps lapsed, which is worth knowing immediately.
now=$(date +%s)
last=$(pu_read "$PU_DIR/notified-at"); last=${last:-0}
quiet=${PU_NOTIFY_COOLDOWN:-600}
if [ "$PU_REPS" -gt 0 ] &&
   { [ "${PU_LAPSED:-0}" -gt 0 ] || [ $(( now - last )) -ge "$quiet" ]; }; then
  mkdir -p "$PU_DIR"; echo "$now" > "$PU_DIR/notified-at"
  pu_notify "pushups: $PU_NAME" "$msg"
fi
exit 0
