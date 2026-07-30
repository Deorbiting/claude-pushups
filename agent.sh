#!/usr/bin/env bash
# hook: SubagentStop — +5 reps per agent that finishes.
. "$(cd "$(dirname "$0")" && pwd)/lib.sh"
sid=$(pu_sid "$(jq -r '.session_id // "default"' 2>/dev/null)")
mkdir -p "$PU_STATE"
echo x >> "$PU_STATE/$sid.agents"
exit 0
