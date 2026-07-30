#!/usr/bin/env bash
# Statusline fragment. $1 = session_id. Live counter, then the running debt.
. "$(cd "$(dirname "$0")" && pwd)/lib.sh"
sid=$(pu_sid "$1")
pu_tier; pu_debt
out=""

if pu_reps "$sid" && [ "$PU_REPS" -gt 0 ]; then
  # Decoration now that pacing is token-based, not a metronome. 1s cadence.
  if [ $(( $(date +%s) % 2 )) -eq 0 ]; then f='ᕦ(ò_óˇ)ᕤ'; else f='ᕦ(ò_ó )ᕤ'; fi
  out=$(printf '\033[1;35m💪 %d\033[0m %s' "$PU_REPS" "$f")
fi

if [ "$PU_DEBT" -gt 0 ]; then
  jab=$(pu_jab "$PU_DEBT")
  [ -n "$out" ] && out="$out "
  out="$out$(printf '\033[2;35m%d owed — %s\033[0m' "$PU_DEBT" "$jab")"
fi
printf '%s' "$out"
