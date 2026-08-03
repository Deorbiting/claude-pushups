#!/usr/bin/env bash
# Statusline fragment. $1 = session_id. Live counter, then the running debt.
. "$(cd "$(dirname "$0")" && pwd)/lib.sh"
sid=$(pu_sid "$1")
pu_tier; pu_debt
out=""

if pu_reps "$sid" && [ "$PU_REPS" -gt 0 ]; then
  pu_anim   # frames come from anim.txt; `pu anim <name>` switches, `none` disables
  out=$(printf '\033[1;35m💪 %d\033[0m' "$PU_REPS")
  [ -n "$PU_FRAME" ] && out="$out $PU_FRAME"
fi

if [ "$PU_DEBT" -gt 0 ]; then
  jab=$(pu_jab "$PU_DEBT")
  [ -n "$out" ] && out="$out "
  out="$out$(printf '\033[2;35m%d owed — %s\033[0m' "$PU_DEBT" "$jab")"
fi
printf '%s' "$out"
