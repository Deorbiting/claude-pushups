#!/usr/bin/env bash
# hook: UserPromptSubmit — mark the turn open and remember where the transcript
# ends, so Stop only has to read the lines this turn appended.
# Prints nothing: stdout from this hook becomes conversation context.
. "$(cd "$(dirname "$0")" && pwd)/lib.sh"
input=$(cat)
sid=$(pu_sid "$(printf '%s' "$input" | jq -r '.session_id // "default"' 2>/dev/null)")
tx=$(printf '%s' "$input" | jq -r '.transcript_path // ""' 2>/dev/null)

mkdir -p "$PU_STATE"
: > "$PU_STATE/$sid.agents"
rm -f "$PU_STATE/$sid.cache" "$PU_STATE/$sid.line"   # old line-offset state
printf '%s' "$tx" > "$PU_STATE/$sid.tx"
# A byte offset, not a line count: counting lines means reading the whole transcript, and on a
# 176 MB one that was a full scan every time the statusline refreshed.
off=0; [ -f "$tx" ] && off=$(wc -c < "$tx" | tr -d ' ')
printf '%s' "$off" > "$PU_STATE/$sid.off"
date +%s > "$PU_STATE/$sid.start"     # in-flight marker
exit 0
