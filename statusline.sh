#!/usr/bin/env bash
# Claude Code statusLine command. Runs whatever statusline you already had,
# then appends the pushup segment to its last line. If you had none, it prints
# the segment alone. The wrapped command is recorded at install time.
. "$(cd "$(dirname "$0")" && pwd)/lib.sh"

input=$(cat)
sid=$(printf '%s' "$input" | jq -r '.session_id // ""' 2>/dev/null)
seg=$(bash "$PU_SELF/segment.sh" "$sid" 2>/dev/null)
# segment.sh line 1 rides inline; further lines are extra status rows.
seg1=$(printf '%s' "$seg" | sed -n '1p')
segrest=$(printf '%s' "$seg" | sed -n '2,$p')

inner=$(pu_read "$PU_DIR/wrapped")
out=""
[ -n "$inner" ] && out=$(printf '%s' "$input" | eval "$inner" 2>/dev/null)

if [ -n "$out" ]; then
  # Append to the LAST line only — wrapped statuslines are often multi-line.
  printf '%s\n' "$out" | awk -v s="$seg1" '
    NR > 1 { print prev } { prev = $0 }
    END { print prev (s == "" ? "" : "  " s) }'
elif [ -n "$seg1" ]; then
  printf '%s\n' "$seg1"
fi
if [ -n "$segrest" ]; then printf '%s\n' "$segrest"; fi
# Must exit 0: Claude Code discards the output of a status line that fails, so
# a trailing `[ -n "$x" ] && ...` silently blanks the whole bar when x is empty.
exit 0
