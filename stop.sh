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

msg=$(pu_talk "$PU_REPS")
[ "${PU_LAPSED:-0}" -gt 0 ] && msg="$msg — $PU_LAPSED lapsed, you let them rot"
[ "$PU_DEBT" -ne "$PU_REPS" ] && msg="$msg ($PU_DEBT owed total)"
if [ "$maxed" = 1 ]; then
  msg="$msg — daily cap of $PU_DAILY hit, you are off the hook until tomorrow."
else
  # Three capped turns in a row means the tier is too easy for you.
  capped3=$(grep 'earn	' "$PU_LEDGER" 2>/dev/null | tail -n 3 | cut -f2 | sort -u)
  if [ "$capped3" = "1" ] && [ "$(grep -c 'earn	' "$PU_LEDGER" 2>/dev/null)" -ge 3 ] \
     && [ -n "$PU_NEXT" ]; then
    msg="$msg — third cap in a row. move up to $PU_NEXT or admit it."
  fi
fi

pu_notify "pushups: $PU_NAME" "$msg"
echo "$msg"   # Stop-hook stdout only shows in transcript mode; the notify above is the real channel
exit 0
