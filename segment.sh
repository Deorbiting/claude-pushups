#!/usr/bin/env bash
# Statusline fragment. $1 = session_id.
# Line 1 is appended to the last row of your existing status line; any further
# lines become extra rows (multi-row animations).
. "$(cd "$(dirname "$0")" && pwd)/lib.sh"
sid=$(pu_sid "$1")
pu_tier; pu_debt
out=""
extra=""

# The animation follows the state, and always runs so the bar never looks dead.
if pu_reps "$sid" && [ "$PU_REPS" -gt 0 ]; then
  [ "${PU_CAPPED:-0}" = 1 ] && state=capped || state=work
  pu_anim "$state"
  out=$(printf '\033[1;35m💪 %d\033[0m' "$PU_REPS")
elif [ "$PU_DEBT" -gt 0 ]; then
  pu_anim owed
else
  pu_anim idle
fi

# Split the frame into rows on "^": first row rides inline, rest go below.
if [ -n "$PU_FRAME" ]; then
  first=$(printf '\033[1;35m%s\033[0m' "${PU_FRAME%%^*}")
  [ -n "$out" ] && out="$out $first" || out="$first"
  rest=$PU_FRAME
  while case "$rest" in *'^'*) : ;; *) false ;; esac; do
    rest=${rest#*^}
    row=${rest%%^*}
    extra="$extra"$'\n'$(printf '\033[1;35m%s\033[0m' "$row")
  done
fi

if [ "$PU_DEBT" -gt 0 ]; then
  jab=$(pu_jab "$PU_DEBT")
  [ -n "$out" ] && out="$out "
  out="$out$(printf '\033[2;35m%d owed — %s\033[0m' "$PU_DEBT" "$jab")"
fi

printf '%s' "$out"
if [ -n "$extra" ]; then printf '%s' "$extra"; fi
exit 0
