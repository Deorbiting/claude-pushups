#!/usr/bin/env bash
# Claude Code statusLine command. Runs whatever statusline you already had,
# then appends the pushup segment to its last line. If you had none, it prints
# the segment alone. The wrapped command is recorded at install time.
. "$(cd "$(dirname "$0")" && pwd)/lib.sh"

input=$(cat)
sid=$(printf '%s' "$input" | jq -r '.session_id // ""' 2>/dev/null)
seg=$(bash "$PU_SELF/segment.sh" "$sid" 2>/dev/null)

inner=$(pu_read "$PU_DIR/wrapped")
out=""
[ -n "$inner" ] && out=$(printf '%s' "$input" | eval "$inner" 2>/dev/null)

if [ -n "$out" ]; then
  # Append to the LAST line only — wrapped statuslines are often multi-line.
  printf '%s\n' "$out" | awk -v s="$seg" '
    NR > 1 { print prev } { prev = $0 }
    END { print prev (s == "" ? "" : "  " s) }'
else
  [ -n "$seg" ] && printf '%s\n' "$seg"
fi
