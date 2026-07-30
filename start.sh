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
rm -f "$PU_STATE/$sid.cache"
printf '%s' "$tx" > "$PU_STATE/$sid.tx"
lines=0; [ -f "$tx" ] && lines=$(wc -l < "$tx" | tr -d ' ')
printf '%s' "$lines" > "$PU_STATE/$sid.line"
date +%s > "$PU_STATE/$sid.start"     # in-flight marker
exit 0
